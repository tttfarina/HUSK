import type { CompletionBank, CompletionEntry } from "../contract/completions.ts";
import type { ProfileSummary } from "../contract/request.ts";
import { editDistance, maxTypos, queryTokens, tokenize } from "./normalize.ts";

/**
 * Constantes du moteur de reference. TOUT est en entiers (milliemes) pour que Swift donne
 * exactement les memes resultats : aucune virgule flottante dans le calcul des scores.
 */
export const ENGINE_VERSION = 1;
export const CONSTANTS = {
  /** Poids d'un terme de l'entree selon sa source (milliemes). */
  TERM_KEYWORD: 1000,
  TERM_SYNONYM: 900,
  TERM_TEXT_WORD: 600,
  /** Multiplicateur selon le type de correspondance (milliemes). */
  MATCH_EXACT: 1000,
  MATCH_PREFIX: 850,
  MATCH_FUZZY: 700,
  MATCH_FUZZY_PREFIX: 600,
  /** Longueur minimale du dernier mot pour la correspondance par debut de mot. */
  MIN_PREFIX_LEN: 2,
  /** Longueur minimale du dernier mot pour le prefixe approximatif. */
  MIN_FUZZY_PREFIX_LEN: 4,
  /** Un mot de la requete sans correspondance compte pour 1/UNMATCHED_DEN dans la moyenne (ici 1/2). */
  UNMATCHED_NUM: 1,
  UNMATCHED_DEN: 2,
  /** Un candidat doit avoir une correspondance d'au moins ce niveau (millieme) pour etre propose. */
  MIN_MATCH: 400,
  /** Poids du score final (pourcentages, somme = 100). */
  W_MATCH: 70,
  W_POPULARITY: 15,
  W_PROFILE: 10,
  W_RECENT: 5,
  /** Adequation au profil : neutre, favorable, defavorable (milliemes). */
  FIT_NEUTRAL: 500,
  FIT_YES: 1000,
  FIT_NO: 0,
  /** Penalites de diversite (millieme retire par suggestion deja choisie du meme sous-theme / de la meme famille). */
  DIV_SAME_SUBTHEME: 300,
  DIV_SAME_FAMILY: 60,
  MAX_RESULTS: 5,
  /** Seuil de l'echelle : la meilleure correspondance doit atteindre ce niveau pour une completion locale. */
  LOCAL_THRESHOLD: 600,
  /** Ambiguite : familles dont une correspondance est a moins de AMBIGUITY_MARGIN de la meilleure. */
  AMBIGUITY_MARGIN: 100,
  AMBIGUITY_MIN_FAMILIES: 3,
  AMBIGUITY_MIN_ENTRIES_PER_FAMILY: 2,
  MAX_CLARIFICATION_OPTIONS: 4,
} as const;

export interface CompletionQuery {
  text: string;
  profile?: ProfileSummary | undefined;
  /** Identifiants de completions choisies recemment (au plus 20 utilises). */
  recent_ids?: string[] | undefined;
  /** Restreint aux completions de cette famille (apres une question de clarification). */
  context_family?: string | undefined;
  limit?: number | undefined;
}

export interface Suggestion {
  id: string;
  /** Score final (millieme, 0..1000) apres diversite. */
  score: number;
  /** Correspondance avec le texte (millieme, 0..1000). */
  match: number;
}

export interface EngineResult {
  tokens: string[];
  suggestions: Suggestion[];
  /** Meilleure correspondance parmi tous les candidats (0 si aucun). */
  topMatch: number;
  /** Familles en concurrence (vide si la requete n'est pas ambigue), ordonnees. */
  ambiguousFamilies: string[];
}

interface Indexed {
  entry: CompletionEntry;
  terms: Map<string, number>;
}

export interface Scored {
  entry: CompletionEntry;
  match: number;
  base: number;
}

function addTerms(map: Map<string, number>, source: string, weight: number): void {
  for (const t of tokenize(source)) {
    if ((map.get(t) ?? 0) < weight) map.set(t, weight);
  }
}

