import type { ChatMessage } from "./prompt.ts";

export type ResponseMode = "json_schema" | "json_object" | "plain";

export interface Usage {
  inputTokens: number;
  outputTokens: number;
  /** Cout en USD rapporte par OpenRouter (usage.cost), sinon null. */
  costUsd: number | null;
}

export type CallResult =
  | { ok: true; content: string; usage: Usage; latencyMs: number; mode: ResponseMode }
  | {
      ok: false;
      kind: "timeout" | "network" | "http" | "empty" | "bad_envelope";
      /** Code HTTP seulement : jamais le corps de la reponse (il pourrait citer le contenu envoye). */
      status?: number;
      latencyMs: number;
      usage: Usage;
    };

export interface CallInput {
  model: string;
  messages: ChatMessage[];
  jsonSchema: Record<string, unknown>;
  /** Nom du schema (etiquette du response_format). */
  schemaName?: string;
  /** Plafond de jetons de sortie pour cet appel (defaut : celui du client). */
  maxTokens?: number;
  /**
   * Appele AVANT chaque requete HTTP supplementaire (repli json_schema -> json_object -> plain). Retourne `false`
   * pour l'interdire (quota) : le client s'arrete alors sur l'echec en cours. La premiere requete est
   * reservee par l'appelant avant d'invoquer le client.
   */
  beforeExtraRequest?: () => boolean | Promise<boolean>;
}
export type ModelCaller = (input: CallInput) => Promise<CallResult>;

export interface ClientOptions {
  /** Absente ou vide : aucune en-tete d'autorisation (serveur auto-heberge local, ex. Ollama). */
  apiKey?: string;
  baseUrl?: string;
  timeoutMs?: number;
  maxTokens?: number;
  fetchImpl?: typeof fetch;
  /** Taille maximale de la reponse lue, en octets (defaut 64 Ko). */
  maxResponseBytes?: number;
  /** Hotes pour lesquels http est tolere (tests locaux uniquement). Vide par defaut : https obligatoire. */
  allowInsecureHosts?: string[];
  /**
   * Champs propres a OpenRouter (usage.include, provider.require_parameters). Par defaut : actifs seulement si
   * l'hote est openrouter.ai ; un serveur compatible OpenAI (Ollama, vLLM, llama.cpp) ne les recoit pas.
   */
  openRouterExtensions?: boolean;
}

export const MAX_RESPONSE_BYTES = 64 * 1024;

/** https obligatoire, sans identifiants dans l'URL ; http seulement pour un hote explicitement autorise (tests). */
export function validateBaseUrl(raw: string, allowInsecureHosts: readonly string[] = []): string {
  let u: URL;
  try {
    u = new URL(raw);
  } catch {
    throw new Error("OPENROUTER_BASE_URL invalide");
  }
  const insecureOk = u.protocol === "http:" && allowInsecureHosts.includes(u.hostname);
  if (u.protocol !== "https:" && !insecureOk) throw new Error("OPENROUTER_BASE_URL doit utiliser https");
  if (u.username !== "" || u.password !== "") throw new Error("OPENROUTER_BASE_URL ne doit pas contenir d'identifiants");
  if (u.search !== "" || u.hash !== "") throw new Error("OPENROUTER_BASE_URL ne doit pas contenir de parametres");
  return u.toString().replace(/\/+$/, "");
}

/** Lit le corps en flux et s'arrete au-dela de `max` octets (retourne null). */
async function readBounded(res: Response, max: number): Promise<string | null> {
  const declared = Number(res.headers.get("content-length"));
  if (Number.isFinite(declared) && declared > max) {
    await res.body?.cancel().catch(() => {});
    return null;
  }
  if (!res.body) {
    const t = await res.text();
    return new TextEncoder().encode(t).length > max ? null : t;
  }
  const reader = res.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > max) {
      await reader.cancel().catch(() => {});
      return null;
    }
    chunks.push(value);
  }
  const all = new Uint8Array(total);
  let off = 0;
  for (const c of chunks) {
    all.set(c, off);
    off += c.byteLength;
  }
  return new TextDecoder().decode(all);
}

export const DEFAULT_BASE_URL = "https://openrouter.ai/api/v1";
const NO_USAGE: Usage = { inputTokens: 0, outputTokens: 0, costUsd: null };

// Statuts qui signalent « ce modele ou fournisseur ne gere pas ce mode de sortie » : on descend d'un cran.
const UNSUPPORTED_STATUS = new Set([400, 404, 422]);
const LADDER: ResponseMode[] = ["json_schema", "json_object", "plain"];

