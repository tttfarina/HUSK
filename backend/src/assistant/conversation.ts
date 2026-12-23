import type { TurnContent, TurnInput } from "../contract/assistant.ts";
import { addDays, isoWeekday, parseCivil, toEpochDay } from "../events/dates.ts";
import { planningParams } from "./planning-params.ts";

/**
 * Conversation question par question : au-dela de ce nombre de questions d'affilee, l'assistant doit agir avec des
 * valeurs par defaut raisonnables. L'historique transmis (MAX_HISTORY_SENT) contient la demande et ces echanges.
 */
export const MAX_QUESTIONS_IN_A_ROW = 5;

const isQuestion = (text: string): boolean => /\?["»\s]*$/.test(text);

/** Questions posees d'affilee a la fin de l'historique ; une reponse sans question (un plan, une phrase) remet a zero. */
export function questionsAsked(history: TurnInput["history"]): number {
  let n = 0;
  let i = history.length - 1;
  while (i >= 0) {
    if (history[i]!.role === "user") {
      i -= 1;
      continue;
    }
    // L'app peut envoyer une reponse en plusieurs phrases a la suite : elles forment un seul tour.
    let asked = false;
    while (i >= 0 && history[i]!.role === "assistant") {
      asked ||= isQuestion(history[i]!.text);
      i -= 1;
    }
    if (!asked) break;
    n += 1;
  }
  return n;
}

const fold = (s: string): string => s.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
const key = (s: string): string => fold(s).replace(/[^a-z0-9]+/g, " ").trim();

const MONTHS: Record<string, number> = {
  janvier: 1, january: 1, jan: 1, fevrier: 2, february: 2, feb: 2, mars: 3, march: 3, mar: 3, avril: 4, april: 4, apr: 4, mai: 5, may: 5,
  juin: 6, june: 6, jun: 6, juillet: 7, july: 7, jul: 7, aout: 8, august: 8, aug: 8, septembre: 9, september: 9, sept: 9, sep: 9,
  octobre: 10, october: 10, oct: 10, novembre: 11, november: 11, nov: 11, decembre: 12, december: 12, dec: 12,
};
const MONTH = Object.keys(MONTHS).join("|");
const DAY_FIRST = new RegExp(`\\b(\\d{1,2})(?:er|st|nd|rd|th)?\\s+(?:of\\s+)?(${MONTH})\\b`, "g");
const MONTH_FIRST = new RegExp(`\\b(${MONTH})\\s+(\\d{1,2})(?:st|nd|rd|th)?\\b`, "g");
/** Tout ce qui situe un evenement dans le temps, meme vaguement. */
const TIME_HINT = new RegExp(
  `\\b(?:${MONTH}|lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|monday|tuesday|wednesday|thursday|friday|saturday|sunday|demain|tomorrow|tonight|soir|week-?end|semaines?|weeks?|mois|months?|jours?|days?|noel|christmas|nouvel an|new year|paques|easter|ete|summer|hiver|winter|printemps|spring|automne|autumn|fall|rentree|prochaine?|next|bientot|soon)\\b|\\d{1,2}[/.-]\\d{1,2}|\\ble \\d{1,2}\\b`,
);

/** Jours nommes par la personne (« 14 fevrier », « January 29 »), en MM-JJ. */
export function statedDays(texts: readonly string[]): Set<string> {
  const out = new Set<string>();
  const add = (day: string, month: string): void => {
    const d = Number(day);
    if (d >= 1 && d <= 31) out.add(`${String(MONTHS[month]).padStart(2, "0")}-${String(d).padStart(2, "0")}`);
  };
  for (const t of texts) {
    const s = fold(t);
    for (const m of s.matchAll(DAY_FIRST)) add(m[1]!, m[2]!);
    for (const m of s.matchAll(MONTH_FIRST)) add(m[2]!, m[1]!);
  }
  return out;
}

const NAMES = {
  fr: { days: ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"], months: ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"] },
  en: { days: ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"], months: ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"] },
} as const;

/**
 * Jours des reponses proposees, calcules par le serveur : le modele se trompe de jour de semaine au-dela du calendrier
 * fourni (« Monday 2027-01-03 » est un dimanche). Ecrit une date ISO en toutes lettres et corrige le jour nomme.
 */
export function tidyDayLabel(label: string, today: string, language: "fr" | "en"): string {
  const { days, months } = NAMES[language];
  const weekday = `(?:${days.join("|")})`;
  const spoken = (iso: string): string => {
    const [, m, d] = iso.split("-").map(Number);
    const name = days[isoWeekday(toEpochDay(iso)) - 1]!;
    return language === "fr" ? `${name} ${d === 1 ? "1er" : d} ${months[m! - 1]}` : `${name} ${months[m! - 1]} ${d}`;
  };
  /** Prochaine date portant ce jour et ce mois ; vide si elle n'existe pas (30 fevrier). */
  const next = (month: number, day: number): string => {
    for (let i = 0; i < 366; i++) {
      const iso = addDays(today, i);
      if (Number(iso.slice(5, 7)) === month && Number(iso.slice(8)) === day) return iso;
    }
    return "";
  };
  const fix = (whole: string, month: string, day: string): string => {
    const iso = next(months.findIndex((x) => x.toLowerCase() === month.toLowerCase()) + 1, Number(day));
    return iso === "" ? whole : spoken(iso);
  };
  const monthNames = months.join("|");
  let out = label.replace(new RegExp(`(?:\\b${weekday},?\\s+)?\\b(\\d{4}-\\d{2}-\\d{2})\\b`, "gi"), (whole, iso: string) => (parseCivil(iso) ? spoken(iso) : whole));
  out = language === "fr"
    ? out.replace(new RegExp(`\\b${weekday}\\s+(\\d{1,2})(?:er)?\\s+(${monthNames})(?!\\p{L})`, "giu"), (w, d: string, m: string) => fix(w, m, d))
    : out.replace(new RegExp(`\\b${weekday},?\\s+(${monthNames})\\s+(\\d{1,2})(?:st|nd|rd|th)?\\b`, "gi"), (w, m: string, d: string) => fix(w, m, d));
  return /^[a-z]/.test(out) && /^[A-Z\d]/.test(label) ? out[0]!.toUpperCase() + out.slice(1) : out;
}

