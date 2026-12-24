import type { TurnContent } from "../contract/assistant.ts";
import { createOpenRouterClient } from "../openrouter/client.ts";
import { CircuitBreaker } from "../service/breaker.ts";
import { MemoryCache } from "../service/cache.ts";
import { RateLimiter } from "../service/ratelimit.ts";
import { Semaphore } from "../service/semaphore.ts";
import { QuotaTracker } from "../service/usage.ts";
import { PostgresConsentStore } from "../storage/postgres-consent.ts";
import { PostgresUsageStore } from "../storage/postgres-usage.ts";
import { createSupabaseAccounts } from "../storage/accounts.ts";
import { createRestRpc, type Rpc } from "../storage/rpc.ts";
import { AssistantStats, createApp, type AppDeps } from "./app.ts";
import { createJwtAuthenticator, denyAllAuthenticator } from "./auth.ts";
import { loadConfig, type Env } from "./config.ts";
import { MemoryConsentStore } from "./consent.ts";
import { consoleLogger } from "./logger.ts";

export interface BootOptions {
  fetchImpl?: typeof fetch;
  now?: () => number;
  logger?: AppDeps["logger"];
  consents?: AppDeps["consents"];
  quota?: AppDeps["quota"];
  accounts?: AppDeps["accounts"];
  /** Remplace l'acces Postgres (tests : faux client). Sans effet si le stockage est `memory`. */
  rpc?: Rpc;
  /** Remplace entierement l'appel au modele (tests, mode demonstration). */
  modelCaller?: NonNullable<AppDeps["model"]>["call"];
}

/**
 * Assemble l'application a partir de variables d'environnement. Le fournisseur de modele est interchangeable par
 * configuration : AI_BASE_URL (API compatible OpenAI : OpenRouter, Ollama, vLLM, llama.cpp...), AI_MODEL,
 * AI_FALLBACK_MODEL. La cle est OPENROUTER_API_KEY_DEV (APP_ENV=development, defaut) ou OPENROUTER_API_KEY_PROD (APP_ENV=production, obligatoire) : jamais l'une a la place de l'autre ; facultative pour un serveur local en developpement.
 * Retourne aussi la liste des avertissements de configuration (sans valeur).
 */
export function buildApp(env: Env, o: BootOptions = {}) {
  const { config, secrets } = loadConfig(env);
  const warnings: string[] = [];
  const now = o.now ?? Date.now;

  let authenticator = denyAllAuthenticator;
  if (secrets.jwtSecret || (secrets.jwks && secrets.jwks.length > 0)) {
    authenticator = createJwtAuthenticator({ hs256Secret: secrets.jwtSecret, jwks: secrets.jwks, issuer: secrets.jwtIssuer });
  } else warnings.push("Aucune cle de verification des jetons (SUPABASE_JWT_SECRET ou SUPABASE_JWKS) : toutes les requetes authentifiees seront refusees.");

  let model: AppDeps["model"];
  if (o.modelCaller && config.ai.model) {
    model = { call: o.modelCaller, model: config.ai.model, fallbackModel: config.ai.fallbackModel };
  } else if (config.ai.model) {
    const local = !config.production ? ["localhost", "127.0.0.1", "[::1]"] : [];
    const call = createOpenRouterClient({
      ...(secrets.aiApiKey ? { apiKey: secrets.aiApiKey } : {}),
      ...(config.ai.baseUrl ? { baseUrl: config.ai.baseUrl } : {}),
      timeoutMs: config.ai.timeoutMs,
      maxTokens: config.ai.maxOutputTokens,
      allowInsecureHosts: local,
      ...(o.fetchImpl ? { fetchImpl: o.fetchImpl } : {}),
    });
    model = { call, model: config.ai.model, fallbackModel: config.ai.fallbackModel };
    if (!secrets.aiApiKey && (!config.ai.baseUrl || !/^https?:\/\/(localhost|127\.0\.0\.1|\[::1\])/.test(config.ai.baseUrl))) {
      warnings.push("Cle API absente (OPENROUTER_API_KEY_DEV) alors que le fournisseur n'est pas local : les appels IA echoueront.");
    }
  } else warnings.push("AI_MODEL absent : le service IA est desactive (503 ai_unavailable).");

  // Stockage : Postgres (obligatoire en production, verifie par loadConfig) ou memoire (developpement, tests).
  let consents: AppDeps["consents"] | undefined = o.consents;
  let quota: AppDeps["quota"] | undefined = o.quota;
  let accounts: AppDeps["accounts"] = o.accounts;
  if (config.storage.backend === "postgres") {
    const rpc =
      o.rpc ??
      createRestRpc({
        url: secrets.supabaseUrl!,
        serviceKey: secrets.serviceKey!,
        ...(o.fetchImpl ? { fetchImpl: o.fetchImpl } : {}),
      });
    consents ??= new PostgresConsentStore(rpc);
    accounts ??= createSupabaseAccounts({
      url: secrets.supabaseUrl!,
      serviceKey: secrets.serviceKey!,
      ...(o.fetchImpl ? { fetchImpl: o.fetchImpl } : {}),
    });
    quota ??= new PostgresUsageStore(rpc, config.quota, now);
  } else {
    warnings.push("Stockage en memoire (STORAGE_BACKEND absent) : consentements et quotas perdus au redemarrage. Developpement et tests uniquement.");
  }

  const rl = config.rateLimit;
  const deps: AppDeps = {
    config,
    authenticator,
    consents: consents ?? new MemoryConsentStore(),
    accounts,
    model,
    quota: quota ?? new QuotaTracker(config.quota),
    gate: new Semaphore(config.ai.maxConcurrent, config.ai.maxQueued),
    breaker: new CircuitBreaker(config.breaker),
    ipLimiter: new RateLimiter({ limit: rl.ipPerMinute }),
    userLimiter: new RateLimiter({ limit: rl.userPerMinute }),
    turnLimiter: new RateLimiter({ limit: rl.turnPerMinute }),
    cache: new MemoryCache<TurnContent>({ maxEntries: 2000 }),
    logger: o.logger ?? consoleLogger,
    now,
    stats: new AssistantStats(),
  };
  return { app: createApp(deps), deps, warnings };
}
