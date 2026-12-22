import { z } from "zod";
import { SCHEMA_VERSION } from "./bank.ts";
import type { EventBank } from "./events.ts";

export const MAX_EVENT_IDEAS = 6;
export const UNKNOWN_EVENT = "unknown";

/** Reponse attendue du modele : un type d'evenement et des idees, par identifiants seulement. Aucun texte libre. */
export const eventResponseSchema = z.strictObject({
  schema_version: z.literal(SCHEMA_VERSION),
  event_type_id: z.string().max(64),
  idea_ids: z.array(z.string().max(64)).max(MAX_EVENT_IDEAS),
});
export type EventModelResponse = z.infer<typeof eventResponseSchema>;

export type EventValidation =
  | { ok: true; value: EventModelResponse }
  | { ok: false; stage: "schema" | "bank"; reasons: string[] };

/**
 * Valide la reponse : schema strict, type d'evenement de la banque (ou `unknown`), idees choisies parmi les
 * candidats fournis au modele. Toute anomalie rejette la reponse entiere ; les codes ne contiennent jamais
 * de valeur issue du modele.
 */
export function validateEventResponse(raw: unknown, events: EventBank, candidateIdeaIds: ReadonlySet<string>): EventValidation {
  const parsed = eventResponseSchema.safeParse(raw);
  if (!parsed.success) {
    const reasons = [...new Set(parsed.error.issues.map((i) => `${i.path.filter((p) => typeof p === "string").join(".") || "root"}:${i.code}`))];
    return { ok: false, stage: "schema", reasons: reasons.slice(0, 10) };
  }
  const r = parsed.data;
  const reasons: string[] = [];
  if (r.event_type_id === UNKNOWN_EVENT) {
    if (r.idea_ids.length > 0) reasons.push("unknown_event_must_have_no_ideas");
  } else if (!events.types.has(r.event_type_id)) {
    reasons.push("unknown_event_type");
  }
  if (new Set(r.idea_ids).size !== r.idea_ids.length) reasons.push("duplicate_idea");
  if (r.idea_ids.some((i) => !candidateIdeaIds.has(i))) reasons.push("idea_not_a_candidate");
  return reasons.length > 0 ? { ok: false, stage: "bank", reasons } : { ok: true, value: r };
}