/**
 * Client OpenRouter minimal. Aucune journalisation : ni la cle, ni les messages, ni la reponse ne sont ecrits
 * nulle part, et les erreurs ne portent que un genre et un code HTTP.
 */
export function createOpenRouterClient(opts: ClientOptions): ModelCaller {
  const baseUrl = validateBaseUrl(opts.baseUrl ?? DEFAULT_BASE_URL, opts.allowInsecureHosts);
  const maxBytes = opts.maxResponseBytes ?? MAX_RESPONSE_BYTES;
  const timeoutMs = opts.timeoutMs ?? 20_000;
  const maxTokens = opts.maxTokens ?? 700;
  const doFetch = opts.fetchImpl ?? fetch;
  const extensions = opts.openRouterExtensions ?? new URL(baseUrl).hostname.endsWith("openrouter.ai");
  const headers: Record<string, string> = { "content-type": "application/json" };
  if (opts.apiKey) headers.authorization = `Bearer ${opts.apiKey}`;
  // Mode retenu par modele apres un premier repli (evite de refaire l'echec a chaque appel).
  const learned = new Map<string, number>();

  async function once(input: CallInput, mode: ResponseMode): Promise<CallResult> {
    const started = performance.now();
    const elapsed = () => Math.round(performance.now() - started);
    const body: Record<string, unknown> = {
      model: input.model,
      messages: input.messages,
      temperature: 0,
      max_tokens: input.maxTokens ?? maxTokens,
    };
    if (extensions) body.usage = { include: true };
    if (mode === "json_schema") {
      body.response_format = {
        type: "json_schema",
        json_schema: { name: input.schemaName ?? "goal_selection", strict: false, schema: input.jsonSchema },
      };
      if (extensions) body.provider = { require_parameters: true };
    } else if (mode === "json_object") {
      body.response_format = { type: "json_object" };
    }

    let res: Response;
    let text: string;
    try {
      res = await doFetch(`${baseUrl}/chat/completions`, {
        method: "POST",
        headers,
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(timeoutMs),
        redirect: "error",
      });
      if (!res.ok) {
        await res.body?.cancel().catch(() => {});
        return { ok: false, kind: "http", status: res.status, latencyMs: elapsed(), usage: NO_USAGE };
      }
      const raw = await readBounded(res, maxBytes);
      if (raw === null) return { ok: false, kind: "bad_envelope", latencyMs: elapsed(), usage: NO_USAGE };
      text = raw;
    } catch (e) {
      const name = (e as { name?: string } | null)?.name;
      const kind = name === "TimeoutError" || name === "AbortError" ? "timeout" : "network";
      return { ok: false, kind, latencyMs: elapsed(), usage: NO_USAGE };
    }

    let envelope: unknown;
    try {
      envelope = JSON.parse(text);
    } catch {
      return { ok: false, kind: "bad_envelope", latencyMs: elapsed(), usage: NO_USAGE };
    }
    const env = envelope as {
      choices?: { message?: { content?: unknown } }[];
      usage?: { prompt_tokens?: unknown; completion_tokens?: unknown; cost?: unknown };
    };
    const num = (v: unknown) => (typeof v === "number" && Number.isFinite(v) && v >= 0 ? v : 0);
    const usage: Usage = {
      inputTokens: num(env.usage?.prompt_tokens),
      outputTokens: num(env.usage?.completion_tokens),
      costUsd: typeof env.usage?.cost === "number" && env.usage.cost >= 0 ? env.usage.cost : null,
    };
    const content = env.choices?.[0]?.message?.content;
    if (typeof content !== "string" || content.trim() === "") {
      return { ok: false, kind: "empty", latencyMs: elapsed(), usage };
    }
    return { ok: true, content, usage, latencyMs: elapsed(), mode };
  }

  return async (input) => {
    let level = learned.get(input.model) ?? 0;
    let totalLatency = 0;
    for (let sent = 0; ; sent++) {
      if (sent > 0 && input.beforeExtraRequest && !(await input.beforeExtraRequest())) {
        return { ok: false, kind: "http", status: 429, latencyMs: totalLatency, usage: NO_USAGE };
      }
      const r = await once(input, LADDER[level]!);
      totalLatency += r.latencyMs;
      if (!r.ok && r.kind === "http" && r.status !== undefined && UNSUPPORTED_STATUS.has(r.status) && level < LADDER.length - 1) {
        level += 1;
        learned.set(input.model, level);
        continue;
      }
      return { ...r, latencyMs: totalLatency };
    }
  };
}
