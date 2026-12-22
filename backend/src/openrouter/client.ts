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
}
export type ModelCaller = (input: CallInput) => Promise<CallResult>;

export interface ClientOptions {
  apiKey: string;
  baseUrl?: string;
  timeoutMs?: number;
  maxTokens?: number;
  fetchImpl?: typeof fetch;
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
  const baseUrl = (opts.baseUrl ?? DEFAULT_BASE_URL).replace(/\/+$/, "");
  const timeoutMs = opts.timeoutMs ?? 20_000;
  const maxTokens = opts.maxTokens ?? 700;
  const doFetch = opts.fetchImpl ?? fetch;
  // Mode retenu par modele apres un premier repli (evite de refaire l'echec a chaque appel).
  const learned = new Map<string, number>();

  async function once(input: CallInput, mode: ResponseMode): Promise<CallResult> {
    const started = performance.now();
    const elapsed = () => Math.round(performance.now() - started);
    const body: Record<string, unknown> = {
      model: input.model,
      messages: input.messages,
      temperature: 0,
      max_tokens: maxTokens,
      usage: { include: true },
    };
    if (mode === "json_schema") {
      body.response_format = {
        type: "json_schema",
        json_schema: { name: "goal_selection", strict: false, schema: input.jsonSchema },
      };
      body.provider = { require_parameters: true };
    } else if (mode === "json_object") {
      body.response_format = { type: "json_object" };
    }

    let res: Response;
    let text: string;
    try {
      res = await doFetch(`${baseUrl}/chat/completions`, {
        method: "POST",
        headers: { "content-type": "application/json", authorization: `Bearer ${opts.apiKey}` },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(timeoutMs),
      });
      if (!res.ok) return { ok: false, kind: "http", status: res.status, latencyMs: elapsed(), usage: NO_USAGE };
      text = await res.text();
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
    for (;;) {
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
