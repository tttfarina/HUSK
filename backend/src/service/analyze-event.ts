import type { EventBank, Idea } from "../contract/events.ts";
import { validateEventResponse, type EventModelResponse } from "../contract/event-response.ts";
import type { CallResult, ModelCaller, Usage } from "../openrouter/client.ts";
import { buildEventMessages, eventResponseJsonSchema, MAX_CANDIDATE_IDEAS, type EventContext } from "../openrouter/event-prompt.ts";
import { parseModelContent } from "./analyze.ts";

export type AnalyzeEventOutcome =
  | { status: "accepted"; value: EventModelResponse }
  | { status: "rejected"; stage: "not_json" | "schema" | "bank"; reasons: string[] }
  | { status: "error"; kind: "timeout" | "network" | "http" | "empty" | "bad_envelope"; httpStatus?: number };

export interface AnalyzeEventReport {
  outcome: AnalyzeEventOutcome;
  attempts: number;
  usage: Usage;
  latencyMs: number;
}

/**
 * Demande au modele de choisir un type d'evenement (et des idees) a partir de mots deja filtres par le
 * vocabulaire des banques. Aucun texte de l'IA n'est renvoye : seul un objet valide ou un code de rejet sort d'ici.
 */
export async function analyzeEvent(
  sanitizedText: string,
  context: EventContext,
  events: EventBank,
  candidates: Idea[],
  call: ModelCaller,
  model: string,
  opts: { maxAttempts?: number } = {},
): Promise<AnalyzeEventReport> {
  const shown = candidates.slice(0, MAX_CANDIDATE_IDEAS);
  const messages = buildEventMessages(sanitizedText, context, events, shown);
  const jsonSchema = eventResponseJsonSchema(events, shown);
  const allowed = new Set(shown.map((i) => i.id));
  const maxAttempts = Math.max(1, opts.maxAttempts ?? 2);
  const usage: Usage = { inputTokens: 0, outputTokens: 0, costUsd: null };
  let latencyMs = 0;
  let outcome: AnalyzeEventOutcome = { status: "error", kind: "network" };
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
    const json = parseModelContent(r.content);
    if (!json.ok) {
      outcome = { status: "rejected", stage: "not_json", reasons: ["not_json"] };
      continue;
    }
    const v = validateEventResponse(json.value, events, allowed);
    if (v.ok) {
      outcome = { status: "accepted", value: v.value };
      break;
    }
    outcome = { status: "rejected", stage: v.stage, reasons: v.reasons };
  }
  return { outcome, attempts, usage, latencyMs };
}
