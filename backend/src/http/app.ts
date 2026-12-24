import { Buffer } from "node:buffer";
import { createHash, randomBytes } from "node:crypto";
import { Hono, type Context } from "hono";
import { routePath } from "hono/route";
import { localReply, turnCacheKey } from "../assistant/local.ts";
import { ASSISTANT_PROMPT_VERSION } from "../assistant/prompt.ts";
import { detectDistress, pausedText, refusalContent } from "../assistant/refusals.ts";
import { runAssistantTurn } from "../assistant/turn.ts";
import { asModelOutput, validateTurnOutput } from "../assistant/validate.ts";
import {
  ASSISTANT_SCHEMA_VERSION,
  MAX_CLOCK_SKEW_DAYS,
  SUPPORTED_ASSISTANT_SCHEMA_VERSIONS,
  normalizeTurnRequest,
  turnRequestSchema,
  type AssistantErrorCode,
  type OutOfScopeKind,
  type Scope,
  type TurnContent,
  type TurnResponse,
} from "../contract/assistant.ts";
import { toEpochDay } from "../events/dates.ts";
import type { ModelCaller } from "../openrouter/client.ts";
import type { CircuitBreaker } from "../service/breaker.ts";
import type { CacheStore } from "../service/cache.ts";
import { guardCalls, type GuardRefusal } from "../service/guard.ts";
import type { RateLimiter } from "../service/ratelimit.ts";
import type { Semaphore } from "../service/semaphore.ts";
import { outOfScopeLimit, type QuotaStore } from "../service/usage.ts";
import type { AccountStore } from "../storage/accounts.ts";
import type { AuthIdentity, Authenticator } from "./auth.ts";
import type { AppConfig } from "./config.ts";
import { CONSENT_KEYS, type ConsentKey, type ConsentStore } from "./consent.ts";
import type { Logger, LogFields } from "./logger.ts";

export const API_VERSION = "1.0.0";
/** Age maximal de la derniere connexion pour supprimer un compte. */
export const REAUTH_MAX_AGE_SECONDS = 5 * 60;

export class AssistantStats {
  requests = 0;
  accepted = 0;
  localReplies = 0;
  cacheHits = 0;
  firstPassValid = 0;
  retried = 0;
  rejectedOutput = 0;
  providerErrors = 0;
  /** Demandes classees hors perimetre (phrase fixe servie), par categorie. */
  outOfScope: Record<string, number> = {};
  /** Reponses du modele remplacees par la reponse neutre fixe (mot-piege, extrait du prompt, longueur). */
  guarded = 0;
  /** Messages d'aide fixes servis sans appel au modele (detresse detectee localement). */
  distressLocal = 0;
  refused: Record<string, number> = {};
  tokensIn = 0;
  tokensOut = 0;
  costUsd = 0;
  refuse(kind: string): void {
    this.refused[kind] = (this.refused[kind] ?? 0) + 1;
  }
}

export interface AppDeps {
  config: AppConfig;
  authenticator: Authenticator;
  consents: ConsentStore;
  /** Absent : stockage en memoire, aucun compte a supprimer (503). */
  accounts?: AccountStore | undefined;
  /** Absent : le service IA n'est pas configure (503 ai_unavailable). */
  model?: { call: ModelCaller; model: string; fallbackModel?: string | undefined } | undefined;
  quota: QuotaStore;
  gate: Semaphore;
  breaker: CircuitBreaker;
  ipLimiter: RateLimiter;
  userLimiter: RateLimiter;
  turnLimiter: RateLimiter;
  cache: CacheStore<TurnContent>;
  logger: Logger;
  now: () => number;
  stats: AssistantStats;
}

type Env = { Variables: { rid: string; code: string | undefined; user: string | undefined; extra: Partial<LogFields> } };
type Ctx = Context<Env>;

const shortHash = (id: string): string => createHash("sha256").update(id).digest("hex").slice(0, 10);

const STATUS: Record<AssistantErrorCode, number> = {
  invalid_request: 400,
  unauthorized: 401,
  reauth_required: 401,
  consent_required: 403,
  not_found: 404,
  payload_too_large: 413,
  unsupported_schema_version: 422,
  quota_exceeded: 429,
  assistant_paused: 429,
  rate_limited: 429,
  ai_unavailable: 503,
  ai_busy: 503,
  ai_timeout: 504,
  ai_invalid_response: 502,
  internal_error: 500,
};

