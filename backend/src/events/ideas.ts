import { AGE_BANDS, BUDGETS, IDEA_CATEGORIES, RELATIONS, type Idea, type IdeaBank } from "../contract/events.ts";
import { EventInputError } from "./dates.ts";

/**
 * Selection d'idees par filtres fermes (relation, tranche d'age, tranche de budget), deterministe, entiers
 * uniquement. Aucune donnee personnelle : jamais de prenom ni de texte libre.
 */
export const IDEA_CONSTANTS = {
  /** Score de base = popularite × 10 (millieme). */
  POPULARITY_MULTIPLIER: 10,
  /** Bonus quand l'idee cite expressement l'evenement. */
  EVENT_BONUS: 300,
  /** Bonus par etiquette demandee que l'idee porte. */
  TAG_BONUS: 100,
  DEFAULT_LIMIT: 6,
  MAX_LIMIT: 12,
  MAX_EXCLUDED: 100,
} as const;

export interface IdeaQuery {
  relation?: (typeof RELATIONS)[number];
  age_band?: (typeof AGE_BANDS)[number];
  budget?: (typeof BUDGETS)[number];
  category?: (typeof IDEA_CATEGORIES)[number];
  /** Id d'un type d'evenement : exclut les idees reservees a d'autres evenements, favorise celles qui le citent. */
  event_type_id?: string;
  tags?: string[];
  /** Idees deja vues (« Autres idees »). */
  exclude_ids?: string[];
  limit?: number;
}

export interface IdeaPick {
  id: string;
  /** Score (millieme) : popularite, bonus d'evenement et d'etiquettes. */
  score: number;
  /**
   * 0 = tous les filtres respectes ; 1 = tranche d'age relachee ; 2 = age et budget relaches ;
   * 3 = age, budget et relation relaches (categorie et evenement toujours respectes).
   */
  level: 0 | 1 | 2 | 3;
}

function checkQuery(q: IdeaQuery): void {
  const bad = (): never => {
    throw new EventInputError("bad_idea_query");
  };
  if (q.relation !== undefined && !(RELATIONS as readonly string[]).includes(q.relation)) bad();
  if (q.age_band !== undefined && !(AGE_BANDS as readonly string[]).includes(q.age_band)) bad();
  if (q.budget !== undefined && !(BUDGETS as readonly string[]).includes(q.budget)) bad();
  if (q.category !== undefined && !(IDEA_CATEGORIES as readonly string[]).includes(q.category)) bad();
  if (q.limit !== undefined && (!Number.isInteger(q.limit) || q.limit < 0)) bad();
  if ((q.exclude_ids?.length ?? 0) > IDEA_CONSTANTS.MAX_EXCLUDED) bad();
}

/** Idees filtrees puis triees par (niveau, score decroissant, id croissant). Au plus `limit` (6 par defaut, 12 au plus). */
export function selectIdeas(bank: IdeaBank, q: IdeaQuery): IdeaPick[] {
  checkQuery(q);
  const C = IDEA_CONSTANTS;
  const limit = Math.min(q.limit ?? C.DEFAULT_LIMIT, C.MAX_LIMIT);
  const excluded = new Set(q.exclude_ids ?? []);
  const tags = new Set(q.tags ?? []);
  const picked = new Map<string, IdeaPick>();

  const base = (i: Idea): boolean =>
    !excluded.has(i.id) &&
    (q.category === undefined || i.category === q.category) &&
    (q.event_type_id === undefined || i.event_type_ids.length === 0 || i.event_type_ids.includes(q.event_type_id));
  const score = (i: Idea): number =>
    i.popularity * C.POPULARITY_MULTIPLIER +
    (q.event_type_id !== undefined && i.event_type_ids.includes(q.event_type_id) ? C.EVENT_BONUS : 0) +
    C.TAG_BONUS * i.tags.filter((t) => tags.has(t)).length;
  const rel = (i: Idea): boolean => q.relation === undefined || i.relations.includes(q.relation);
  const age = (i: Idea): boolean => q.age_band === undefined || i.age_bands.includes(q.age_band);
  const bud = (i: Idea): boolean => q.budget === undefined || i.budgets.includes(q.budget);
  const levels: ((i: Idea) => boolean)[] = [
    (i) => rel(i) && age(i) && bud(i),
    (i) => rel(i) && bud(i),
    (i) => rel(i),
    () => true,
  ];
  const order = (a: IdeaPick, b: IdeaPick): number => b.score - a.score || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0);

  const out: IdeaPick[] = [];
  for (let level = 0; level < levels.length && out.length < limit; level++) {
    const tier: IdeaPick[] = [];
    for (const i of bank.ideas) {
      if (picked.has(i.id) || !base(i) || !levels[level]!(i)) continue;
      tier.push({ id: i.id, score: score(i), level: level as IdeaPick["level"] });
    }
    tier.sort(order);
    for (const p of tier) {
      if (out.length >= limit) break;
      picked.set(p.id, p);
      out.push(p);
    }
  }
  return out;
}