/** Score d'un mot de la requete contre les termes d'une entree (0 si aucune correspondance). */
export function tokenScore(q: string, isLast: boolean, terms: Map<string, number>): number {
  const C = CONSTANTS;
  let best = 0;
  const exact = terms.get(q);
  if (exact !== undefined) best = Math.floor((exact * C.MATCH_EXACT) / 1000);
  const dist = maxTypos(q.length);
  for (const [term, w] of terms) {
    if (isLast && q.length >= C.MIN_PREFIX_LEN && term.length > q.length && term.startsWith(q)) {
      best = Math.max(best, Math.floor((w * C.MATCH_PREFIX) / 1000));
    }
    if (dist > 0 && term !== q) {
      if (editDistance(q, term, dist) <= dist) best = Math.max(best, Math.floor((w * C.MATCH_FUZZY) / 1000));
      if (isLast && q.length >= C.MIN_FUZZY_PREFIX_LEN && term.length > q.length && editDistance(q, term.slice(0, q.length), 1) <= 1) {
        best = Math.max(best, Math.floor((w * C.MATCH_FUZZY_PREFIX) / 1000));
      }
    }
  }
  return best;
}

function profileFit(e: CompletionEntry, p: ProfileSummary | undefined): number | "exclude" {
  const C = CONSTANTS;
  const c = e.conditions;
  if (!c) return C.FIT_NEUTRAL;
  const parts: number[] = [];
  if (c.situation) {
    parts.push(p?.situation ? (p.situation.some((s) => c.situation!.includes(s)) ? C.FIT_YES : C.FIT_NO) : C.FIT_NEUTRAL);
  }
  if (c.has_children) {
    if (p?.children_count === undefined) parts.push(C.FIT_NEUTRAL);
    else if (p.children_count === "0") return "exclude";
    else parts.push(C.FIT_YES);
  }
  if (c.energy_peak) {
    parts.push(p?.energy_peak ? (c.energy_peak.includes(p.energy_peak) ? C.FIT_YES : C.FIT_NO) : C.FIT_NEUTRAL);
  }
  if (parts.length === 0) return C.FIT_NEUTRAL;
  return Math.floor(parts.reduce((a, b) => a + b, 0) / parts.length);
}

const byBaseThenStable = (a: Scored, b: Scored): number =>
  b.base - a.base || b.entry.popularity - a.entry.popularity || (a.entry.id < b.entry.id ? -1 : a.entry.id > b.entry.id ? 1 : 0);

/** Selection gloutonne avec penalites de diversite. Deterministe : egalites departagees par popularite puis id. */
export function selectDiverse(candidates: Scored[], limit: number): Suggestion[] {
  const C = CONSTANTS;
  const pool = [...candidates].sort(byBaseThenStable);
  const chosen: Suggestion[] = [];
  const subCount = new Map<string, number>();
  const famCount = new Map<string, number>();
  while (chosen.length < limit && pool.length > 0) {
    let bestIdx = -1;
    let bestScore = -Infinity;
    for (let i = 0; i < pool.length; i++) {
      const s = pool[i]!;
      const adj =
        s.base -
        C.DIV_SAME_SUBTHEME * (subCount.get(`${s.entry.family}/${s.entry.subtheme}`) ?? 0) -
        C.DIV_SAME_FAMILY * (famCount.get(s.entry.family) ?? 0);
      // `pool` est deja trie par (base, popularite, id) : a score ajuste egal, le premier rencontre gagne.
      if (adj > bestScore) {
        bestScore = adj;
        bestIdx = i;
      }
    }
    const s = pool.splice(bestIdx, 1)[0]!;
    chosen.push({ id: s.entry.id, score: Math.max(0, bestScore), match: s.match });
    subCount.set(`${s.entry.family}/${s.entry.subtheme}`, (subCount.get(`${s.entry.family}/${s.entry.subtheme}`) ?? 0) + 1);
    famCount.set(s.entry.family, (famCount.get(s.entry.family) ?? 0) + 1);
  }
  return chosen;
}

export class CompletionEngine {
  readonly bank: CompletionBank;
  private readonly index: Indexed[];