interface Fail {
  retryAfter?: number;
  retryable?: boolean;
  details?: Record<string, unknown>;
  status?: number;
}

function fail(c: Ctx, code: AssistantErrorCode, o: Fail = {}): Response {
  c.set("code", code);
  const status = o.status ?? STATUS[code];
  const body = {
    error: {
      code,
      request_id: c.get("rid"),
      ...(o.retryable !== undefined ? { retryable: o.retryable } : {}),
      ...(o.retryAfter !== undefined ? { retry_after_seconds: o.retryAfter } : {}),
      ...(o.details ? { details: o.details } : {}),
    },
  };
  const headers: Record<string, string> = {};
  if (o.retryAfter !== undefined) headers["retry-after"] = String(o.retryAfter);
  if (code === "unauthorized") headers["www-authenticate"] = "Bearer";
  return c.json(body, status as 400, headers);
}

function clientIp(c: Ctx, cfg: AppConfig): string {
  const SAFE = /^[0-9a-fA-F:.]{2,45}$/;
  if (cfg.clientIpHeader) {
    const raw = c.req.header(cfg.clientIpHeader);
    if (raw) {
      const parts = raw.split(",").map((s) => s.trim());
      const v = parts[Math.max(0, parts.length - cfg.trustedProxyHops)];
      if (v && SAFE.test(v)) return v;
    }
  }
  const sock = (c.env as { remoteAddress?: string } | undefined)?.remoteAddress;
  return sock && SAFE.test(sock) ? sock : "unknown";
}

/** Lit le corps JSON avec un plafond strict : refus avant lecture complete si Content-Length depasse, arret du flux sinon. */
async function readJson(c: Ctx, max: number): Promise<{ ok: true; value: unknown } | { ok: false; res: Response }> {
  const type = (c.req.header("content-type") ?? "").split(";")[0]!.trim().toLowerCase();
  if (type !== "application/json") return { ok: false, res: fail(c, "invalid_request", { status: 415, details: { reason: "content_type" } }) };
  const declared = Number(c.req.header("content-length"));
  if (Number.isFinite(declared) && declared > max) return { ok: false, res: fail(c, "payload_too_large") };
  const body = c.req.raw.body;
  if (!body) return { ok: false, res: fail(c, "invalid_request", { details: { reason: "empty_body" } }) };
  const reader = body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > max) {
      await reader.cancel().catch(() => {});
      return { ok: false, res: fail(c, "payload_too_large") };
    }
    chunks.push(value);
  }
  try {
    const text = new TextDecoder("utf-8", { fatal: true }).decode(Buffer.concat(chunks));
    return { ok: true, value: JSON.parse(text) };
  } catch {
    return { ok: false, res: fail(c, "invalid_request", { details: { reason: "bad_json" } }) };
  }
}

/** Chemins et motifs de rejet seulement (jamais la valeur saisie). */
function issuesToDetails(issues: readonly { path: PropertyKey[]; message: string; code: string }[]): Record<string, unknown> {
  const fields = issues.slice(0, 10).map((i) => ({
    path: i.path.map(String).join("."),
    reason: i.code === "custom" ? i.message : i.code,
  }));
  return { fields };
}

function secondsUntilUtcMidnight(now: number): number {
  const d = new Date(now);
  return Math.max(1, Math.ceil((Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() + 1) - now) / 1000));
}

function chunkReply(text: string): string[] {
  const words = text.split(/(?<=\s)/);
  const out: string[] = [];
  let cur = "";
  for (const w of words) {
    if (cur.length + w.length > 24 && cur) {
      out.push(cur);
      cur = "";
    }
    cur += w;
  }
  if (cur) out.push(cur);
  return out;
}

/**
 * SSE : le texte est diffuse APRES validation complete (aucun texte non verifie ne part), par petits morceaux.
 * Pas de gain de latence : il sert a l'affichage progressif et fixe le format pour un vrai flux plus tard.
 * Evenements : `reply` (morceaux), `result` (objet complet, reply compris), `done`.
 */
function sseResponse(c: Ctx, body: TurnResponse): Response {
  const enc = new TextEncoder();
  const ev = (name: string, data: unknown) => enc.encode(`event: ${name}\ndata: ${JSON.stringify(data)}\n\n`);
  const stream = new ReadableStream<Uint8Array>({
    start(ctl) {
      for (const delta of chunkReply(body.reply)) ctl.enqueue(ev("reply", { delta }));
      ctl.enqueue(ev("result", body));
      ctl.enqueue(ev("done", {}));
      ctl.close();
    },
  });
  return new Response(stream, { status: 200, headers: { "content-type": "text/event-stream; charset=utf-8", "cache-control": "no-store", "x-accel-buffering": "no" } });
}

