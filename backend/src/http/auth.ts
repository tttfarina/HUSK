import { Buffer } from "node:buffer";
import { createHmac, timingSafeEqual } from "node:crypto";

export interface AuthIdentity {
  /** Identifiant stable de l'installation / du compte : claim `sub` d'un jeton VERIFIE, jamais le corps de la requete. */
  userId: string;
  anonymous: boolean;
  /** Derniere connexion reelle, en secondes (claim `amr`). Un simple renouvellement du jeton ne la change pas. */
  authenticatedAt?: number | undefined;
}

/** `amr` de Supabase Auth : `[{ "method": "password", "timestamp": 1700000000 }]`. */
function lastAuthentication(amr: unknown): number | undefined {
  if (!Array.isArray(amr)) return undefined;
  const times = amr
    .map((x) => (x as { timestamp?: unknown } | null)?.timestamp)
    .filter((t): t is number => typeof t === "number" && Number.isFinite(t));
  return times.length > 0 ? Math.max(...times) : undefined;
}

export interface Authenticator {
  verify(authorization: string | undefined, nowMs: number): Promise<AuthIdentity | null>;
}

export interface JwtAuthOptions {
  /** Secret HS256 (projets Supabase a cle partagee). */
  hs256Secret?: string | undefined;
  /** Cles publiques JWK (projets Supabase a cles asymetriques : ES256 ou RS256). */
  jwks?: JsonWebKey[] | undefined;
  /** Si defini, le claim `iss` doit etre identique. */
  issuer?: string | undefined;
  audience?: string;
  clockSkewSeconds?: number;
}

const b64urlDecode = (s: string): Buffer => Buffer.from(s, "base64url");
const IMPORT = {
  ES256: { name: "ECDSA", namedCurve: "P-256" },
  RS256: { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
} as const;
const VERIFY = { ES256: { name: "ECDSA", hash: "SHA-256" }, RS256: { name: "RSASSA-PKCS1-v1_5" } } as const;
const MAX_TOKEN_CHARS = 4096;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function parseJson(buf: Buffer): Record<string, unknown> | null {
  try {
    const v: unknown = JSON.parse(buf.toString("utf8"));
    return v !== null && typeof v === "object" && !Array.isArray(v) ? (v as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

/**
 * Verifie un JWT de session Supabase (y compris une session ANONYME, creee par le SDK a partir d'une installation).
 * - L'algorithme est impose par la configuration, jamais par l'en-tete seul (pas de `none`, pas de confusion RS/HS).
 * - Signature, expiration, audience (`authenticated` par defaut) et `sub` (UUID) sont verifies.
 * - Le jeton public « anon » (role `anon`, sans `sub`) est refuse.
 */
export function createJwtAuthenticator(opts: JwtAuthOptions): Authenticator {
  const audience = opts.audience ?? "authenticated";
  const skew = opts.clockSkewSeconds ?? 30;
  // Signatures asymetriques par WebCrypto, pas `node:crypto` : sous les Deno 2.0 a 2.4 (Edge Functions), `verify` refuse
  // des signatures ES256 pourtant valides (constate en ligne et reproduit).
  const keys: { kid: string | undefined; alg: "ES256" | "RS256"; key: Promise<CryptoKey | null> }[] = [];
  for (const jwk of opts.jwks ?? []) {
    const alg = jwk.kty === "EC" && jwk.crv === "P-256" ? "ES256" : jwk.kty === "RSA" ? "RS256" : null;
    if (!alg) continue;
    // Seulement les champs publics utiles : jamais la partie privee, ni `key_ops` / `use` qui varient d'un moteur a l'autre.
    const pub: JsonWebKey = alg === "ES256" ? { kty: "EC", crv: "P-256", x: jwk.x!, y: jwk.y! } : { kty: "RSA", n: jwk.n!, e: jwk.e! };
    // Cle illisible : ignoree, donc jetons refuses (jamais acceptes).
    keys.push({ kid: (jwk as { kid?: string }).kid, alg, key: crypto.subtle.importKey("jwk", pub, IMPORT[alg], false, ["verify"]).catch(() => null) });
  }
  const secret = opts.hs256Secret ? Buffer.from(opts.hs256Secret, "utf8") : null;

  return {
    async verify(authorization, nowMs) {
      if (!authorization) return null;
      const m = /^Bearer ([A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/.exec(authorization.trim());
      if (!m || m[1]!.length > MAX_TOKEN_CHARS) return null;
      const [h, p, s] = m[1]!.split(".") as [string, string, string];
      const header = parseJson(b64urlDecode(h));
      const claims = parseJson(b64urlDecode(p));
      if (!header || !claims) return null;
      const data = Buffer.from(`${h}.${p}`, "utf8");
      const sig = b64urlDecode(s);
      const alg = header.alg;

      let valid = false;
      if (alg === "HS256" && secret) {
        const expected = createHmac("sha256", secret).update(data).digest();
        valid = expected.length === sig.length && timingSafeEqual(expected, sig);
      } else if (alg === "ES256" || alg === "RS256") {
        const kid = typeof header.kid === "string" ? header.kid : undefined;
        const candidates = keys.filter((k) => k.alg === alg && (kid === undefined || k.kid === undefined || k.kid === kid));
        for (const k of candidates) {
          try {
            const key = await k.key;
            if (key && (await crypto.subtle.verify(VERIFY[k.alg], key, new Uint8Array(sig), new Uint8Array(data)))) {
              valid = true;
              break;
            }
          } catch {
            // Signature mal formee : refus.
          }
        }
      }
      if (!valid) return null;

      const nowS = Math.floor(nowMs / 1000);
      const exp = claims.exp;
      if (typeof exp !== "number" || exp + skew < nowS) return null;
      if (typeof claims.nbf === "number" && claims.nbf - skew > nowS) return null;
      const aud = claims.aud;
      if (!(aud === audience || (Array.isArray(aud) && aud.includes(audience)))) return null;
      if (opts.issuer !== undefined && claims.iss !== opts.issuer) return null;
      if (claims.role !== undefined && claims.role !== "authenticated") return null;
      const sub = claims.sub;
      if (typeof sub !== "string" || !UUID.test(sub)) return null;
      const authenticatedAt = lastAuthentication(claims.amr);
      return { userId: sub.toLowerCase(), anonymous: claims.is_anonymous === true, ...(authenticatedAt !== undefined ? { authenticatedAt } : {}) };
    },
  };
}

/** Authentificateur qui refuse tout (aucune cle configuree) : l'API reste fermee plutot qu'ouverte. */
export const denyAllAuthenticator: Authenticator = { verify: async () => null };
