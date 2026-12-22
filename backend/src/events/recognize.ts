import type { EventBank, EventType } from "../contract/events.ts";
import { CONSTANTS, tokenScore } from "../completion/engine.ts";
import { MAX_INPUT_CHARS, MAX_QUERY_TOKENS, stem, tokenize } from "../completion/normalize.ts";

/**
 * Reconnaissance du type d'evenement : memes principes que le moteur de completion (normalisation, mots-cles
 * 1000, synonymes 900, mots du libelle 600, correspondance exacte / debut de mot / faute, entiers uniquement),
 * plus une liste de mots de remplissage propre aux evenements. Documentation : backend/README.md.
 */
export const EVENT_RECOGNITION = {
  /** Poids du score de classement (pourcentages, somme = 100). Seul le classement l'utilise. */
  W_MATCH: 85,
  W_POPULARITY: 15,
  /** Un second type a moins de cette marge (millieme) du meilleur rend la phrase ambigue. */
  AMBIGUITY_MARGIN: 100,
  MAX_OPTIONS: 4,
} as const;

const FILLER_LIST = `
preparer prepare planifier prevoir organiser organisation evenement projet programme plan idee aide aider besoin
prochain prochaine bientot demain hier aujourd hui semaine mois jour annee dans
personne invites dix vingt trente cinquante cent
janvier fevrier mars avril mai juin juillet aout septembre octobre novembre decembre
lundi mardi mercredi jeudi vendredi samedi dimanche
ami amie copain copine pere mere papa maman frere soeur fils fille enfant mari epouse epoux femme conjoint collegue patron
voisin voisine grand parent mamie papi tante oncle cousin cousine
organise organize planning event next soon tomorrow week month day year
people guests ten twenty thirty fifty hundred
january february march april june july august september october november december
monday tuesday wednesday thursday friday saturday sunday
friend mom mum dad mother father brother sister son daughter child husband wife partner colleague boss neighbor neighbour aunt uncle grandma grandpa grandmother grandfather
`;
/** Mots de remplissage (verbes de preparation, dates, liens de parente) : retires apres normalisation. */
export const EVENT_FILLERS: ReadonlySet<string> = new Set(
  FILLER_LIST.split(/\s+/)
    .filter(Boolean)
    .map((w) => stem(w)),
);

/** Mots significatifs d'une phrase d'evenement : normalisation commune, sans remplissage ni nombre, 6 derniers mots. */
export function eventTokens(input: string): string[] {
  const tail = input.length > MAX_INPUT_CHARS ? input.slice(input.length - MAX_INPUT_CHARS) : input;
  const out = tokenize(tail).filter((t) => !EVENT_FILLERS.has(t) && !/^\d+$/.test(t));
  return out.length > MAX_QUERY_TOKENS ? out.slice(out.length - MAX_QUERY_TOKENS) : out;
}

export interface EventCandidate {
  id: string;
  /** Correspondance (millieme, 0..1000). */
  match: number;
  /** Score de classement (millieme). */
  score: number;
}

export type Recognition =
  | { kind: "recognized"; type_id: string; match: number }
  | { kind: "ambiguous"; options: string[] }
  | { kind: "none" };

export interface RecognitionResult {
  tokens: string[];
  candidates: EventCandidate[];
  topMatch: number;
  outcome: Recognition;
}

interface Indexed {
  type: EventType;
  terms: Map<string, number>;
}

function addTerms(map: Map<string, number>, source: string, weight: number): void {
  for (const t of tokenize(source)) if ((map.get(t) ?? 0) < weight) map.set(t, weight);
}

export class EventRecognizer {
  readonly bank: EventBank;
  private readonly index: Indexed[];

  constructor(bank: EventBank) {
    this.bank = bank;
    this.index = bank.list.map((type) => {
      const terms = new Map<string, number>();
      for (const lang of ["fr", "en"] as const) {
        addTerms(terms, type.label[lang], CONSTANTS.TERM_TEXT_WORD);
        for (const k of type.synonyms[lang]) addTerms(terms, k, CONSTANTS.TERM_SYNONYM);
        for (const k of type.keywords[lang]) addTerms(terms, k, CONSTANTS.TERM_KEYWORD);
      }
      return { type, terms };
    });
  }

  recognize(text: string): RecognitionResult {
    const C = CONSTANTS;
    const tokens = eventTokens(text);
    if (tokens.length === 0) return { tokens, candidates: [], topMatch: 0, outcome: { kind: "none" } };
    const candidates: EventCandidate[] = [];
    for (const { type, terms } of this.index) {
      let sum = 0;
      let matched = 0;
      tokens.forEach((t, i) => {
        const s = tokenScore(t, i === tokens.length - 1, terms);
        if (s > 0) {
          sum += s;
          matched += 1;
        }
      });
      if (matched === 0) continue;
      const unmatched = tokens.length - matched;
      const match = Math.floor((sum * C.UNMATCHED_DEN) / (matched * C.UNMATCHED_DEN + unmatched * C.UNMATCHED_NUM));
      if (match < C.MIN_MATCH) continue;
      const score = Math.floor((EVENT_RECOGNITION.W_MATCH * match + EVENT_RECOGNITION.W_POPULARITY * type.popularity * 10) / 100);
      candidates.push({ id: type.id, match, score });
    }
    candidates.sort((a, b) => b.score - a.score || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
    const topMatch = candidates.reduce((m, c) => Math.max(m, c.match), 0);
    if (topMatch < C.LOCAL_THRESHOLD) return { tokens, candidates, topMatch, outcome: { kind: "none" } };
    const contenders = candidates.filter((c) => c.match >= C.LOCAL_THRESHOLD && c.match >= topMatch - EVENT_RECOGNITION.AMBIGUITY_MARGIN);
    if (contenders.length >= 2) {
      return {
        tokens,
        candidates,
        topMatch,
        outcome: { kind: "ambiguous", options: contenders.slice(0, EVENT_RECOGNITION.MAX_OPTIONS).map((c) => c.id) },
      };
    }
    const best = contenders[0]!;
    return { tokens, candidates, topMatch, outcome: { kind: "recognized", type_id: best.id, match: best.match } };
  }
}
