import type { CompletionBank } from "../contract/completions.ts";
import type { EventBanks } from "../contract/events.ts";
import { tokenize } from "../completion/normalize.ts";
import { EVENT_FILLERS } from "./recognize.ts";

/**
 * Homonymes : mots de la banque qui sont aussi des prenoms ou des lieux (« marie » pour se marier, « nice » en
 * anglais, « bill » pour une facture). Ils ne partent JAMAIS vers l'IA, meme s'ils sont dans le vocabulaire :
 * la phrase est reconnue localement sans eux, et l'IA ne perd qu'un mot. Liste a completer apres chaque
 * revue des banques (le test verifie qu'aucun de ces mots n'est transmissible).
 */
export const NEVER_SENT: ReadonlySet<string> = new Set(["marie", "nice", "bill", "rose", "paris", "lyon", "jean", "mark", "pat", "will", "may", "grace", "joy", "hope", "eden", "florence", "orange"]);

/**
 * Vocabulaire connu (mots normalises) tire des banques relues : types d'evenements, idees, completions.
 * Seuls ces mots peuvent partir vers l'IA : un prenom, un lieu ou toute autre donnee personnelle n'en fait
 * pas partie et est donc retire avant l'envoi.
 */
export function buildVocabulary(banks: EventBanks, completions?: CompletionBank): ReadonlySet<string> {
  const v = new Set<string>();
  const add = (s: string): void => {
    for (const t of tokenize(s)) if (!EVENT_FILLERS.has(t) && !NEVER_SENT.has(t)) v.add(t);
  };
  for (const t of banks.events.list) {
    for (const lang of ["fr", "en"] as const) {
      add(t.label[lang]);
      [...t.keywords[lang], ...t.synonyms[lang]].forEach(add);
    }
  }
  for (const i of banks.ideas.ideas) {
    add(i.text.fr);
    add(i.text.en);
  }
  if (completions) {
    for (const e of completions.entries) {
      for (const lang of ["fr", "en"] as const) {
        add(e.text[lang]);
        [...e.keywords[lang], ...e.synonyms[lang]].forEach(add);
      }
    }
  }
  return v;
}

/** Mots a transmettre : ceux de la phrase presents dans le vocabulaire, sans doublon, ordre conserve. */
export function sanitizeTokens(tokens: string[], vocabulary: ReadonlySet<string>): string[] {
  const out: string[] = [];
  for (const t of tokens) if (vocabulary.has(t) && !out.includes(t)) out.push(t);
  return out;
}

/**
 * Vocabulaire des objectifs : mots des completions et, si fournies, des banques d'evenements. Memes principes
 * que `buildVocabulary` (mots relus, homonymes exclus), sans les mots de remplissage ni les nombres.
 */
export function buildGoalVocabulary(completions: CompletionBank, events?: EventBanks): ReadonlySet<string> {
  const v = new Set<string>(events ? buildVocabulary(events, completions) : []);
  const add = (s: string): void => {
    for (const t of tokenize(s)) if (!/\d/.test(t) && !NEVER_SENT.has(t)) v.add(t);
  };
  for (const e of completions.entries) {
    for (const lang of ["fr", "en"] as const) {
      add(e.text[lang]);
      [...e.keywords[lang], ...e.synonyms[lang]].forEach(add);
    }
  }
  return v;
}
