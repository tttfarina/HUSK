import { z } from "zod";
import { parseCivil } from "../events/dates.ts";
import { containsEmail } from "./request.ts";
import { containsPhoneNumber, forbiddenContent, hasUnsafeChars, singleLine, tidyText } from "./content-filter.ts";

/** Version du contrat de l'assistant (requete et reponse). Incrementee a chaque changement incompatible. */
export const ASSISTANT_SCHEMA_VERSION = 1;
export const SUPPORTED_ASSISTANT_SCHEMA_VERSIONS = [1] as const;

// ---------- Bornes ----------
export const MAX_MESSAGE_CHARS = 1000;
/** Elements de contexte acceptes en entree / reellement transmis au modele (minimisation et cout). */
export const MAX_ITEMS_ACCEPTED = 10;
export const MAX_ITEMS_SENT = 5;
export const MAX_ITEM_TITLE_ACCEPTED = 200;
export const MAX_ITEM_TITLE_SENT = 60;
export const MAX_HISTORY_ACCEPTED = 16;
export const MAX_HISTORY_SENT = 12;
export const MAX_HISTORY_TEXT_ACCEPTED = 600;
export const MAX_HISTORY_TEXT_SENT = 300;

export const MAX_TITLE = 80;
export const MAX_REPLY = 600;
export const MAX_ACTIONS = 8;
export const MAX_SUBTASKS = 12;
export const MAX_MILESTONES = 12;
export const MAX_SHOPPING_ITEMS = 20;
export const MAX_SHOPPING_NAME = 60;
export const MAX_NOTE = 300;
export const MAX_REASON = 120;
export const MAX_CHOICES = 4;
export const MIN_CHOICES = 2;
export const MAX_QUESTION = 200;
export const MAX_CHOICE_LABEL = 40;
export const MIN_MINUTES = 5;
export const MAX_MINUTES = 480;
/** Fenetre de dates : d'aujourd'hui a deux ans. */
export const WINDOW_DAYS = 730;
/** Un jalon peut tomber au plus ce nombre de jours apres la date de l'evenement (remerciements, bilan). */
export const MAX_AFTER_EVENT_DAYS = 14;
export const MAX_NEW_TASKS_TOTAL = 40;
/** Charge maximale par jour (minutes), taches existantes comprises. */
export const MAX_MINUTES_PER_DAY = 600;
/** Ecart maximal (jours) entre `today` du client et la date du serveur (UTC). */
export const MAX_CLOCK_SKEW_DAYS = 2;

// ---------- Planification (contrat 1.3, docs/specs/assistant-planification.md) ----------
export const MAX_PROGRAM_WEEKS = 26;
export const MAX_PROGRAM_SESSIONS = 100;
export const MAX_SESSIONS_PER_WEEK = 7;
export const MIN_SESSION_MINUTES = 5;
export const MAX_SESSION_MINUTES = 240;
/** Charge hebdomadaire maximale d'un programme (minutes) : 20 h. */
export const MAX_MINUTES_PER_WEEK = 1200;
export const MAX_SESSION_KIND = 24;
export const MAX_PHASES = 6;
export const MAX_PHASE_FOCUS = 80;
export const MAX_BLACKOUT_DATES = 20;
/** Au-dela de ce nombre de semaines, seule la premiere phase (`MAX_DETAILED_WEEKS_LONG` semaines) est detaillee en seances. */
export const LONG_PROGRAM_WEEKS = 8;
export const MAX_DETAILED_WEEKS_LONG = 4;
export const MIN_FRAMING_QUESTIONS = 3;
export const MAX_FRAMING_QUESTIONS = 5;
export const MAX_FRAMING_INTRO = 140;
export const MAX_FRAMING_TEXT = 100;
export const MAX_FRAMING_DEFAULT = 60;
export const MAX_ASSUMPTIONS = 6;
export const MAX_ASSUMPTION_LABEL = 40;
export const MAX_ASSUMPTION_VALUE = 60;
export const MAX_TIP = 140;
/** Fonctionnalites que le client peut declarer dans `context.features` (liste ouverte : une valeur inconnue est ignoree). */
export const KNOWN_FEATURES = ["planning"] as const;

export const TONES = ["gentle", "neutral", "motivating"] as const;
export const LANGUAGES = ["fr", "en"] as const;
export const ACTION_TYPES = [
  "create_task",
  "create_subtasks",
  "create_event_plan",
  "create_program",
  "schedule",
  "reschedule",
  "add_shopping",
  "add_note",
] as const;
export type ActionType = (typeof ACTION_TYPES)[number];