export function createApp(d: AppDeps): Hono<Env> {
  const app = new Hono<Env>();
  const cfg = d.config;

  // ---------- Garde commune : identifiant de requete, HTTPS, CORS, debit par IP, en-tetes, journal ----------
  app.use("*", async (c, next) => {
    const started = d.now();
    c.set("rid", `req_${randomBytes(6).toString("hex")}`);
    c.set("extra", {});
    const origin = c.req.header("origin");
    const corsOk = origin !== undefined && cfg.allowedOrigins.includes(origin);

    let early: Response | undefined;
    if (cfg.requireHttps && c.req.header("x-forwarded-proto") === "http") {
      early = fail(c, "invalid_request", { details: { reason: "https_required" } });
    } else if (c.req.method === "OPTIONS") {
      early = new Response(null, { status: 204 });
    } else {
      const lim = d.ipLimiter.hit(`ip:${clientIp(c, cfg)}`, d.now());
      if (!lim.ok) early = fail(c, "rate_limited", { retryAfter: lim.retryAfterSeconds, retryable: true });
    }
    if (early) c.res = early;
    else await next();

    const h = c.res.headers;
    h.set("x-request-id", c.get("rid"));
    h.set("x-content-type-options", "nosniff");
    h.set("referrer-policy", "no-referrer");
    if (!h.has("cache-control")) h.set("cache-control", "no-store");
    if (cfg.requireHttps) h.set("strict-transport-security", "max-age=31536000; includeSubDomains");
    h.append("vary", "Origin");
    if (corsOk) {
      h.set("access-control-allow-origin", origin);
      if (c.req.method === "OPTIONS") {
        h.set("access-control-allow-methods", "GET, POST, PUT, OPTIONS");
        h.set("access-control-allow-headers", "authorization, content-type, accept");
        h.set("access-control-max-age", "600");
      }
      h.set("access-control-expose-headers", "x-request-id, x-quota-remaining, retry-after");
    }
    d.logger.log({
      event: "request",
      request_id: c.get("rid"),
      method: c.req.method,
      route: routePath(c, -1) === "/*" ? "unmatched" : routePath(c, -1),
      status: c.res.status,
      latency_ms: Math.max(0, d.now() - started),
      ...(c.get("code") ? { code: c.get("code") as string } : {}),
      ...(c.get("user") ? { user: c.get("user") as string } : {}),
      ...c.get("extra"),
    });
  });

  app.notFound((c) => fail(c, "not_found"));
  app.onError((_err, c) => fail(c, "internal_error", { retryable: true }));

  /** Jeton verifie (identifiant tire du jeton, jamais du corps) puis debit par personne. */
  async function authenticate(c: Ctx, turn = false): Promise<AuthIdentity | Response> {
    const id = await d.authenticator.verify(c.req.header("authorization"), d.now());
    if (!id) return fail(c, "unauthorized");
    c.set("user", shortHash(id.userId));
    const lim = d.userLimiter.hit(`u:${id.userId}`, d.now());
    if (!lim.ok) return fail(c, "rate_limited", { retryAfter: lim.retryAfterSeconds, retryable: true });
    if (turn) {
      const t = d.turnLimiter.hit(`t:${id.userId}`, d.now());
      if (!t.ok) return fail(c, "rate_limited", { retryAfter: t.retryAfterSeconds, retryable: true });
    }
    return id;
  }

  // ---------- Routes ----------
  app.get("/v1/health", (c) =>
    c.json({ status: "ok", api_version: API_VERSION, supported_schema_versions: [...SUPPORTED_ASSISTANT_SCHEMA_VERSIONS] }),
  );

  const consentsView = (s: Awaited<ReturnType<ConsentStore["get"]>>) =>
    Object.fromEntries(
      CONSENT_KEYS.map((k) => [k, { granted: s[k]?.granted ?? false, updated_at: s[k]?.updated_at ?? null, policy_version: s[k]?.policy_version ?? null }]),
    );

  app.get("/v1/consents", async (c) => {
    const a = await authenticate(c);
    if (a instanceof Response) return a;
    return c.json(consentsView(await d.consents.get(a.userId)));
  });

  app.put("/v1/consents", async (c) => {
    const a = await authenticate(c);
    if (a instanceof Response) return a;
    const body = await readJson(c, 2048);
    if (!body.ok) return body.res;
    const v = body.value as Record<string, unknown> | null;
    const allowed = new Set(["policy_version", ...CONSENT_KEYS]);
    if (!v || typeof v !== "object" || Array.isArray(v) || Object.keys(v).some((k) => !allowed.has(k))) {
      return fail(c, "invalid_request", { details: { fields: [{ path: "root", reason: "unrecognized_keys" }] } });
    }
    const pv = v.policy_version;
    const patch: Partial<Record<ConsentKey, boolean>> = {};
    for (const k of CONSENT_KEYS) {
      if (v[k] === undefined) continue;
      if (typeof v[k] !== "boolean") return fail(c, "invalid_request", { details: { fields: [{ path: k, reason: "invalid_type" }] } });
      patch[k] = v[k] as boolean;
    }
    if (typeof pv !== "string" || pv.length < 1 || pv.length > 32 || !/^[A-Za-z0-9._-]+$/.test(pv) || Object.keys(patch).length === 0) {
      return fail(c, "invalid_request", { details: { fields: [{ path: "policy_version", reason: "invalid" }] } });
    }
    const grants = Object.values(patch).some((x) => x);
    if (grants && cfg.acceptedPolicyVersions.length > 0 && !cfg.acceptedPolicyVersions.includes(pv)) {
      return fail(c, "invalid_request", { details: { fields: [{ path: "policy_version", reason: "unsupported_version" }] } });
    }
    const next = await d.consents.update(a.userId, patch, pv, new Date(d.now()).toISOString());
    return c.json(consentsView(next));
  });

  // Suppression definitive (RGPD, App Store). Un compte avec adresse doit venir de se reconnecter : un telephone
  // laisse ouvert ou un jeton vole ne suffit pas. Une session anonyme n'a rien pour se reconnecter : pas d'exigence.
  app.post("/v1/account/deletion", async (c) => {
    const a = await authenticate(c);
    if (a instanceof Response) return a;
    const body = await readJson(c, 256);
    if (!body.ok) return body.res;
    const v = body.value as Record<string, unknown> | null;
    if (!v || typeof v !== "object" || Array.isArray(v) || v.confirm !== true || Object.keys(v).length !== 1) {
      return fail(c, "invalid_request", { details: { fields: [{ path: "confirm", reason: "invalid" }] } });
    }
    if (!a.anonymous) {
      const age = a.authenticatedAt === undefined ? Infinity : d.now() / 1000 - a.authenticatedAt;
      if (age > REAUTH_MAX_AGE_SECONDS) return fail(c, "reauth_required");
    }
    if (!d.accounts) return fail(c, "internal_error", { status: 503, retryable: false });
    try {
      await d.accounts.remove(a.userId);
    } catch {
      return fail(c, "internal_error", { status: 503, retryable: true });
    }
    return c.json({ status: "completed" }, 202);
  });

  app.post("/v1/assistant/turn", async (c) => {
    d.stats.requests += 1;
    const extra = c.get("extra");
    const a = await authenticate(c, true);
    if (a instanceof Response) {
      d.stats.refuse(c.get("code") ?? "auth");
      return a;
    }
    const body = await readJson(c, cfg.maxBodyBytes);
    if (!body.ok) return body.res;

    // Version du contrat d'abord : une app plus ancienne ou plus recente recoit un code clair, pas une erreur de forme.
    const sv = (body.value as { schema_version?: unknown } | null)?.schema_version;
    if (typeof sv === "number" && !(SUPPORTED_ASSISTANT_SCHEMA_VERSIONS as readonly number[]).includes(sv)) {
      return fail(c, "unsupported_schema_version", { details: { supported_schema_versions: [...SUPPORTED_ASSISTANT_SCHEMA_VERSIONS] } });
    }
    const parsed = turnRequestSchema.safeParse(body.value);
    if (!parsed.success) return fail(c, "invalid_request", { details: issuesToDetails(parsed.error.issues) });
    const input = normalizeTurnRequest(parsed.data);

    const skew = Math.abs(toEpochDay(input.today) - Math.floor(d.now() / 86_400_000));
    if (skew > MAX_CLOCK_SKEW_DAYS) return fail(c, "invalid_request", { details: { fields: [{ path: "context.today", reason: "clock_skew" }] } });

    const meta = async (local: boolean): Promise<TurnResponse["meta"]> => ({
      request_id: c.get("rid"),
      // Lecture informative : une panne du stockage n'empeche pas de repondre. `null` = inconnu, jamais 0 : l'app iOS
      // comprend 0 comme « quota epuise » et cesserait d'appeler le serveur jusqu'au lendemain.
      quota_remaining: await Promise.resolve(d.quota.remainingCalls(a.userId, d.now())).catch(() => null),
      dropped_context_items: input.droppedContext,
      local,
    });
    const respond = async (content: TurnContent, local: boolean, scope: Scope = "in_scope", kind?: OutOfScopeKind): Promise<Response> => {
      const full: TurnResponse = { ...content, meta: { ...(await meta(local)), scope, ...(kind ? { out_of_scope_kind: kind } : {}) } };
      extra.scope = scope;
      if (kind) extra.out_of_scope_kind = kind;
      const wantsSse = (c.req.header("accept") ?? "").includes("text/event-stream");
      const res = wantsSse ? sseResponse(c, full) : c.json(full);
      if (full.meta.quota_remaining !== null) res.headers.set("x-quota-remaining", String(full.meta.quota_remaining));
      d.stats.accepted += 1;
      return res;
    };

    // 1. Reponses locales (remerciements, salutations) : aucun envoi, aucun cout, pas besoin de consentement.
    const local = localReply(input);
    if (local) {
      d.stats.localReplies += 1;
      extra.cache = "local";
      return await respond(local, true);
    }

    // 1 bis. Detresse explicite : message d'aide FIXE, sans modele, sans consentement, jamais compte ni refuse.
    if (detectDistress(input.message)) {
      d.stats.distressLocal += 1;
      extra.cache = "local";
      return await respond(refusalContent(input, "distress"), true, "out_of_scope", "distress");
    }

    // 2. Consentement lu cote serveur (preuve horodatee), jamais fourni par le client.
    const consent = (await d.consents.get(a.userId)).ai_text_processing;
    if (!consent?.granted || (cfg.acceptedPolicyVersions.length > 0 && !cfg.acceptedPolicyVersions.includes(consent.policy_version))) {
      d.stats.refuse("consent_required");
      return fail(c, "consent_required", { details: { consent: "ai_text_processing" } });
    }
    if (!d.model) {
      d.stats.refuse("ai_not_configured");
      return fail(c, "ai_unavailable", { retryable: false });
    }

    // 2 bis. Pause : trop de demandes hors perimetre aujourd'hui pour cette installation (lecture seule, aucun appel).
    let oosToday: number;
    try {
      oosToday = await d.quota.outOfScopeCount(a.userId, d.now());
    } catch {
      extra.refusal = "storage";
      d.stats.refuse("storage");
      return fail(c, "ai_unavailable", { retryable: true, retryAfter: 30 });
    }
    if (oosToday >= outOfScopeLimit(d.config.quota)) {
      extra.refusal = "out_of_scope_limit";
      d.stats.refuse("assistant_paused");
      return fail(c, "assistant_paused", {
        retryable: false,
        retryAfter: secondsUntilUtcMidnight(d.now()),
        details: { reason: "out_of_scope_limit", message: pausedText(input.language, input.tone) },
      });
    }

    // 3. Cache des reponses identiques (par personne), revalide contre le contexte courant : aucun appel, aucun cout.
    const key = turnCacheKey(a.userId, input);
    if (cfg.ai.responseCacheTtlMs > 0) {
      const hit = await d.cache.get(key, d.now());
      if (hit) {
        const re = validateTurnOutput(asModelOutput(hit), input);
        if (re.ok && re.source === "model") {
          d.stats.cacheHits += 1;
          extra.cache = "hit";
          return await respond(re.value, false, re.scope);
        }
      }
    }

    // 4. Appel IA garde : quota reserve avant chaque requete, concurrence plafonnee, disjoncteur.
    const g = guardCalls({ quota: d.quota, gate: d.gate, breaker: d.breaker, now: d.now }, a.userId, d.model.call);
    const report = await runAssistantTurn(input, g.call, {
      models: { primary: d.model.model, fallback: d.model.fallbackModel },
      maxTokens: cfg.ai.maxOutputTokens,
      deadlineMs: cfg.ai.timeoutMs * 2,
      shouldStop: () => g.refusal() !== null,
    });

    const reported = report.usage.costUsd;
    const price = cfg.ai.price;
    const estimated = reported ?? (price ? report.usage.inputTokens * price.input + report.usage.outputTokens * price.output : g.costUsd());
    d.stats.tokensIn += report.usage.inputTokens;
    d.stats.tokensOut += report.usage.outputTokens;
    d.stats.costUsd += estimated;
    if (report.attempts > 1) d.stats.retried += 1;
    if (report.acceptedAttempt === 1) d.stats.firstPassValid += 1;
    Object.assign(extra, {
      model: d.model.model.replace(/[^A-Za-z0-9_.:\/-]/g, "").slice(0, 64),
      prompt_version: ASSISTANT_PROMPT_VERSION,
      attempts: report.attempts,
      first_pass_valid: report.acceptedAttempt === 1,
      repairs: report.repairs,
      tokens_in: report.usage.inputTokens,
      tokens_out: report.usage.outputTokens,
      cost_usd: Number(estimated.toFixed(6)),
      cost_estimated: reported === null,
      cache: "miss",
      ...(report.outcome.status === "rejected" ? { reject_codes: report.attemptCodes.at(-1)!.slice(0, 6).join(",") } : {}),
      ...(report.outcome.status === "error" && report.outcome.httpStatus !== undefined ? { provider_status: report.outcome.httpStatus } : {}),
    } satisfies Partial<LogFields>);

    if (report.outcome.status === "accepted") {
      const ok = report.outcome;
      if (ok.source === "fixed_refusal" && ok.outOfScopeKind) {
        // Hors perimetre : le texte et les actions du modele ont ete ignores ; phrase fixe. Le tour a consomme le quota
        // (le modele a ete appele) et compte dans le plafond de demandes hors perimetre, sauf detresse (jamais pause pour avoir demande de l'aide).
        d.stats.outOfScope[ok.outOfScopeKind] = (d.stats.outOfScope[ok.outOfScopeKind] ?? 0) + 1;
        if (ok.outOfScopeKind !== "distress") {
          try {
            await d.quota.recordOutOfScope(a.userId, d.now());
          } catch {
            /* au mieux : la reponse est deja prete, le plafond de calls par jour reste la garde de cout */
          }
        }
        return await respond(ok.value, false, "out_of_scope", ok.outOfScopeKind);
      }
      if (ok.source === "fixed_guard") {
        // Le modele a obei a une injection ou recite son prompt : reponse neutre fixe, jamais mise en cache.
        d.stats.guarded += 1;
        if (ok.guard) extra.guard = ok.guard;
        return await respond(ok.value, false, "in_scope");
      }
      // Un programme porte des dates calculees par le serveur : il n'est pas rejouable comme sortie de modele, donc jamais mis en cache.
      const hasProgram = ok.value.actions.some((x) => x.type === "create_program");
      if (cfg.ai.responseCacheTtlMs > 0 && !hasProgram) await d.cache.set(key, ok.value, cfg.ai.responseCacheTtlMs, d.now());
      return await respond(ok.value, false, ok.scope);
    }

    const refusal = g.refusal();
    if (refusal) {
      extra.refusal = refusal;
      d.stats.refuse(refusal);
      return refusalResponse(c, refusal, d);
    }
    if (report.outcome.status === "rejected") {
      d.stats.rejectedOutput += 1;
      return fail(c, "ai_invalid_response", { retryable: false });
    }
    d.stats.providerErrors += 1;
    if (report.outcome.status === "error" && report.outcome.kind === "timeout") return fail(c, "ai_timeout", { retryable: true });
    return fail(c, "ai_unavailable", { retryable: true, retryAfter: 30 });
  });

  return app;
}

function refusalResponse(c: Ctx, refusal: GuardRefusal, d: AppDeps): Response {
  switch (refusal) {
    case "user_calls":
    case "user_cost":
      return fail(c, "quota_exceeded", { retryable: false, retryAfter: secondsUntilUtcMidnight(d.now()), details: { scope: "user" } });
    case "global_cost":
      return fail(c, "ai_unavailable", { retryable: true, retryAfter: secondsUntilUtcMidnight(d.now()) });
    case "busy":
      return fail(c, "ai_busy", { retryable: true, retryAfter: 5 });
    case "storage":
      // Stockage des quotas indisponible : on refuse l'appel (pas de depense non comptee) ; l'app bascule sur son repli local.
      return fail(c, "ai_unavailable", { retryable: true, retryAfter: 30 });
    case "circuit_open":
      return fail(c, "ai_unavailable", { retryable: true, retryAfter: d.breaker.retryAfterSeconds(d.now()) || 30 });
  }
}

export { ASSISTANT_SCHEMA_VERSION };
