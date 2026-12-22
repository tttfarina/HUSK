import type { Bank } from "../contract/bank.ts";
import { requestSchema, type GoalRequest } from "../contract/request.ts";
import { validateResponse, type ModelResponse } from "../contract/response.ts";
import type { CallResult, ModelCaller, Usage } from "../openrouter/client.ts";
import { buildMessages, responseJsonSchema } from "../openrouter/prompt.ts";

export type AnalyzeOutcome =
  | { status: "accepted"; value: ModelResponse }
  | { status: "rejected"; stage: "not_json" | "schema" | "bank"; reasons: string[] }
  | { status: "error"; kind: "timeout" | "network" | "http" | "empty" | "bad_envelope"; httpStatus?: number }
  | { status: "invalid_request"; reasons: string[] };

export interface AnalyzeReport {
  outcome: AnalyzeOutcome;
  attempts: number;
  usage: Usage;
  latencyMs: number;
  /** Sortie brute du modele : a ne conserver que si l'appelant le demande explicitement (debogage local). */
  raw?: string;
}

/** Retire un unique cadre markdown ```json ... ``` ; tout autre texte autour fait echouer l'analyse JSON. */
function stripFence(s: string): string {
  if (s.length > MAX_MODEL_CONTENT_CHARS) return s;
  const m = /^\s*```(?:json)?\s*\n([\s\S]*?)\n```\s*$/.exec(s);
  return m ? m[1]! : s;
}

/** Sortie du modele : au-dela, aucune analyse (la reponse HTTP est deja bornee a 64 Ko). */
export const MAX_MODEL_CONTENT_CHARS = 64 * 1024;

export function parseModelContent(content: string): { ok: true; value: unknown } | { ok: false } {
  if (content.length > MAX_MODEL_CONTENT_CHARS) return { ok: false };
  try {
    return { ok: true, value: JSON.parse(stripFence(content)) };
  } catch {
    return { ok: false };
  }
}

/**
 * Analyse un but : valide la requete, appelle le modele, valide la sortie contre la banque.
 * `maxAttempts` : 1 pour mesurer la fiabilite brute (evaluation), 2 en service (une seule nouvelle tentative).
 * Aucun texte de l'IA n'est renvoye : seul un objet valide ou un code de rejet sort d'ici.
 */
export async function analyzeGoal(
  input: unknown,
  bank: Bank,
  call: ModelCaller,
  model: string,
  opts: { maxAttempts?: number; keepRaw?: boolean } = {},
): Promise<AnalyzeReport> {
  const empty: Usage = { inputTokens: 0, outputTokens: 0, costUsd: null };
  const parsed = requestSchema.safeParse(input);
  if (!parsed.success) {
    const reasons = [...new Set(parsed.error.issues.map((i) => `${i.path.join(".") || "root"}:${i.code}`))].slice(0, 10);
    return { outcome: { status: "invalid_request", reasons }, attempts: 0, usage: empty, latencyMs: 0 };
  }
  const req: GoalRequest = parsed.data;
  for (const id of req.allowed_family_ids ?? []) {
    if (!bank.families.has(id)) {
      return { outcome: { status: "invalid_request", reasons: ["allowed_family_ids:unknown_family"] }, attempts: 0, usage: empty, latencyMs: 0 };
    }
  }

  const messages = buildMessages(req, bank);
  const jsonSchema = responseJsonSchema(bank, req);
  const maxAttempts = Math.max(1, opts.maxAttempts ?? 2);
  const usage: Usage = { ...empty };
  let latencyMs = 0;
  let outcome: AnalyzeOutcome = { status: "error", kind: "network" };
  let raw: string | undefined;
  let attempts = 0;

  while (attempts < maxAttempts) {
    attempts += 1;
    const r: CallResult = await call({ model, messages, jsonSchema });
    latencyMs += r.latencyMs;
    usage.inputTokens += r.usage.inputTokens;
    usage.outputTokens += r.usage.outputTokens;
    if (r.usage.costUsd !== null) usage.costUsd = (usage.costUsd ?? 0) + r.usage.costUsd;

    if (!r.ok) {
      outcome = { status: "error", kind: r.kind, ...(r.status !== undefined ? { httpStatus: r.status } : {}) };
      continue;
    }
    if (opts.keepRaw) raw = r.content;
    const json = parseModelContent(r.content);
    if (!json.ok) {
      outcome = { status: "rejected", stage: "not_json", reasons: ["not_json"] };
      continue;
    }
    const v = validateResponse(json.value, bank, req.allowed_family_ids ? { allowedFamilyIds: req.allowed_family_ids } : {});
    if (v.ok) {
      outcome = { status: "accepted", value: v.value };
      break;
    }
    outcome = { status: "rejected", stage: v.stage, reasons: v.reasons };
  }
  return { outcome, attempts, usage, latencyMs, ...(raw !== undefined ? { raw } : {}) };
}