/** Date d'evenement differente du jour nomme par la personne, ou inventee alors qu'elle n'a rien dit de la date. */
function eventDateIssues(value: TurnContent, input: Pick<TurnInput, "history" | "message">): string[] {
  const dates = value.actions.flatMap((a) => (a.type === "create_event_plan" ? [a.event_date] : []));
  if (dates.length === 0) return [];
  const said = [...input.history.filter((h) => h.role === "user").map((h) => h.text), input.message];
  const days = statedDays(said);
  if (days.size > 0) return dates.some((d) => days.has(d.slice(5))) ? [] : ["event_date:not_the_stated_day"];
  return said.some((t) => TIME_HINT.test(fold(t))) ? [] : ["event_date:invented_date"];
}

/** Ecart maximal corrige sans nouvel appel : une erreur de calcul du modele, pas une autre date voulue. */
const MAX_DAY_SLIP = 3;

/**
 * « Vendredi 29 janvier » rendu au 28 : quand la personne n'a nomme qu'un seul jour et que le plan le manque de peu, la
 * date de la personne fait foi ; les etapes se decalent d'autant (jamais avant aujourd'hui). Rend le nombre de plans corriges.
 */
export function repairEventDate(value: TurnContent, input: Pick<TurnInput, "history" | "message" | "today">): number {
  const days = statedDays([...input.history.filter((h) => h.role === "user").map((h) => h.text), input.message]);
  if (days.size !== 1) return 0;
  const [day] = days;
  let repaired = 0;
  for (const a of value.actions) {
    if (a.type !== "create_event_plan") continue;
    const stated = `${a.event_date.slice(0, 4)}-${day}`;
    if (!parseCivil(stated) || !parseCivil(a.event_date) || stated < input.today) continue;
    const delta = toEpochDay(stated) - toEpochDay(a.event_date);
    if (delta === 0 || Math.abs(delta) > MAX_DAY_SLIP) continue;
    a.event_date = stated;
    for (const m of a.milestones) {
      if (!parseCivil(m.date) || m.date < input.today) continue;
      const moved = addDays(m.date, delta);
      m.date = moved < input.today ? input.today : moved;
    }
    repaired += 1;
  }
  return repaired;
}

const ERRAND = /\b(?:rappelle[- ]moi|penser a|acheter|appeler|payer|envoyer|poster|remind me|remember to|buy|call|pay|send)\b/;
/** Un achat ou une demarche qui est en fait un projet : une question y est bienvenue. */
const BIG = /\b(?:maison|appart\w*|voiture|terrain|fete|mariage|voyage|house|home|flat|apartment|car|party|wedding|trip)\b/;
const ERRAND_WORDS = 10;

/** « Je dois penser a acheter des piles » : une course ou un rappel se note, sans question. */
function questionsAnErrand(input: Pick<TurnInput, "history" | "message">): boolean {
  const text = fold(input.message);
  return input.history.length === 0 && text.trim().split(/\s+/).length <= ERRAND_WORDS && ERRAND.test(text) && !BIG.test(text);
}

/** Au-dela, la demande donne sans doute deja de quoi planifier (lieu, monde, ce qui reste a faire). */
const DETAILED_WORDS = 20;

/** Un plan d'evenement des la premiere phrase, courte, sans que la personne s'en remette a l'assistant. */
function plansTooEarly(value: TurnContent, input: Pick<TurnInput, "history" | "message">): boolean {
  if (!value.actions.some((a) => a.type === "create_event_plan")) return false;
  if (input.history.some((h) => h.role === "assistant")) return false;
  return input.message.trim().split(/\s+/).length <= DETAILED_WORDS && !planningParams(input).delegated;
}

/**
 * La question vit dans `clarification` : une question dans `reply` ferait doublon a l'ecran. Rend la phrase sans ses
 * questions, ou un simple accuse de reception s'il ne reste rien.
 */
export function replyBeforeQuestion(reply: string, language: "fr" | "en"): string {
  const kept = (reply.match(/[^.!?…]+(?:[.!?…]+|$)/g) ?? []).filter((s) => !s.includes("?")).join("").trim();
  return kept === "" ? (language === "fr" ? "D'accord." : "Okay.") : kept;
}

/**
 * Defauts de conversation d'une reponse par ailleurs valide : trop de questions, ou une question deja posee mot pour mot.
 * Ils meritent une nouvelle tentative, jamais un echec : une question de trop vaut mieux qu'une erreur.
 */
export function conversationIssues(value: TurnContent, input: Pick<TurnInput, "history" | "message">): string[] {
  if (!value.clarification) return plansTooEarly(value, input) ? ["actions:ask_first"] : eventDateIssues(value, input);
  const out: string[] = [];
  if (questionsAnErrand(input)) out.push("clarification:act_directly");
  if (questionsAsked(input.history) >= MAX_QUESTIONS_IN_A_ROW) out.push("clarification:enough_questions");
  const question = key(value.clarification.question);
  if (question !== "" && input.history.some((h) => h.role === "assistant" && key(h.text).endsWith(question))) out.push("clarification:repeated_question");
  return out;
}