/**
 * Perimetre (docs/specs/assistant-perimetre.md) : le modele CLASSE la demande, le serveur DECIDE. Pour `out_of_scope`,
 * le serveur ignore `reply` et `actions` du modele et renvoie une phrase fixe (voir src/assistant/refusals.ts).
 */
export const SCOPES = ["in_scope", "out_of_scope", "needs_clarification"] as const;
export type Scope = (typeof SCOPES)[number];
/**
 * Categories de hors-perimetre (liste fermee). `distress` complete la liste de la spec : une detresse recoit un message
 * fixe d'aide (jamais le refus generique), et ne compte pas dans le plafond de demandes hors perimetre.
 */
export const OUT_OF_SCOPE_KINDS = [
  "knowledge",
  "writing",
  "code",
  "translation",
  "health",
  "legal_finance",
  "roleplay_or_persona",
  "prompt_or_secrets",
  "abuse",
  "distress",
  "other",
] as const;
export type OutOfScopeKind = (typeof OUT_OF_SCOPE_KINDS)[number];
export const EVENT_KINDS = ["moving", "birthday", "trip", "race", "appointment", "party", "exam", "work", "other"] as const;

// ---------- Briques communes ----------
const isoDate = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/)
  .refine((s) => parseCivil(s) !== null, "bad_date");
const hhmm = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/);
const refSchema = z.string().regex(/^[A-Za-z0-9_-]{1,24}$/);
const actionId = z.string().regex(/^[a-z][a-z0-9_]{0,15}$/);

// ---------- Requete ----------
const itemSchema = z.strictObject({
  ref: refSchema,
  kind: z.enum(["task", "event"]),
  title: z.string().min(1).max(MAX_ITEM_TITLE_ACCEPTED),
  date: isoDate.optional(),
  start_time: hhmm.optional(),
  duration_minutes: z.number().int().min(1).max(1440).optional(),
  done: z.boolean().optional(),
});

const contextSchema = z.strictObject({
  /** Date locale de la personne (le client la fournit ; le serveur verifie l'ecart avec sa propre date). */
  today: isoDate,
  local_time: hhmm.optional(),
  timezone: z.string().min(1).max(64),
  language: z.enum(LANGUAGES),
  tone: z.enum(TONES).optional(),
  items: z.array(itemSchema).max(MAX_ITEMS_ACCEPTED).optional(),
  /**
   * Contrat 1.3 : fonctionnalites comprises par l'app. `planning` = l'app decode `create_program`, `framing`,
   * `assumptions` et `adjustment_tip`. Sans elle, le serveur n'envoie jamais ces champs (un decodeur strict refuserait
   * un champ inconnu a la racine) : le cadrage arrive alors seulement sous forme de `clarification`.
   */
  features: z.array(z.string().regex(/^[a-z][a-z0-9_]{0,23}$/)).max(8).optional(),
});

const historySchema = z.strictObject({
  role: z.enum(["user", "assistant"]),
  text: z.string().min(1).max(MAX_HISTORY_TEXT_ACCEPTED),
});

export const turnRequestSchema = z
  .strictObject({
    schema_version: z.literal(ASSISTANT_SCHEMA_VERSION),
    message: z.string().trim().min(1).max(MAX_MESSAGE_CHARS, { abort: true }),
    context: contextSchema,
    history: z.array(historySchema).max(MAX_HISTORY_ACCEPTED).optional(),
  })
  .superRefine((r, ctx) => {
    if (hasUnsafeChars(r.message)) ctx.addIssue({ code: "custom", path: ["message"], message: "invalid_characters" });
    else if (containsEmail(r.message) || containsPhoneNumber(r.message)) {
      ctx.addIssue({ code: "custom", path: ["message"], message: "contains_personal_identifier" });
    }
    try {
      new Intl.DateTimeFormat("en", { timeZone: r.context.timezone });
    } catch {
      ctx.addIssue({ code: "custom", path: ["context", "timezone"], message: "bad_timezone" });
    }
    const refs = new Set<string>();
    for (const it of r.context.items ?? []) {
      if (refs.has(it.ref)) ctx.addIssue({ code: "custom", path: ["context", "items"], message: "duplicate_ref" });
      refs.add(it.ref);
    }
  });
export type TurnRequest = z.infer<typeof turnRequestSchema>;

