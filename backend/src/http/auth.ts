import { Buffer } from "node:buffer";
import { createHmac, createPublicKey, timingSafeEqual, verify, type KeyObject } from "node:crypto";

export interface AuthIdentity {
  /** Identifiant stable de l'installation / du compte : claim `sub` d'un jeton VERIFIE, jamais le corps de la requete. */
  userId: string;
  anonymous: boolean;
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
  const keys: { kid: string | undefined; alg: "ES256" | "RS256"; key: KeyObject }[] = [];
  for (const jwk of opts.jwks ?? []) {
    const alg = jwk.kty === "EC" ? "ES256" : jwk.kty === "RSA" ? "RS256" : null;
    if (!alg) continue;
    const { d: _d, p: _p, q: _q, dp: _dp, dq: _dq, qi: _qi, ...pub } = jwk as JsonWebKey & Record<string, unknown>;
    keys.push({ kid: (jwk as { kid?: string }).kid, alg, key: createPublicKey({ key: pub as JsonWebKey, format: "jwk" }) });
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
            const ok = k.alg === "ES256" ? verify("sha256", data, { key: k.key, dsaEncoding: "ieee-p1363" }, sig) : verify("sha256", data, k.key, sig);
            if (ok) {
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
      return { userId: sub.toLowerCase(), anonymous: claims.is_anonymous === true };
    },
  };
}

/** Authentificateur qui refuse tout (aucune cle configuree) : l'API reste fermee plutot qu'ouverte. */
export const denyAllAuthenticator: Authenticator = { verify: async () => null };