  constructor(bank: CompletionBank) {
    this.bank = bank;
    this.index = bank.entries.map((entry) => {
      const terms = new Map<string, number>();
      for (const lang of ["fr", "en"] as const) {
        addTerms(terms, entry.text[lang], CONSTANTS.TERM_TEXT_WORD);
        for (const k of entry.synonyms[lang]) addTerms(terms, k, CONSTANTS.TERM_SYNONYM);
        for (const k of entry.keywords[lang]) addTerms(terms, k, CONSTANTS.TERM_KEYWORD);
      }
      return { entry, terms };
    });
  }

  /** Candidats dont la correspondance atteint MIN_MATCH, avec leur score de base (avant diversite). */
  private score(q: CompletionQuery, tokens: string[]): Scored[] {
    const C = CONSTANTS;
    const recent = new Set((q.recent_ids ?? []).slice(0, 20));
    const out: Scored[] = [];
    for (const { entry, terms } of this.index) {
      if (q.context_family !== undefined && entry.family !== q.context_family) continue;
      const fit = profileFit(entry, q.profile);
      if (fit === "exclude") continue;
      let match = 1000;
      if (tokens.length > 0) {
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
        match = Math.floor((sum * C.UNMATCHED_DEN) / (matched * C.UNMATCHED_DEN + unmatched * C.UNMATCHED_NUM));
        if (match < C.MIN_MATCH) continue;
      }
      const base = Math.floor(
        (C.W_MATCH * match + C.W_POPULARITY * entry.popularity * 10 + C.W_PROFILE * fit + C.W_RECENT * (recent.has(entry.id) ? 1000 : 0)) / 100,
      );
      out.push({ entry, match, base });
    }
    return out;
  }

  /** Complete une phrase : au plus 5 suggestions, deterministe. Requete vide sans famille de contexte : aucune suggestion. */
  complete(q: CompletionQuery): EngineResult {
    const tokens = queryTokens(q.text);
    if (tokens.length === 0 && q.context_family === undefined) {
      return { tokens, suggestions: [], topMatch: 0, ambiguousFamilies: [] };
    }
    const scored = this.score(q, tokens);
    const limit = Math.max(0, Math.min(q.limit ?? CONSTANTS.MAX_RESULTS, CONSTANTS.MAX_RESULTS));
    const suggestions = selectDiverse(scored, limit);
    const topMatch = scored.reduce((m, s) => Math.max(m, s.match), 0);
    return { tokens, suggestions, topMatch, ambiguousFamilies: tokens.length === 0 ? [] : this.ambiguity(scored, topMatch) };
  }

  /** Familles a egalite (ou presque) sur la meilleure correspondance : >= 3 familles de >= 2 entrees chacune. */
  private ambiguity(scored: Scored[], topMatch: number): string[] {
    const C = CONSTANTS;
    if (topMatch < C.LOCAL_THRESHOLD) return [];
    const perFamily = new Map<string, { n: number; sum: number }>();
    for (const s of scored) {
      if (s.match < C.LOCAL_THRESHOLD || s.match < topMatch - C.AMBIGUITY_MARGIN) continue;
      const cur = perFamily.get(s.entry.family) ?? { n: 0, sum: 0 };
      cur.n += 1;
      cur.sum += s.match;
      perFamily.set(s.entry.family, cur);
    }
    const fams = [...perFamily.entries()].filter(([, v]) => v.n >= C.AMBIGUITY_MIN_ENTRIES_PER_FAMILY);
    if (fams.length < C.AMBIGUITY_MIN_FAMILIES) return [];
    fams.sort((a, b) => b[1].sum - a[1].sum || (a[0] < b[0] ? -1 : 1));
    return fams.slice(0, C.MAX_CLARIFICATION_OPTIONS).map(([f]) => f);
  }

  /** Choix de suggestions parmi des ids deja retenus (IA selectrice, cache) : meme diversite, correspondance fixee a 1000. */
  pick(ids: string[], limit = CONSTANTS.MAX_RESULTS): Suggestion[] {
    const scored: Scored[] = [];
    ids.forEach((id, rank) => {
      const entry = this.bank.byId.get(id);
      if (!entry) return;
      // L'ordre d'entree est conserve comme priorite : le premier id vaut le plus.
      scored.push({ entry, match: 1000, base: 1000 - rank });
    });
    return selectDiverse(scored, limit);
  }
}
