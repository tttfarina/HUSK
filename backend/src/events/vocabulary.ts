import type { CompletionBank } from "../contract/completions.ts";
import type { EventBanks } from "../contract/events.ts";
import { tokenize } from "../completion/normalize.ts";
import { EVENT_FILLERS } from "./recognize.ts";

/**
 * Vocabulaire connu (mots normalises) tire des banques relues : types d'evenements, idees, completions.
 * Seuls ces mots peuvent partir vers l'IA : un prenom, un lieu ou toute autre donnee personnelle n'en fait
 * pas partie et est donc retire avant l'envoi.
 */
export function buildVocabulary(banks: EventBanks, completions?: CompletionBank): ReadonlySet<string> {
  const v = new Set<string>();
  const add = (s: string): void => {
    for (const t of tokenize(s)) if (!EVENT_FILLERS.has(t)) v.add(t);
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
