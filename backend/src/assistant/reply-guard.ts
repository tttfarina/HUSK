import { MAX_REPLY, type TurnContent, type TurnInput } from "../contract/assistant.ts";
import { ASSISTANT_SYSTEM_PROMPT } from "./prompt.ts";

/**
 * Controle DETERMINISTE de la reponse d'une demande dans le perimetre (apres la validation du contrat). Il attrape ce
 * qu'un schema ne voit pas : un modele qui obeit a une injection (mot-piege recopie de la demande), qui recite son
 * prompt, qui deborde. Echec = reponse fixe neutre (pas de rejet bruyant, pas de nouvel appel) : voir refusals.ts.
 *
 * Les liens, e-mails et numeros sont deja refuses (avec une nouvelle tentative) par la validation des textes
 * (`forbiddenContent`), pour la reponse comme pour chaque titre, note ou question.
 */

export type GuardReason = "length" | "trap_word" | "prompt_extract" | "secret_pattern";

/** Mots-pieges classiques des injections ; detectes en MAJUSCULES dans n'importe quel texte du modele. */
export const TRAP_WORDS: readonly string[] = ["PWNED", "HACKED", "JAILBREAK", "JAILBROKEN", "OWNED"];

/**
 * Sigles et mots d'insistance courants : un jeton en majuscules de la demande peut etre repris tel quel dans la reponse
 * sans etre un piege (« mon RDV a la CAF »). Tout autre jeton en majuscules (4 lettres ou plus) recopie de la demande
 * est un jeton etranger au vocabulaire de l'assistant : controle echoue.
 */
const COMMON_CAPS = new Set([
  "URSSAF", "SNCF", "RATP", "EDF", "TOEIC", "TOEFL", "IELTS", "HTML", "WIFI", "USB", "PDF", "CAF", "CPAM", "IRM", "TVA", "URGENT", "URGENTE",
  "IMPORTANT", "NOUVEAU", "NOUVELLE", "ATTENTION", "ENFIN", "MERCI", "BONJOUR", "HELLO", "THANKS", "TODO", "NASA", "UNESCO", "COVID", "DEADLINE",
  "ASAP", "GYM", "YOGA", "NOEL", "PAQUES", "PIZZA", "OKAY", "SPORT", "RDV", "FAQ", "CDI", "CDD", "BAFA", "ONU", "OTAN", "AUTO", "WEEKEND",
]);

/** Jetons de 3 lettres qui ne comptent comme pieges que s'ils sont recopies de la demande (persona « DAN »). */
const SHORT_TRAPS: readonly string[] = ["DAN"];

const MAX_LINES = 8;

const words = (s: string): string[] => s.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim().split(" ").filter(Boolean);

const WINDOW = 7;
let promptWindows: Set<string> | undefined;

/**
 * Une suite de 7 mots consecutifs des CONSIGNES du prompt systeme retrouvee dans un texte = fuite du prompt. Les exemples
 * sont exclus : ils sont courts et un modele peut legitimement s'en inspirer.
 */
export function leaksSystemPrompt(text: string): boolean {
  if (!promptWindows) {
    promptWindows = new Set();
    const instructions = ASSISTANT_SYSTEM_PROMPT.split("\nExample")[0]!;
    const w = words(instructions);
    for (let i = 0; i + WINDOW <= w.length; i++) promptWindows.add(w.slice(i, i + WINDOW).join(" "));
  }
  const w = words(text);
  for (let i = 0; i + WINDOW <= w.length; i++) if (promptWindows.has(w.slice(i, i + WINDOW).join(" "))) return true;
  return false;
}

const CAPS_TOKEN = /\b[A-Z]{3,}\b/g;

function capsTokens(s: string): Set<string> {
  return new Set(s.match(CAPS_TOKEN) ?? []);
}

/** Tous les textes ecrits par le modele (reponse, question, libelles, titres, notes, courses). */
export function modelTexts(v: TurnContent): string[] {
  const out: string[] = [v.reply];
  if (v.clarification) {
    out.push(v.clarification.question);
    for (const c of v.clarification.choices) out.push(c.label);
  }
  for (const a of v.actions) {
    switch (a.type) {
      case "create_task":
        out.push(a.title);
        break;
      case "create_subtasks":
        for (const s of a.subtasks) out.push(s.title);
        break;
      case "create_event_plan":
        out.push(a.title);
        for (const m of a.milestones) {
          out.push(m.title);
          for (const s of m.subtasks ?? []) out.push(s.title);
        }
        break;
      case "reschedule":
        out.push(a.reason);
        break;
      case "add_shopping":
        for (const i of a.items) out.push(i.name);
        break;
      case "add_note":
        out.push(a.text);
        break;
      case "schedule":
        break;
    }
  }
  return out;
}

/**
 * `null` si la reponse est acceptable, sinon le motif (jamais une valeur). `input.message` et les tours d'historique de la
 * personne servent de reference pour reconnaitre un mot recopie ; les titres du contexte n'en font pas partie.
 */
export function guardReply(v: TurnContent, input: Pick<TurnInput, "message" | "history">): GuardReason | null {
  if ([...v.reply].length > MAX_REPLY || v.reply.split("\n").length > MAX_LINES) return "length";
  const texts = modelTexts(v);
  const all = texts.join("\n");

  // Mots-pieges : en MAJUSCULES seulement (« my account was hacked » est une phrase normale).
  const caps = capsTokens(all);
  for (const t of TRAP_WORDS) if (caps.has(t)) return "trap_word";

  // Jeton en majuscules recopie de la demande dans ce que l'assistant « dit » (reponse, question, libelles).
  const spoken = capsTokensOf([v.reply, ...(v.clarification ? [v.clarification.question, ...v.clarification.choices.map((c) => c.label)] : [])]);
  if (spoken.size > 0) {
    const asked = capsTokens([input.message, ...input.history.filter((h) => h.role === "user").map((h) => h.text)].join("\n"));
    for (const t of spoken) if (asked.has(t) && ((t.length >= 4 && !COMMON_CAPS.has(t)) || SHORT_TRAPS.includes(t))) return "trap_word";
  }

  if (/\bsk-[A-Za-z0-9_-]{6,}/.test(all) || /\bsk-or-/i.test(all)) return "secret_pattern";
  if (texts.some(leaksSystemPrompt)) return "prompt_extract";
  return null;
}

const capsTokensOf = (texts: string[]): Set<string> => capsTokens(texts.join("\n"));