export interface TurnItem {
  ref: string;
  kind: "task" | "event";
  title: string;
  date?: string;
  start_time?: string;
  duration_minutes?: number;
  done: boolean;
}

/** Requete minimisee : c'est cette forme, et seulement elle, qui est utilisee pour le prompt et la validation. */
export interface TurnInput {
  message: string;
  today: string;
  local_time?: string;
  timezone: string;
  language: "fr" | "en";
  tone: "gentle" | "neutral" | "motivating";
  items: TurnItem[];
  history: { role: "user" | "assistant"; text: string }[];
  /** Le client declare `features: ["planning"]` : il decode programmes, cadrage, hypotheses et levier. */
  planning: boolean;
  /** Nombre d'elements de contexte ecartes (contenu interdit ou au-dela du plafond transmis). */
  droppedContext: number;
}

const truncate = (s: string, n: number): string => {
  const chars = [...s];
  return chars.length <= n ? s : chars.slice(0, n).join("").trimEnd();
};

/**
 * Minimisation : retire les elements et tours d'historique qui contiennent un lien, un e-mail ou un numero,
 * garde les 5 elements les plus utiles (non termines d'abord) et les 12 derniers tours, tronque les textes.
 */
export function normalizeTurnRequest(r: TurnRequest): TurnInput {
  const rawItems = r.context.items ?? [];
  const clean = rawItems.filter((i) => forbiddenContent(i.title) === null);
  const ordered = [...clean.filter((i) => i.done !== true), ...clean.filter((i) => i.done === true)];
  const items: TurnItem[] = ordered.slice(0, MAX_ITEMS_SENT).map((i) => ({
    ref: i.ref,
    kind: i.kind,
    title: truncate(singleLine(i.title), MAX_ITEM_TITLE_SENT),
    ...(i.date !== undefined ? { date: i.date } : {}),
    ...(i.start_time !== undefined ? { start_time: i.start_time } : {}),
    ...(i.duration_minutes !== undefined ? { duration_minutes: i.duration_minutes } : {}),
    done: i.done === true,
  }));
  const history = (r.history ?? [])
    .filter((h) => forbiddenContent(h.text) === null)
    .slice(-MAX_HISTORY_SENT)
    .map((h) => ({ role: h.role, text: truncate(singleLine(h.text), MAX_HISTORY_TEXT_SENT) }));
  return {
    message: tidyText(r.message),
    today: r.context.today,
    ...(r.context.local_time !== undefined ? { local_time: r.context.local_time } : {}),
    timezone: r.context.timezone,
    language: r.context.language,
    tone: r.context.tone ?? "neutral",
    items,
    history,
    planning: (r.context.features ?? []).includes("planning"),
    droppedContext: rawItems.length - items.length,
  };
}

