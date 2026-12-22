import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { z } from "zod";

/** Version du contrat IA et des banques (unique, comme dans docs/api/README.md). */
export const SCHEMA_VERSION = 1;

export const ID_PATTERN = /^[a-z][a-z0-9_]*(\.[a-z0-9_]+)+$/;
const id = z.string().regex(ID_PATTERN).max(64);
const shortId = z.string().regex(/^[a-z][a-z0-9_]*$/).max(40);
const text = z.string().min(1).max(200);
const label = z.strictObject({ fr: text, en: text });
const hhmm = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/);

const option = z.strictObject({ id: shortId, label });
const common = {
  id,
  label,
  reason: label,
  /** Si false, l'IA ne peut jamais proposer de valeur par defaut (donnee sensible ou calculee par l'app). */
  ai_default_allowed: z.boolean(),
};

export const questionSchema = z.discriminatedUnion("type", [
  z.strictObject({
    ...common,
    type: z.literal("date"),
    default_rule: z.enum(["next_monday", "today", "none"]),
  }),
  z.strictObject({
    ...common,
    type: z.literal("number"),
    min: z.number(),
    max: z.number(),
    step: z.number().positive(),
    unit: z.enum(["none", "minutes", "hours", "count", "scale"]),
    default: z.number(),
    scale_labels: z.array(label).optional(),
  }),
  z.strictObject({
    ...common,
    type: z.literal("choice"),
    options: z.array(option).min(2).max(12),
    default: shortId,
  }),
  z.strictObject({
    ...common,
    type: z.literal("multi_choice"),
    options: z.array(option).min(2).max(12),
    default: z.array(shortId),
  }),
  z.strictObject({
    ...common,
    type: z.literal("time"),
    min: hhmm,
    max: hhmm,
    step_minutes: z.number().int().min(5).max(60),
    default: hhmm,
  }),
  z.strictObject({
    ...common,
    type: z.literal("time_range"),
    min: hhmm,
    max: hhmm,
    default: z.strictObject({ start: hhmm, end: hhmm }),
  }),
]);
export type Question = z.infer<typeof questionSchema>;

export const questionsFileSchema = z.strictObject({
  schema_version: z.literal(SCHEMA_VERSION),
  bank_version: z.number().int().min(1),
  questions: z.array(questionSchema).min(1),
});

export const familyFileSchema = z.strictObject({
  schema_version: z.literal(SCHEMA_VERSION),
  bank_version: z.number().int().min(1),
  family: z.strictObject({ id: shortId, label }),
  /** Affiche la mention « aide a l'organisation, pas un avis medical » pour cette famille. */
  health_notice: z.boolean(),
  proposals: z
    .array(
      z.strictObject({
        id,
        label,
        /** Questions que cette proposition peut poser, par ordre de priorite par defaut. */
        question_ids: z.array(id).min(1).max(12),
      }),
    )
    .min(6),
  program_templates: z.array(z.strictObject({ id, label })).min(1),
});

export interface Bank {
  version: number;
  questions: Map<string, Question>;
  families: Map<string, Family>;
}
export interface Family {
  id: string;
  label: { fr: string; en: string };
  healthNotice: boolean;
  proposals: Map<string, { id: string; label: { fr: string; en: string }; questionIds: string[] }>;
  templates: Map<string, { id: string; label: { fr: string; en: string } }>;
}

export class BankError extends Error {}

const TIME_TO_MIN = (t: string) => Number(t.slice(0, 2)) * 60 + Number(t.slice(3));

/** Verifie que les valeurs par defaut d'une question respectent ses propres bornes. */
export function checkQuestionConsistency(q: Question): void {
  const fail = (m: string) => {
    throw new BankError(`${q.id}: ${m}`);
  };
  switch (q.type) {
    case "number":
      if (q.min > q.max) fail("min > max");
      if (q.default < q.min || q.default > q.max) fail("default hors bornes");
      if (q.scale_labels && q.scale_labels.length !== Math.floor((q.max - q.min) / q.step) + 1) {
        fail("scale_labels incoherent");
      }
      break;
    case "choice": {
      const ids = new Set(q.options.map((o) => o.id));
      if (ids.size !== q.options.length) fail("options dupliquees");
      if (!ids.has(q.default)) fail("default inconnu");
      break;
    }
    case "multi_choice": {
      const ids = new Set(q.options.map((o) => o.id));
      if (ids.size !== q.options.length) fail("options dupliquees");
      if (q.default.some((d) => !ids.has(d))) fail("default inconnu");
      break;
    }
    case "time":
      if (TIME_TO_MIN(q.min) > TIME_TO_MIN(q.max)) fail("min > max");
      if (TIME_TO_MIN(q.default) < TIME_TO_MIN(q.min) || TIME_TO_MIN(q.default) > TIME_TO_MIN(q.max)) {
        fail("default hors bornes");
      }
      break;
    case "time_range": {
      const [mn, mx] = [TIME_TO_MIN(q.min), TIME_TO_MIN(q.max)];
      const [s, e] = [TIME_TO_MIN(q.default.start), TIME_TO_MIN(q.default.end)];
      if (mn > mx || s >= e || s < mn || e > mx) fail("default hors bornes");
      break;
    }
    case "date":
      break;
  }
}

/** Construit une banque a partir de donnees deja lues (utilise aussi par les tests). */
export function buildBank(questionsRaw: unknown, familiesRaw: unknown[]): Bank {
  const qf = questionsFileSchema.parse(questionsRaw);
  const questions = new Map<string, Question>();
  for (const q of qf.questions) {
    if (questions.has(q.id)) throw new BankError(`question dupliquee: ${q.id}`);
    checkQuestionConsistency(q);
    questions.set(q.id, q);
  }
  const families = new Map<string, Family>();
  const allIds = new Set<string>(questions.keys());
  for (const raw of familiesRaw) {
    const f = familyFileSchema.parse(raw);
    if (f.family.id === "unknown") throw new BankError("identifiant de famille reserve: unknown");
    if (families.has(f.family.id)) throw new BankError(`famille dupliquee: ${f.family.id}`);
    const proposals: Family["proposals"] = new Map();
    for (const p of f.proposals) {
      if (allIds.has(p.id)) throw new BankError(`identifiant duplique: ${p.id}`);
      allIds.add(p.id);
      if (new Set(p.question_ids).size !== p.question_ids.length) throw new BankError(`${p.id}: questions dupliquees`);
      for (const qid of p.question_ids) {
        if (!questions.has(qid)) throw new BankError(`${p.id}: question inconnue ${qid}`);
      }
      proposals.set(p.id, { id: p.id, label: p.label, questionIds: p.question_ids });
    }
    const templates: Family["templates"] = new Map();
    for (const t of f.program_templates) {
      if (allIds.has(t.id)) throw new BankError(`identifiant duplique: ${t.id}`);
      allIds.add(t.id);
      templates.set(t.id, t);
    }
    families.set(f.family.id, {
      id: f.family.id,
      label: f.family.label,
      healthNotice: f.health_notice,
      proposals,
      templates,
    });
  }
  if (families.size === 0) throw new BankError("aucune famille");
  return { version: qf.bank_version, questions, families };
}

/** Charge banks/questions.json et banks/family.*.json. */
export function loadBank(dir: string = fileURLToPath(new URL("../../banks/", import.meta.url))): Bank {
  const read = (f: string) => JSON.parse(readFileSync(join(dir, f), "utf8")) as unknown;
  const files = readdirSync(dir).filter((f) => /^family\..+\.json$/.test(f)).sort();
  return buildBank(read("questions.json"), files.map(read));
}
