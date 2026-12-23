import { DEFAULT_BREAKER, type BreakerConfig } from "../service/breaker.ts";
import { DEFAULT_MAX_OUT_OF_SCOPE_PER_DAY, type QuotaConfig } from "../service/usage.ts";

export type Env = Record<string, string | undefined>;

export interface AppConfig {
  production: boolean;
  maxBodyBytes: number;
  requireHttps: boolean;
  allowedOrigins: string[];
  /** En-tete portant l'IP du client derriere un proxy de confiance (ex. x-forwarded-for) ; absent = adresse du socket. */
  clientIpHeader: string | undefined;
  trustedProxyHops: number;
  rateLimit: { ipPerMinute: number; userPerMinute: number; turnPerMinute: number };
  quota: QuotaConfig;
  breaker: BreakerConfig;
  ai: {
    baseUrl: string | undefined;
    model: string | undefined;
    fallbackModel: string | undefined;
    timeoutMs: number;
    maxOutputTokens: number;
    maxConcurrent: number;
    maxQueued: number;
    /** Prix en USD par jeton, pour estimer le cout quand le fournisseur ne le rapporte pas (modele local). */
    price: { input: number; output: number } | undefined;
    responseCacheTtlMs: number;
  };
  acceptedPolicyVersions: string[];
  /**
   * Stockage des consentements et des quotas. `postgres` (production, obligatoire) : base Supabase par l'API REST ;
   * `memory` : developpement et tests uniquement (l'etat disparait au redemarrage).
   */
  storage: { backend: "memory" | "postgres" };
}

export interface Secrets {
  aiApiKey: string | undefined;
  jwtSecret: string | undefined;
  jwks: JsonWebKey[] | undefined;
  jwtIssuer: string | undefined;
  /** URL du projet Supabase et cle de service (secret serveur) : stockage Postgres. Jamais journalises. */
  supabaseUrl: string | undefined;
  serviceKey: string | undefined;
}

/** Valeurs par defaut BASSES (cout minimal par installation). A calibrer apres mesure reelle (npm run eval). */
export const DEFAULT_APP_QUOTA: QuotaConfig = {
  maxAiCallsPerUserPerDay: 15,
  maxCostUsdPerUserPerDay: 0.01,
  maxCostUsdGlobalPerDay: 2,
  assumedCostUsdPerCall: 0.0004,
  maxOutOfScopePerDay: DEFAULT_MAX_OUT_OF_SCOPE_PER_DAY,
};

class ConfigError extends Error {}

/**
 * Lit la configuration depuis des variables d'environnement. Les erreurs ne citent que les NOMS des variables,
 * jamais leurs valeurs (elles peuvent etre des secrets).
 */