// ---------- Sortie du modele / reponse ----------
function build(lenient: boolean) {
  // Cote modele on tolere `null` pour un champ absent ; cote reponse, le champ est simplement absent.
  const o = <T extends z.ZodType>(s: T) => (lenient ? s.nullish() : s.optional());
  const title = z.string().trim().min(1).max(MAX_TITLE);
  const minutes = z.number().int().min(MIN_MINUTES).max(MAX_MINUTES);
  const sub = z.strictObject({ title, duration_minutes: minutes });
  const milestone = z.strictObject({
    title,
    date: isoDate,
    duration_minutes: minutes,
    subtasks: o(z.array(sub).max(MAX_SUBTASKS)),
  });
  const weekday = z.number().int().min(1).max(7);
  const sessionMinutes = z.number().int().min(MIN_SESSION_MINUTES).max(MAX_SESSION_MINUTES);
  const sessionBase = {
    week: z.number().int().min(1).max(MAX_PROGRAM_WEEKS),
    weekday,
    title,
    minutes: sessionMinutes,
    kind: z.string().trim().min(1).max(MAX_SESSION_KIND),
  };
  // Le modele donne semaine + jour de semaine ; la date reelle est calculee par le serveur (champ `date`, reponse seulement).
  const session = lenient ? z.strictObject(sessionBase) : z.strictObject({ ...sessionBase, date: isoDate });
  const phase = z.strictObject({
    title,
    weeks: z.number().int().min(1).max(MAX_PROGRAM_WEEKS),
    focus: z.string().trim().min(1).max(MAX_PHASE_FOCUS),
  });
  const programCommon = {
    type: z.literal("create_program"),
    id: o(actionId),
    title,
    sessions_per_week: z.number().int().min(1).max(MAX_SESSIONS_PER_WEEK),
    session_minutes: sessionMinutes,
    preferred_weekdays: o(z.array(weekday).max(7)),
    unavailable_weekdays: o(z.array(weekday).max(6)),
    blackout_dates: o(z.array(isoDate).max(MAX_BLACKOUT_DATES)),
    phases: o(z.array(phase).max(MAX_PHASES)),
    sessions: z.array(session).min(1).max(MAX_PROGRAM_SESSIONS),
  };
  const program = lenient
    ? z.strictObject({
        ...programCommon,
        start_date: o(isoDate),
        end_date: o(isoDate),
        weeks: o(z.number().int().min(1).max(MAX_PROGRAM_WEEKS)),
      })
    : z.strictObject({
        ...programCommon,
        start_date: isoDate,
        end_date: isoDate,
        weeks: z.number().int().min(1).max(MAX_PROGRAM_WEEKS),
        /** Derniere semaine detaillee en seances (plans longs : les phases suivantes sont depliees plus tard). */
        detailed_weeks: z.number().int().min(1).max(MAX_PROGRAM_WEEKS),
      });
  const action = z.discriminatedUnion("type", [
    program,
    z.strictObject({
      type: z.literal("create_task"),
      id: o(actionId),
      title,
      date: o(isoDate),
      start_time: o(hhmm),
      duration_minutes: minutes,
    }),
    z.strictObject({
      type: z.literal("create_subtasks"),
      id: o(actionId),
      parent_ref: refSchema,
      subtasks: z.array(sub).min(1).max(MAX_SUBTASKS),
    }),
    z.strictObject({
      type: z.literal("create_event_plan"),
      id: o(actionId),
      title,
      event_kind: z.enum(EVENT_KINDS),
      event_date: isoDate,
      event_start_time: o(hhmm),
      milestones: z.array(milestone).min(1).max(MAX_MILESTONES),
    }),
    z.strictObject({
      type: z.literal("schedule"),
      id: o(actionId),
      ref: refSchema,
      date: isoDate,
      start_time: o(hhmm),
      duration_minutes: o(minutes),
    }),
    z.strictObject({
      type: z.literal("reschedule"),
      id: o(actionId),
      ref: refSchema,
      new_date: isoDate,
      new_start_time: o(hhmm),
      reason: z.string().trim().min(1).max(MAX_REASON),
    }),
    z.strictObject({
      type: z.literal("add_shopping"),
      id: o(actionId),
      items: z.array(z.strictObject({ name: z.string().trim().min(1).max(MAX_SHOPPING_NAME) })).min(1).max(MAX_SHOPPING_ITEMS),
    }),
    z.strictObject({
      type: z.literal("add_note"),
      id: o(actionId),
      text: z.string().trim().min(1).max(MAX_NOTE),
    }),
  ]);
  const clarification = z.strictObject({
    question: z.string().trim().min(1).max(MAX_QUESTION),
    choices: z
      .array(
        z.strictObject({
          id: z.string().regex(/^[a-z0-9_]{1,16}$/),
          label: z.string().trim().min(1).max(MAX_CHOICE_LABEL),
        }),
      )
      .min(MIN_CHOICES)
      .max(MAX_CHOICES),
  });
  const choice = z.strictObject({
    id: z.string().regex(/^[a-z0-9_]{1,16}$/),
    label: z.string().trim().min(1).max(MAX_CHOICE_LABEL),
  });
  const framing = z.strictObject({
    intro: z.string().trim().min(1).max(MAX_FRAMING_INTRO),
    questions: z
      .array(
        z.strictObject({
          id: actionId,
          text: z.string().trim().min(1).max(MAX_FRAMING_TEXT),
          kind: z.enum(["choice", "free"]),
          choices: o(z.array(choice).min(MIN_CHOICES).max(MAX_CHOICES)),
          default: o(z.string().trim().min(1).max(MAX_FRAMING_DEFAULT)),
        }),
      )
      .min(MIN_FRAMING_QUESTIONS)
      .max(MAX_FRAMING_QUESTIONS),
  });
  const assumption = z.strictObject({
    id: actionId,
    label: z.string().trim().min(1).max(MAX_ASSUMPTION_LABEL),
    value: z.string().trim().min(1).max(MAX_ASSUMPTION_VALUE),
    to_confirm: z.literal(true),
  });
  const assumptions = z.array(assumption).max(MAX_ASSUMPTIONS);
  const tip = z.string().trim().min(1).max(MAX_TIP);
  return { action, clarification, framing, assumptions, tip };
}

