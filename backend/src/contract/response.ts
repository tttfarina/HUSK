import { z } from "zod";
import { SCHEMA_VERSION, type Bank, type Question } from "./bank.ts";

export const MAX_PROPOSALS = 6;
export const MIN_PROPOSALS = 3;
export const MAX_QUESTIONS_PER_PROPOSAL = 6;
export const MAX_DEFAULTS = 10;

const id = z.string().max(64);

/** Valeur par defaut proposee : nombre, identifiant d'option, liste d'options ou plage horaire. Aucun texte libre. */
const valueSchema = z.union([
  z.number(),
  z.string().max(40),
  z.array(z.string().max(40)).max(12),
  z.strictObject({ start: z.string().max(5), end: z.string().max(5) }),
]);

/** Forme de la reponse du modele : stricte, sans champ inconnu, sans texte libre. */
export const responseSchema = z.strictObject({
  schema_version: z.literal(SCHEMA_VERSION),
  goal_family: z.string().max(40),
  proposal_ids: z.array(id).max(MAX_PROPOSALS),
  questions_by_proposal: z
    .array(
      z.strictObject({
        proposal_id: id,
        question_ids: z.array(id).max(MAX_QUESTIONS_PER_PROPOSAL),
      }),
    )
    .max(MAX_PROPOSALS),
  defaults: z.array(z.strictObject({ question_id: id, value: valueSchema })).max(MAX_DEFAULTS),
  program_template_id: id.nullable(),
});
export type ModelResponse = z.infer<typeof responseSchema>;

export type Rejection = { stage: "schema" | "bank"; reasons: string[] };
export type Validation = { ok: true; value: ModelResponse } | ({ ok: false } & Rejection);

const toMin = (t: string) => Number(t.slice(0, 2)) * 60 + Number(t.slice(3));
const HHMM = /^([01]\d|2[0-3]):[0-5]\d$/;

/** Retourne un code de rejet si la valeur ne respecte pas le type et les bornes de la question, sinon null. */
export function checkValue(q: Question, value: unknown): string | null {
  switch (q.type) {
    case "date":
      return "date_not_allowed";
    case "number": {
      if (typeof value !== "number" || !Number.isFinite(value)) return "not_a_number";
      if (value < q.min || value > q.max) return "out_of_bounds";
      const steps = (value - q.min) / q.step;
      if (Math.abs(steps - Math.round(steps)) > 1e-9) return "off_step";
      return null;
    }
    case "choice":
      return typeof value === "string" && q.options.some((o) => o.id === value) ? null : "unknown_option";
    case "multi_choice": {
      if (!Array.isArray(value)) return "not_a_list";
      if (new Set(value).size !== value.length) return "duplicate_option";
      return value.every((v) => typeof v === "string" && q.options.some((o) => o.id === v)) ? null : "unknown_option";
    }
    case "time": {
      if (typeof value !== "string" || !HHMM.test(value)) return "bad_time";
      const m = toMin(value);
      return m < toMin(q.min) || m > toMin(q.max) ? "out_of_bounds" : null;
    }
    case "time_range": {
      if (typeof value !== "object" || value === null || Array.isArray(value)) return "bad_range";
      const { start, end } = value as { start?: unknown; end?: unknown };
      if (typeof start !== "string" || typeof end !== "string" || !HHMM.test(start) || !HHMM.test(end)) return "bad_time";
      if (toMin(start) >= toMin(end)) return "bad_range";
      return toMin(start) < toMin(q.min) || toMin(end) > toMin(q.max) ? "out_of_bounds" : null;
    }
  }
}

/**
 * Valide la reponse du modele contre le schema puis contre la banque. Toute anomalie rejette la reponse
 * entiere. Les codes de rejet ne contiennent jamais de valeur issue du modele ni du texte utilisateur.
 */
export function validateResponse(
  raw: unknown,
  bank: Bank,
  opts: { allowedFamilyIds?: readonly string[] } = {},
): Validation {
  const parsed = responseSchema.safeParse(raw);
  if (!parsed.success) {
    const reasons = [...new Set(parsed.error.issues.map((i) => `${i.path.filter((p) => typeof p === "string").join(".") || "root"}:${i.code}`))];
    return { ok: false, stage: "schema", reasons: reasons.slice(0, 10) };
  }
  const r = parsed.data;
  const reasons: string[] = [];
  const bad = (code: string) => reasons.push(code);

  if (r.goal_family === "unknown") {
    if (r.proposal_ids.length || r.questions_by_proposal.length || r.defaults.length || r.program_template_id !== null) {
      bad("unknown_family_must_be_empty");
    }
    return reasons.length ? { ok: false, stage: "bank", reasons } : { ok: true, value: r };
  }

  const family = bank.families.get(r.goal_family);
  if (!family || (opts.allowedFamilyIds && !opts.allowedFamilyIds.includes(r.goal_family))) {
    return { ok: false, stage: "bank", reasons: ["unknown_family"] };
  }

  if (r.proposal_ids.length < MIN_PROPOSALS) bad("too_few_proposals");
  if (new Set(r.proposal_ids).size !== r.proposal_ids.length) bad("duplicate_proposal");
  for (const pid of r.proposal_ids) if (!family.proposals.has(pid)) bad("unknown_proposal");

  const asked = new Set<string>();
  const seenProposals = new Set<string>();
  for (const entry of r.questions_by_proposal) {
    if (!r.proposal_ids.includes(entry.proposal_id)) {
      bad("questions_for_unselected_proposal");
      continue;
    }
    if (seenProposals.has(entry.proposal_id)) bad("duplicate_proposal_entry");
    seenProposals.add(entry.proposal_id);
    const allowed = family.proposals.get(entry.proposal_id)?.questionIds ?? [];
    if (new Set(entry.question_ids).size !== entry.question_ids.length) bad("duplicate_question");
    for (const qid of entry.question_ids) {
      if (!bank.questions.has(qid)) bad("unknown_question");
      else if (!allowed.includes(qid)) bad("question_not_allowed_for_proposal");
      asked.add(qid);
    }
  }

  const seenDefaults = new Set<string>();
  for (const d of r.defaults) {
    const q = bank.questions.get(d.question_id);
    if (!q) {
      bad("unknown_default_question");
      continue;
    }
    if (seenDefaults.has(d.question_id)) bad("duplicate_default");
    seenDefaults.add(d.question_id);
    if (!asked.has(d.question_id)) bad("default_for_unasked_question");
    if (!q.ai_default_allowed) bad("default_not_allowed_for_question");
    else {
      const err = checkValue(q, d.value);
      if (err) bad(`default_${err}`);
    }
  }

  if (r.program_template_id !== null && !family.templates.has(r.program_template_id)) bad("unknown_template");

  return reasons.length
    ? { ok: false, stage: "bank", reasons: [...new Set(reasons)].slice(0, 10) }
    : { ok: true, value: r };
}
