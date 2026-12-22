import { readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { z } from "zod";
import { fold, tokenize } from "../completion/normalize.ts";
import { BankError, ID_PATTERN, SCHEMA_VERSION, checkQuestionConsistency, questionSchema, type Bank, type Question } from "./bank.ts";

/**
 * Banques d'evenements (types d'evenements, idees, modeles de messages). Source : backend/banks/events.json,
 * ideas.json, message-templates.json. Specification : docs/specs/assistant-evenements.md (sections 2 et 3).
 * Aucun texte n'est genere a l'execution : tout ce qui est affiche vient de ces fichiers relus.
 */

export const DOMAINS = ["shopping", "housework", "work", "other"] as const;
export const QUADRANTS = ["now", "plan", "quick", "later"] as const;
export const TONES = ["gentle", "neutral", "motivating"] as const;
export const RELATIONS = ["friend", "parent", "child", "partner", "colleague", "sibling", "grandparent", "host"] as const;
export const AGE_BANDS = ["child", "teen", "young_adult", "adult", "senior"] as const;
export const BUDGETS = ["low", "medium", "high"] as const;
export const IDEA_CATEGORIES = ["gift", "activity", "meal", "outing"] as const;
export const EVENT_KINDS = ["countdown", "follow_up"] as const;
/** Marqueurs remplaces localement par l'app (jamais envoyes au serveur ni a l'IA). */
export const PLACEHOLDERS = ["recipient", "item", "order_ref", "date", "sender"] as const;

export const MIN_MILESTONES = 6;
export const MAX_MILESTONES = 12;
export const MIN_MILESTONE_MINUTES = 1;
export const MAX_MILESTONE_MINUTES = 600;
export const MAX_OFFSET_DAYS = 365;
export const MIN_LABEL = 4;
export const MAX_LABEL = 90;
export const MIN_MESSAGE = 30;
export const MAX_MESSAGE = 320;
export const MAX_TERMS_PER_LANG = 40;
/** Un compte a rebours peut avoir quelques jalons apres la date (recuperation, remerciements, bilan). */
export const MAX_AFTER_EVENT_DAYS = 14;

const id = z.string().regex(ID_PATTERN).max(64);
const shortId = z.string().regex(/^[a-z][a-z0-9_]*$/).max(40);
const label = z.strictObject({ fr: z.string().min(MIN_LABEL).max(MAX_LABEL), en: z.string().min(MIN_LABEL).max(MAX_LABEL) });
const term = z.string().min(2).max(40);
const termList = z.array(term).max(MAX_TERMS_PER_LANG);
const tones = z.strictObject({ gentle: label, neutral: label, motivating: label });

const conditionSchema = z.discriminatedUnion("op", [
  z.strictObject({ op: z.literal("eq"), question_id: id, value: z.union([z.string().max(40), z.number()]) }),
  z.strictObject({ op: z.literal("neq"), question_id: id, value: z.union([z.string().max(40), z.number()]) }),
  z.strictObject({ op: z.literal("includes"), question_id: id, value: z.string().max(40) }),
  z.strictObject({ op: z.literal("gte"), question_id: id, value: z.number() }),
  z.strictObject({ op: z.literal("lte"), question_id: id, value: z.number() }),
]);
export type Condition = z.infer<typeof conditionSchema>;

const linkSchema = z.discriminatedUnion("kind", [
  z.strictObject({ kind: z.literal("plan_proposal"), id }),
  z.strictObject({ kind: z.literal("ideas"), category: z.enum(IDEA_CATEGORIES) }),
  z.strictObject({ kind: z.literal("messages"), usage: shortId }),
]);
export type MilestoneLink = z.infer<typeof linkSchema>;

export const milestoneSchema = z.strictObject({
  id,
  label,
  /** Jours par rapport a la date : negatif ou nul pour un compte a rebours, positif ou nul pour un suivi. */
  offset_days: z.number().int().min(-MAX_OFFSET_DAYS).max(MAX_OFFSET_DAYS),
  minutes: z.number().int().min(MIN_MILESTONE_MINUTES).max(MAX_MILESTONE_MINUTES),
  domain: z.enum(DOMAINS),
  quadrant: z.enum(QUADRANTS),
  /** `business` : jamais un jour ferme (week-end, jours fermes fournis) ; deplace avant (compte a rebours) ou apres (suivi). */
  day_rule: z.enum(["any", "business"]),
  /** Une etape facultative passee est ignoree au lieu d'etre ramenee a aujourd'hui. */
  optional: z.boolean(),
  condition: conditionSchema.optional(),
  link: linkSchema.optional(),
});
export type Milestone = z.infer<typeof milestoneSchema>;

export const eventTypeSchema = z.strictObject({
  id,
  label,
  kind: z.enum(EVENT_KINDS),
  popularity: z.number().int().min(1).max(100),
  keywords: z.strictObject({ fr: termList, en: termList }),
  synonyms: z.strictObject({ fr: termList, en: termList }),
  /** Phrase d'intro de l'assistant (premiere personne), une variante par ton. */
  assistant_line: tones,
  /** Precisions utiles, dans l'ordre ou les poser (ids de questions de cette banque ou de la banque de plans). */
  question_ids: z.array(id).max(8),
  milestones: z.array(milestoneSchema).min(MIN_MILESTONES).max(MAX_MILESTONES),
});
export type EventType = z.infer<typeof eventTypeSchema>;

export const eventsFileSchema = z.strictObject({
  schema_version: z.literal(SCHEMA_VERSION),
  bank_version: z.number().int().min(1),
  questions: z.array(questionSchema).min(1),
  event_types: z.array(eventTypeSchema).min(1).max(100),
});

const ideaText = z.string().min(6).max(90);
export const ideaSchema = z.strictObject({
  id,
  text: z.strictObject({ fr: ideaText, en: ideaText }),
  category: z.enum(IDEA_CATEGORIES),
  relations: z.array(z.enum(RELATIONS)).min(1).max(RELATIONS.length),
  age_bands: z.array(z.enum(AGE_BANDS)).min(1).max(AGE_BANDS.length),
  budgets: z.array(z.enum(BUDGETS)).min(1).max(BUDGETS.length),
  tags: z.array(shortId).max(6),
  /** Evenements ou l'idee est pertinente (vide : tous). */
  event_type_ids: z.array(id).max(8),
  popularity: z.number().int().min(1).max(100),
});
export type Idea = z.infer<typeof ideaSchema>;

export const ideasFileSchema = z.strictObject({
  schema_version: z.literal(SCHEMA_VERSION),
  bank_version: z.number().int().min(1),
  ideas: z.array(ideaSchema).min(1).max(5000),
});

const messageText = z.string().min(MIN_MESSAGE).max(MAX_MESSAGE);
const messageVariant = z.strictObject({ fr: messageText, en: messageText });
export const messageSchema = z.strictObject({
  id,
  usage: shortId,
  event_type_ids: z.array(id).max(8),
  variants: z.strictObject({ gentle: messageVariant, neutral: messageVariant, motivating: messageVariant }),
});
export type MessageTemplate = z.infer<typeof messageSchema>;

export const messagesFileSchema = z.strictObject({
  schema_version: z.literal(SCHEMA_VERSION),
  bank_version: z.number().int().min(1),
  messages: z.array(messageSchema).min(1).max(1000),
});

export interface EventBank {
  version: number;
  /** Questions propres aux evenements (`eq.*`) et questions de la banque de plans referencees par un type. */
  questions: Map<string, Question>;
  types: Map<string, EventType>;
  list: EventType[];
  milestoneIndex: Map<string, { typeId: string; index: number }>;
}
export interface IdeaBank {
  version: number;
  ideas: Idea[];
  byId: Map<string, Idea>;
}
export interface MessageBank {
  version: number;
  messages: MessageTemplate[];
  byId: Map<string, MessageTemplate>;
  usages: Set<string>;
}
export interface EventBanks {
  events: EventBank;
  ideas: IdeaBank;
  messages: MessageBank;
}

/** Contenu a ne jamais publier : chiffres, promesses, vocabulaire medical, prix, conseil de sante. */
const FORBIDDEN =
  /\d|garanti|guarante|medicament|medication|traitement|treatment|diagnosti|prescri|posolog|dosage|regime alimentaire|\bdiet\b|maigrir|lose weight|guerir|\bcure\b|miracle|medecin|doctor|physician|bilan de sante|health check|\beuros?\b|\bdollars?\b|\bprix\b|\bprices?\b|gratuit|\bfree\b|promo|rabais|\bsoldes?\b|\bcoupon\b/;
const FORBIDDEN_RAW = /[€$£%]/;
/** Marques : aucune marque dans le contenu. */
const BRANDS =
  /\b(nike|adidas|amazon|apple|google|ikea|netflix|spotify|lego|playstation|nintendo|decathlon|fnac|colissimo|chronopost|fedex|dhl|airbnb|booking|uber|garmin|fitbit|samsung|sony|disney|starbucks|mcdonald|zara|paypal|visa|mastercard|whatsapp|instagram|facebook|tiktok|youtube|ebay|vinted|leboncoin)\b/;
/** Messages : ni menace, ni conseil juridique, ni pression. */
const FORBIDDEN_MESSAGE =
  /menac|avocat|tribunal|plainte|poursuit|justice|juridi|\bloi\b|\bdroits?\b|legal|lawyer|lawsuit|\bsue\b|\bcourt\b|police|mise en demeure|dommages|penal|sanction|harcel|scandal|reseaux sociaux|social media|mauvais avis|bad review|sous peine|exige|immediatement|obligatoire|obligation|\bdemand(s|ed)? that\b|or else|otherwise i will|sinon je/;

function checkForbidden(text: string, kind: "content" | "message"): string | null {
  const f = fold(text);
  if (FORBIDDEN_RAW.test(text)) return "symbole interdit (prix ou pourcentage)";
  if (FORBIDDEN.test(f)) return "terme interdit (chiffre, promesse, prix ou sujet medical)";
  if (BRANDS.test(f)) return "marque interdite";
  if (kind === "message" && FORBIDDEN_MESSAGE.test(f)) return "terme interdit dans un message (menace, juridique ou pression)";
  return null;
}

/** Marqueurs `{name}` : seuls ceux de la liste fermee sont acceptes. */
export function placeholdersOf(text: string): string[] {
  return [...text.matchAll(/\{([^{}]*)\}/g)].map((m) => m[1]!);
}

/** Valeur par defaut d'une question (undefined pour une date). */
export function defaultAnswer(q: Question): string | number | string[] | { start: string; end: string } | undefined {
  return q.type === "date" ? undefined : q.default;
}

function checkCondition(c: Condition, q: Question | undefined, where: string): void {
  const fail = (m: string): never => {
    throw new BankError(`${where}: condition ${m}`);
  };
  if (!q) return fail(`question inconnue ${c.question_id}`);
  switch (c.op) {
    case "eq":
    case "neq":
      if (q.type === "choice") {
        if (typeof c.value !== "string" || !q.options.some((o) => o.id === c.value)) fail(`option inconnue pour ${q.id}`);
      } else if (q.type === "number") {
        if (typeof c.value !== "number" || c.value < q.min || c.value > q.max) fail(`valeur hors bornes pour ${q.id}`);
      } else fail(`operateur ${c.op} incompatible avec ${q.type}`);
      break;
    case "includes":
      if (q.type !== "multi_choice") fail(`includes demande une question multi_choice (${q.id})`);
      else if (!q.options.some((o) => o.id === c.value)) fail(`option inconnue pour ${q.id}`);
      break;
    case "gte":
    case "lte":
      if (q.type !== "number") fail(`${c.op} demande une question number (${q.id})`);
      else if (c.value < q.min || c.value > q.max) fail(`valeur hors bornes pour ${q.id}`);
      break;
  }
}

/** Construit et valide les trois banques ensemble (references croisees comprises). `plans` : banque de plans. */
export function buildEventBanks(eventsRaw: unknown, ideasRaw: unknown, messagesRaw: unknown, plans: Bank): EventBanks {
  const ef = eventsFileSchema.parse(eventsRaw);
  const inf = ideasFileSchema.parse(ideasRaw);
  const mf = messagesFileSchema.parse(messagesRaw);

  // --- Questions propres aux evenements.
  const questions = new Map<string, Question>();
  const allIds = new Set<string>();
  const claim = (x: string): void => {
    if (allIds.has(x)) throw new BankError(`identifiant duplique: ${x}`);
    allIds.add(x);
  };
  for (const q of ef.questions) {
    if (!q.id.startsWith("eq.")) throw new BankError(`${q.id}: une question d'evenement commence par eq.`);
    if (plans.questions.has(q.id)) throw new BankError(`question dupliquee: ${q.id}`);
    claim(q.id);
    checkQuestionConsistency(q);
    for (const lang of ["fr", "en"] as const) {
      for (const t of [q.label[lang], q.reason[lang]]) {
        const bad = checkForbidden(t, "content");
        if (bad) throw new BankError(`${q.id}: ${bad}`);
      }
    }
    if ("options" in q) {
      for (const o of q.options) {
        for (const lang of ["fr", "en"] as const) {
          const bad = checkForbidden(o.label[lang], "content");
          if (bad) throw new BankError(`${q.id}.${o.id}: ${bad}`);
        }
      }
    }
    // Les dates sont l'affaire de l'app (date de l'evenement) : pas de question de type date ici.
    if (q.type === "date") throw new BankError(`${q.id}: la date de l'evenement n'est pas une question`);
    questions.set(q.id, q);
  }
  const lookup = (qid: string): Question | undefined => questions.get(qid) ?? plans.questions.get(qid);

  // --- Messages (usages connus avant de verifier les liens des jalons).
  const messages = new Map<string, MessageTemplate>();
  const usages = new Set<string>();
  const messageTexts = { fr: new Set<string>(), en: new Set<string>() };
  for (const m of mf.messages) {
    claim(m.id);
    if (messages.has(m.id)) throw new BankError(`message duplique: ${m.id}`);
    usages.add(m.usage);
    for (const tone of TONES) {
      for (const lang of ["fr", "en"] as const) {
        const t = m.variants[tone][lang];
        const where = `${m.id}.${tone}.${lang}`;
        if (t !== t.trim()) throw new BankError(`${where}: espaces en bordure`);
        const bad = checkForbidden(t, "message");
        if (bad) throw new BankError(`${where}: ${bad}`);
        for (const p of placeholdersOf(t)) {
          if (!(PLACEHOLDERS as readonly string[]).includes(p)) throw new BankError(`${where}: marqueur inconnu {${p}}`);
        }
        const stripped = t.replace(/\{[a-z_]+\}/g, "");
        if (/[{}]/.test(stripped)) throw new BankError(`${where}: accolade isolee`);
        const key = fold(t);
        if (messageTexts[lang].has(key)) throw new BankError(`${where}: texte en double`);
        messageTexts[lang].add(key);
      }
    }
    for (const lang of ["fr", "en"] as const) {
      if (new Set(TONES.map((tn) => fold(m.variants[tn][lang]))).size !== TONES.length) throw new BankError(`${m.id}.${lang}: les tons doivent differer`);
    }
    messages.set(m.id, m);
  }

  // --- Types d'evenements.
  const types = new Map<string, EventType>();
  const milestoneIndex = new Map<string, { typeId: string; index: number }>();
  const usedTerms = new Map<string, string>();
  const labels = { fr: new Set<string>(), en: new Set<string>() };
  for (const t of ef.event_types) {
    const fail = (m: string): never => {
      throw new BankError(`${t.id}: ${m}`);
    };
    if (types.has(t.id)) fail("type duplique");
    claim(t.id);
    for (const lang of ["fr", "en"] as const) {
      const key = fold(t.label[lang]);
      if (labels[lang].has(key)) fail(`libelle ${lang} en double`);
      labels[lang].add(key);
      const terms = [...t.keywords[lang], ...t.synonyms[lang]];
      if (t.keywords[lang].length === 0) fail(`aucun mot-cle ${lang}`);
      for (const w of [t.label[lang], ...terms]) {
        const bad = checkForbidden(w, "content");
        if (bad) fail(`${bad}: ${w}`);
      }
      for (const w of terms) {
        if (tokenize(w).length === 0) fail(`terme ${lang} sans mot significatif: ${w}`);
        // Un meme terme (apres pliage) ne peut pas appartenir a deux types : evite une ambiguite par construction.
        const key2 = fold(w);
        const owner = usedTerms.get(key2);
        if (owner !== undefined && owner !== t.id) fail(`terme deja utilise par ${owner}: ${w}`);
        usedTerms.set(key2, t.id);
      }
    }
    for (const tone of TONES) {
      for (const lang of ["fr", "en"] as const) {
        const bad = checkForbidden(t.assistant_line[tone][lang], "content");
        if (bad) fail(`assistant_line ${tone}.${lang}: ${bad}`);
      }
    }
    if (new Set(t.question_ids).size !== t.question_ids.length) fail("questions dupliquees");
    for (const qid of t.question_ids) {
      if (!lookup(qid)) fail(`question inconnue ${qid}`);
      if (lookup(qid)!.type === "date") fail(`question de type date interdite ${qid}`);
    }
    // Jalons : sens, ordre chronologique, references.
    const msIds = new Set<string>();
    const msLabels = { fr: new Set<string>(), en: new Set<string>() };
    let previous = -Infinity;
    t.milestones.forEach((m, index) => {
      const mf2 = (x: string): never => {
        throw new BankError(`${m.id}: ${x}`);
      };
      if (msIds.has(m.id) || milestoneIndex.has(m.id)) mf2("jalon duplique");
      claim(m.id);
      msIds.add(m.id);
      milestoneIndex.set(m.id, { typeId: t.id, index });
      if (t.kind === "countdown" && m.offset_days > MAX_AFTER_EVENT_DAYS) mf2("un compte a rebours depasse la date de plus de MAX_AFTER_EVENT_DAYS jours");
      if (t.kind === "follow_up" && m.offset_days < 0) mf2("un suivi n'a pas de decalage negatif");
      if (m.offset_days < previous) mf2("jalons a ranger par ordre chronologique");
      previous = m.offset_days;
      for (const lang of ["fr", "en"] as const) {
        const bad = checkForbidden(m.label[lang], "content");
        if (bad) mf2(`${bad} (${lang})`);
        if (m.label[lang] !== m.label[lang].trim()) mf2(`libelle ${lang} avec espaces en bordure`);
        if (/[.!?…]$/.test(m.label[lang])) mf2(`libelle ${lang} avec ponctuation finale`);
        const key = fold(m.label[lang]);
        if (msLabels[lang].has(key)) mf2(`libelle ${lang} en double dans le type`);
        msLabels[lang].add(key);
      }
      if (m.condition) {
        if (!t.question_ids.includes(m.condition.question_id)) mf2("la condition porte sur une question non posee par ce type");
        checkCondition(m.condition, lookup(m.condition.question_id), m.id);
      }
      if (m.link) {
        if (m.link.kind === "plan_proposal") {
          const known = [...plans.families.values()].some((f) => f.proposals.has((m.link as { id: string }).id));
          if (!known) mf2(`proposition de plan inconnue ${m.link.id}`);
        } else if (m.link.kind === "messages") {
          if (!usages.has(m.link.usage)) mf2(`usage de message inconnu ${m.link.usage}`);
        }
      }
    });
    if (new Set(t.milestones.map((m) => m.offset_days)).size < 3) fail("au moins trois dates differentes parmi les jalons");
    if (t.kind === "countdown" && !t.milestones.some((m) => m.offset_days === 0)) fail("un compte a rebours a un jalon le jour meme");
    if (t.kind === "follow_up" && t.milestones[0]!.offset_days !== 0) fail("un suivi commence le jour meme (decalage nul)");
    types.set(t.id, t);
  }
  // Les questions de la banque de plans referencees par un type sont copiees : le moteur n'a besoin que de cette banque.
  for (const t of ef.event_types) {
    for (const qid of t.question_ids) if (!questions.has(qid)) questions.set(qid, plans.questions.get(qid)!);
  }
  for (const m of mf.messages) {
    for (const eid of m.event_type_ids) if (!types.has(eid)) throw new BankError(`${m.id}: type d'evenement inconnu ${eid}`);
  }

  // --- Idees.
  const ideas = new Map<string, Idea>();
  const ideaTexts = { fr: new Set<string>(), en: new Set<string>() };
  for (const i of inf.ideas) {
    claim(i.id);
    if (ideas.has(i.id)) throw new BankError(`idee dupliquee: ${i.id}`);
    for (const lang of ["fr", "en"] as const) {
      const t = i.text[lang];
      if (t !== t.trim()) throw new BankError(`${i.id}: texte ${lang} avec espaces en bordure`);
      if (/[.!?…]$/.test(t)) throw new BankError(`${i.id}: texte ${lang} avec ponctuation finale`);
      const bad = checkForbidden(t, "content");
      if (bad) throw new BankError(`${i.id}: ${bad} (${lang})`);
      const key = fold(t);
      if (ideaTexts[lang].has(key)) throw new BankError(`${i.id}: texte ${lang} en double`);
      ideaTexts[lang].add(key);
    }
    for (const arr of [i.relations, i.age_bands, i.budgets, i.tags, i.event_type_ids]) {
      if (new Set(arr).size !== arr.length) throw new BankError(`${i.id}: valeurs dupliquees`);
    }
    for (const eid of i.event_type_ids) if (!types.has(eid)) throw new BankError(`${i.id}: type d'evenement inconnu ${eid}`);
    ideas.set(i.id, i);
  }

  return {
    events: { version: ef.bank_version, questions, types, list: ef.event_types, milestoneIndex },
    ideas: { version: inf.bank_version, ideas: inf.ideas, byId: ideas },
    messages: { version: mf.bank_version, messages: mf.messages, byId: messages, usages },
  };
}

const DEFAULT_DIR = fileURLToPath(new URL("../../banks/", import.meta.url));

export function loadEventBanks(plans: Bank, dir: string = DEFAULT_DIR): EventBanks {
  const read = (f: string) => JSON.parse(readFileSync(join(dir, f), "utf8")) as unknown;
  return buildEventBanks(read("events.json"), read("ideas.json"), read("message-templates.json"), plans);
}