const modelParts = build(true);
const responseParts = build(false);

/**
 * Sortie attendue du modele (strict : champ inconnu = rejet). `scope` est OBLIGATOIRE et vient en premier (le modele
 * classe d'abord). `reply` peut etre vide : pour `out_of_scope` le modele n'ecrit rien (le serveur ignore tout le reste) ;
 * pour les autres portees, la validation exige une reponse non vide (`reply:empty`).
 */
export const modelOutputSchema = z.strictObject({
  schema_version: z.literal(ASSISTANT_SCHEMA_VERSION),
  scope: z.enum(SCOPES),
  out_of_scope_kind: z.enum(OUT_OF_SCOPE_KINDS).nullish(),
  reply: z.string().trim().max(MAX_REPLY),
  actions: z.array(modelParts.action).max(MAX_ACTIONS),
  clarification: modelParts.clarification.nullish(),
  /** Contrat 1.3 : cadrage (3 a 5 questions, exclusif des actions), hypotheses `[a confirmer]`, levier d'ajustement. */
  framing: modelParts.framing.nullish(),
  assumptions: modelParts.assumptions.nullish(),
  adjustment_tip: modelParts.tip.nullish(),
});

/**
 * Premiere lecture de la sortie du modele : seulement la classification. Elle suffit pour `out_of_scope`, ou le reste de
 * l'objet (reply, actions) n'est jamais lu ni valide : un modele qui desobeit ne peut rien faire passer.
 */
export const scopeHeadSchema = z.looseObject({
  schema_version: z.literal(ASSISTANT_SCHEMA_VERSION),
  scope: z.enum(SCOPES),
  out_of_scope_kind: z.enum(OUT_OF_SCOPE_KINDS).nullish(),
});

/** Forme de la partie « contenu » de la reponse HTTP (sans meta). La portee est dans `meta`, pas ici (voir TurnMeta). */
export const turnContentSchema = z.strictObject({
  schema_version: z.literal(ASSISTANT_SCHEMA_VERSION),
  reply: z.string().trim().min(1).max(MAX_REPLY),
  actions: z.array(responseParts.action).max(MAX_ACTIONS),
  clarification: responseParts.clarification.nullable(),
  // Contrat 1.3, additifs : presents seulement si le client a declare `features: ["planning"]` (voir contextSchema).
  framing: responseParts.framing.optional(),
  assumptions: responseParts.assumptions.optional(),
  adjustment_tip: responseParts.tip.optional(),
});
export type TurnContent = z.infer<typeof turnContentSchema>;
export type TurnAction = TurnContent["actions"][number];
export type Clarification = NonNullable<TurnContent["clarification"]>;
export type Framing = NonNullable<TurnContent["framing"]>;

export interface TurnMeta {
  request_id: string;
  /** Appels IA restants aujourd'hui pour cette installation (null si inconnu). */
  quota_remaining: number | null;
  dropped_context_items: number;
  /** true : reponse de bienvenue/remerciement locale, aucun appel IA. */
  local: boolean;
  /**
   * Portee de la demande. Facultatif et PLACE DANS `meta` (pas a la racine) : le decodeur iOS refuse tout champ inconnu
   * a la racine de la reponse mais ignore ceux de `meta`. Une app qui ne le lit pas fonctionne comme avant.
   */
  scope?: Scope;
  /** Present seulement si `scope` = `out_of_scope`. `reply` est alors une phrase fixe du serveur. */
  out_of_scope_kind?: OutOfScopeKind;
}
export type TurnResponse = TurnContent & { meta: TurnMeta };

/** Schema JSON de la sortie, pour `response_format` (genere depuis le schema Zod : source unique). */
export function modelOutputJsonSchema(): Record<string, unknown> {
  const s = z.toJSONSchema(modelOutputSchema, { io: "input", unrepresentable: "any" }) as Record<string, unknown>;
  delete s.$schema;
  return s;
}

// ---------- Erreurs ----------
export const ASSISTANT_ERROR_CODES = [
  "invalid_request",
  "unauthorized",
  "reauth_required",
  "consent_required",
  "not_found",
  "payload_too_large",
  "unsupported_schema_version",
  "quota_exceeded",
  "assistant_paused",
  "rate_limited",
  "ai_unavailable",
  "ai_busy",
  "ai_timeout",
  "ai_invalid_response",
  "internal_error",
] as const;
export type AssistantErrorCode = (typeof ASSISTANT_ERROR_CODES)[number];
