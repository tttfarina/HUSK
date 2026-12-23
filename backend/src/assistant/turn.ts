import { modelOutputJsonSchema, type OutOfScopeKind, type Scope, type TurnContent, type TurnInput } from "../contract/assistant.ts";
import type { CallResult, ModelCaller, Usage } from "../openrouter/client.ts";
import { parseModelContent } from "../service/analyze.ts";
import { conversationIssues } from "./conversation.ts";
import { buildAssistantMessages } from "./prompt.ts";
import type { GuardReason } from "./reply-guard.ts";
import { validateTurnOutput } from "./validate.ts";

/** Resultat renvoye par un appel garde (quota, concurrence, disjoncteur) quand il est interdit. */
export const REFUSED_CALL: CallResult = { ok: false, kind: "network", latencyMs: 0, usage: { inputTokens: 0, outputTokens: 0, costUsd: null } };

export type TurnOutcome =
  | {
      status: "accepted";
      value: TurnContent;
      /** Portee decidee par le serveur a partir de la classification du modele. */
      scope: Scope;
      outOfScopeKind: OutOfScopeKind | null;
      /** `fixed_refusal` : `value` est une phrase fixe (texte et actions du modele ignores) ; `fixed_guard` : reponse neutre fixe. */
      source: "model" | "fixed_refusal" | "fixed_guard";
      guard?: GuardReason;
    }
  | { status: "rejected"; stage: "not_json" | "schema" | "semantic"; codes: string[] }
  | { status: "error"; kind: "timeout" | "network" | "http" | "empty" | "bad_envelope"; httpStatus?: number }
  /** L'appelant a interdit l'appel (quota, concurrence, disjoncteur) : voir `shouldStop`. */
  | { status: "stopped" };

export interface TurnReport {
  outcome: TurnOutcome;
  attempts: number;
  /** Tentative qui a abouti (1 = valide du premier coup), 0 si aucune. */
  acceptedAttempt: number;
  usage: Usage;
  latencyMs: number;
  /** Codes de rejet de chaque tentative echouee (jamais de contenu). */
  attemptCodes: string[][];
  model: string;
  /** Nombre de references reparees de facon deterministe dans la reponse acceptee (voir repair.ts). */
  repairs: number;
  /** Derniere sortie brute du modele : seulement si `keepRaw` (debogage local du banc d'essai). */
  raw?: string;
}

export interface TurnOptions {
  models: { primary: string; fallback?: string | undefined };
  /** 2 en service (une seule nouvelle tentative) ; 1 pour mesurer la fiabilite brute (banc d'essai). */
  maxAttempts?: number;
  maxTokens?: number;
  /** Consulte avant chaque nouvelle tentative : `true` = ne pas reessayer (quota, concurrence, disjoncteur). */
  shouldStop?: () => boolean;
  /** Budget total en ms : pas de nouvelle tentative si la moitie est deja consommee. */
  deadlineMs?: number;
  /** Conserve la derniere sortie brute dans le rapport (banc d'essai local uniquement ; jamais en service). */
  keepRaw?: boolean;
}

/** Jetons de sortie maximum d'un tour (borne le cout ; un plan d'evenement complet tient largement dedans). */
export const DEFAULT_MAX_OUTPUT_TOKENS = 1600;

/**
 * Un tour d'assistant : prompt, appel du modele, validation stricte, une seule nouvelle tentative (avec les codes
 * de rejet comme indication). Aucun texte du modele n'est conserve hors de la valeur validee.
 */
export async function runAssistantTurn(input: TurnInput, call: ModelCaller, o: TurnOptions): Promise<TurnReport> {
  const maxAttempts = Math.max(1, Math.min(2, o.maxAttempts ?? 2));
  const jsonSchema = modelOutputJsonSchema();
  const usage: Usage = { inputTokens: 0, outputTokens: 0, costUsd: null };
  const attemptCodes: string[][] = [];
  let latencyMs = 0;
  let attempts = 0;
  let outcome: TurnOutcome = { status: "error", kind: "network" };
  let acceptedAttempt = 0;
  let repairs = 0;
  let model = o.models.primary;
  let hint: string[] = [];
  let raw: string | undefined;

  /** Reponse valide mais maladroite (question repetee ou de trop) : rendue si la nouvelle tentative n'aboutit pas. */
  let spare: { outcome: TurnOutcome; attempt: number; repairs: number; model: string } | undefined;

  while (attempts < maxAttempts) {
    if (attempts > 0) {
      if (o.shouldStop?.()) break;
      if (o.deadlineMs !== undefined && latencyMs >= o.deadlineMs / 2) break;
    }
    attempts += 1;
    // Une reponse seulement maladroite est redemandee au meme modele ; le repli sert aux echecs.
    model = attempts === 1 || spare ? o.models.primary : (o.models.fallback ?? o.models.primary);
    const messages = buildAssistantMessages(input, hint);
    const r: CallResult = await call({
      model,
      messages,
      jsonSchema,
      schemaName: "assistant_turn",
      maxTokens: o.maxTokens ?? DEFAULT_MAX_OUTPUT_TOKENS,
    });
    latencyMs += r.latencyMs;
    usage.inputTokens += r.usage.inputTokens;
    usage.outputTokens += r.usage.outputTokens;
    if (r.usage.costUsd !== null) usage.costUsd = (usage.costUsd ?? 0) + r.usage.costUsd;

    if (!r.ok) {
      if (r === REFUSED_CALL) {
        outcome = { status: "stopped" };
        break;
      }
      outcome = { status: "error", kind: r.kind, ...(r.status !== undefined ? { httpStatus: r.status } : {}) };
      attemptCodes.push([`call:${r.kind}`]);
      hint = [];
      continue;
    }
    if (o.keepRaw) raw = r.content;
    const json = parseModelContent(r.content);
    if (!json.ok) {
      outcome = { status: "rejected", stage: "not_json", codes: ["not_json"] };
      attemptCodes.push(["not_json"]);
    hint = ["not_json"];
      continue;
    }
    const v = validateTurnOutput(json.value, input);
    if (v.ok) {
      outcome = { status: "accepted", value: v.value, scope: v.scope, outOfScopeKind: v.outOfScopeKind, source: v.source, ...(v.guard ? { guard: v.guard } : {}) };
      acceptedAttempt = attempts;
      repairs = v.repairs;
      const issues = attempts < maxAttempts ? conversationIssues(v.value, input) : [];
      if (issues.length === 0) {
        spare = undefined;
        break;
      }
      spare = { outcome, attempt: attempts, repairs, model };
      attemptCodes.push(issues);
      hint = issues;
      continue;
    }
    outcome = { status: "rejected", stage: v.stage, codes: v.codes };
    attemptCodes.push(v.codes);
    hint = v.codes;
  }
  if (spare) ({ outcome, attempt: acceptedAttempt, repairs, model } = spare);
  return { outcome, attempts, acceptedAttempt, usage, latencyMs, attemptCodes, model, repairs, ...(raw !== undefined ? { raw } : {}) };
}