export function loadConfig(env: Env): { config: AppConfig; secrets: Secrets } {
  const problems: string[] = [];
  const str = (name: string, ...alts: string[]): string | undefined => {
    for (const n of [name, ...alts]) {
      const v = env[n]?.trim();
      if (v) return v;
    }
    return undefined;
  };
  const num = (name: string, def: number, min: number, max: number, integer = true): number => {
    const raw = env[name]?.trim();
    if (raw === undefined || raw === "") return def;
    const n = Number(raw);
    if (!Number.isFinite(n) || n < min || n > max || (integer && !Number.isInteger(n))) {
      problems.push(name);
      return def;
    }
    return n;
  };
  const list = (name: string): string[] =>
    (env[name] ?? "")
      .split(",")
      .map((s) => s.trim())
      .filter(Boolean);

  const appEnv = env.APP_ENV?.trim() || "development";
  if (appEnv !== "development" && appEnv !== "production") problems.push("APP_ENV");
  const production = appEnv === "production";
  const baseUrl = str("AI_BASE_URL", "OPENROUTER_BASE_URL");
  if (baseUrl) {
    try {
      const u = new URL(baseUrl);
      const local = ["localhost", "127.0.0.1", "[::1]"].includes(u.hostname);
      if (u.protocol !== "https:" && !(u.protocol === "http:" && local && !production)) problems.push("AI_BASE_URL");
    } catch {
      problems.push("AI_BASE_URL");
    }
  }
  const origins = list("ALLOWED_ORIGINS");
  for (const o of origins) {
    try {
      const u = new URL(o);
      if (u.origin !== o) problems.push("ALLOWED_ORIGINS");
    } catch {
      problems.push("ALLOWED_ORIGINS");
    }
  }
  const pIn = env.AI_PRICE_INPUT_PER_MTOK?.trim();
  const pOut = env.AI_PRICE_OUTPUT_PER_MTOK?.trim();
  let price: AppConfig["ai"]["price"];
  if (pIn !== undefined && pIn !== "" && pOut !== undefined && pOut !== "") {
    const a = Number(pIn);
    const b = Number(pOut);
    if (!Number.isFinite(a) || !Number.isFinite(b) || a < 0 || b < 0) problems.push("AI_PRICE_INPUT_PER_MTOK");
    else price = { input: a / 1e6, output: b / 1e6 };
  }

  let jwks: JsonWebKey[] | undefined;
  // Le reglage explicite d'abord : Supabase injecte sa propre SUPABASE_JWKS dans les fonctions, au contenu different.
  const rawJwks = str("AUTH_JWKS", "SUPABASE_JWKS");
  if (rawJwks) {
    try {
      const parsed = JSON.parse(rawJwks) as { keys?: JsonWebKey[] } | JsonWebKey[];
      jwks = Array.isArray(parsed) ? parsed : parsed.keys;
      if (!Array.isArray(jwks)) throw new Error("x");
    } catch {
      problems.push("SUPABASE_JWKS");
      jwks = undefined;
    }
  }

  // Stockage : en production, Postgres est OBLIGATOIRE (pas de repli silencieux sur la memoire, qui perdrait les
  // consentements et remettrait les quotas a zero a chaque demarrage d'instance).
  const backendRaw = env.STORAGE_BACKEND?.trim();
  if (backendRaw !== undefined && backendRaw !== "" && backendRaw !== "memory" && backendRaw !== "postgres") problems.push("STORAGE_BACKEND");
  if (production && backendRaw === "memory") problems.push("STORAGE_BACKEND");
  const backend: "memory" | "postgres" = production || backendRaw === "postgres" ? "postgres" : "memory";
  const supabaseUrl = str("SUPABASE_URL");
  const serviceKey = str("SUPABASE_SERVICE_ROLE_KEY");
  if (backend === "postgres") {
    if (!supabaseUrl) problems.push("SUPABASE_URL");
    if (!serviceKey) problems.push("SUPABASE_SERVICE_ROLE_KEY");
  }
  if (supabaseUrl) {
    try {
      const u = new URL(supabaseUrl);
      const local = ["localhost", "127.0.0.1", "[::1]"].includes(u.hostname);
      const okProto = u.protocol === "https:" || (u.protocol === "http:" && local && !production);
      if (!okProto || u.username || u.password || u.search || u.hash || (u.pathname !== "/" && u.pathname !== "")) problems.push("SUPABASE_URL");
    } catch {
      problems.push("SUPABASE_URL");
    }
  }

  const config: AppConfig = {
    production,
    maxBodyBytes: num("MAX_BODY_BYTES", 16 * 1024, 1024, 256 * 1024),
    requireHttps: env.REQUIRE_HTTPS === undefined ? production : env.REQUIRE_HTTPS === "true",
    allowedOrigins: origins,
    clientIpHeader: str("CLIENT_IP_HEADER")?.toLowerCase(),
    trustedProxyHops: num("TRUSTED_PROXY_HOPS", 1, 1, 5),
    rateLimit: {
      ipPerMinute: num("RATE_LIMIT_IP_PER_MINUTE", 60, 1, 100_000),
      userPerMinute: num("RATE_LIMIT_USER_PER_MINUTE", 30, 1, 100_000),
      turnPerMinute: num("RATE_LIMIT_TURN_PER_MINUTE", 5, 1, 1000),
    },
    quota: {
      maxAiCallsPerUserPerDay: num("QUOTA_USER_CALLS_PER_DAY", DEFAULT_APP_QUOTA.maxAiCallsPerUserPerDay, 0, 100_000),
      maxCostUsdPerUserPerDay: num("QUOTA_USER_COST_USD_PER_DAY", DEFAULT_APP_QUOTA.maxCostUsdPerUserPerDay, 0, 1000, false),
      maxCostUsdGlobalPerDay: num("QUOTA_GLOBAL_COST_USD_PER_DAY", DEFAULT_APP_QUOTA.maxCostUsdGlobalPerDay, 0, 100_000, false),
      assumedCostUsdPerCall: num("ASSUMED_COST_USD_PER_CALL", DEFAULT_APP_QUOTA.assumedCostUsdPerCall, 0, 10, false),
      maxOutOfScopePerDay: num("QUOTA_OUT_OF_SCOPE_PER_DAY", DEFAULT_MAX_OUT_OF_SCOPE_PER_DAY, 1, 1000),
    },
    breaker: DEFAULT_BREAKER,
    ai: {
      baseUrl,
      model: str("AI_MODEL", "OPENROUTER_MODEL"),
      fallbackModel: str("AI_FALLBACK_MODEL", "OPENROUTER_FALLBACK_MODEL"),
      timeoutMs: num("AI_TIMEOUT_MS", 25_000, 1000, 120_000),
      maxOutputTokens: num("AI_MAX_OUTPUT_TOKENS", 1600, 200, 4000),
      maxConcurrent: num("AI_MAX_CONCURRENT", 8, 1, 200),
      maxQueued: num("AI_MAX_QUEUED", 32, 0, 1000),
      price,
      responseCacheTtlMs: num("AI_CACHE_TTL_SECONDS", 3600, 0, 86_400) * 1000,
    },
    acceptedPolicyVersions: list("ACCEPTED_POLICY_VERSIONS"),
    storage: { backend },
  };
  if (config.quota.assumedCostUsdPerCall > config.quota.maxCostUsdPerUserPerDay && config.quota.maxAiCallsPerUserPerDay > 0) {
    problems.push("ASSUMED_COST_USD_PER_CALL");
  }
  if (production && !str("OPENROUTER_API_KEY_PROD")) problems.push("OPENROUTER_API_KEY_PROD");
  if (problems.length > 0) throw new ConfigError(`Configuration invalide : ${[...new Set(problems)].join(", ")}`);

  return {
    config,
    secrets: {
      // Une seule cle est lue, selon APP_ENV : jamais de repli de l'une sur l'autre.
      aiApiKey: production ? str("OPENROUTER_API_KEY_PROD") : str("OPENROUTER_API_KEY_DEV"),
      jwtSecret: str("SUPABASE_JWT_SECRET", "AUTH_JWT_SECRET"),
      jwks,
      jwtIssuer: str("SUPABASE_JWT_ISSUER", "AUTH_JWT_ISSUER"),
      supabaseUrl: supabaseUrl?.replace(/\/+$/, ""),
      serviceKey,
    },
  };
}
