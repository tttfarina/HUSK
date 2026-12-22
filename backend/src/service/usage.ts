/** Quotas, plafond de cout et compteurs de decision (memoire ; a brancher sur une base plus tard). */

export interface QuotaConfig {
  /** Appels IA par personne et par jour (UTC). */
  maxAiCallsPerUserPerDay: number;
  /** Cout IA par personne et par jour, en USD. */
  maxCostUsdPerUserPerDay: number;
  /** Cout IA total par jour pour tout le service, en USD. */
  maxCostUsdGlobalPerDay: number;
  /** Cout compte quand le fournisseur ne le rapporte pas, en USD par appel. */
  assumedCostUsdPerCall: number;
  /** Taille maximale de la table des compteurs par personne (defaut 10 000). */
  maxTrackedUsers?: number;
  /**
   * Demandes HORS PERIMETRE par personne et par jour (UTC) au-dela desquelles l'assistant en ligne est mis en pause
   * jusqu'au lendemain (defaut 5). Voir `outOfScopeLimit`.
   */
  maxOutOfScopePerDay?: number;
}

export const DEFAULT_MAX_OUT_OF_SCOPE_PER_DAY = 5;
export const outOfScopeLimit = (c: QuotaConfig): number => c.maxOutOfScopePerDay ?? DEFAULT_MAX_OUT_OF_SCOPE_PER_DAY;

/** Valeurs de depart a calibrer apres l'evaluation reelle (voir README). */
export const DEFAULT_QUOTA: QuotaConfig = {
  maxAiCallsPerUserPerDay: 20,
  maxCostUsdPerUserPerDay: 0.02,
  maxCostUsdGlobalPerDay: 5,
  assumedCostUsdPerCall: 0.0005,
};

const dayKey = (now: number): string => new Date(now).toISOString().slice(0, 10);

/** Nombre maximal de personnes suivies en memoire (au-dela : eviction de la moins recemment active). */
export const DEFAULT_MAX_TRACKED_USERS = 10_000;

export type QuotaRefusal = "user_calls" | "user_cost" | "global_cost";

/** Reservation d'un appel HTTP : prise AVANT l'appel, ajustee (settle) ou rendue (refund) apres. */
export interface Reservation {
  readonly userId: string;
  readonly day: string;
  readonly reservedCostUsd: number;
  done: boolean;
}

type MaybePromise<T> = T | Promise<T>;

/**
 * Contrat commun des quotas : `QuotaTracker` (memoire, synchrone : dev et tests) et `PostgresUsageStore` (production,
 * asynchrone). Les appelants font toujours `await`. La reservation est atomique : verification des plafonds ET
 * increment sans point de concurrence entre les deux. Un `Reservation` ne se regle (settle) ou ne se rend (refund)
 * qu'une fois : les appels suivants sont sans effet.
 */
export interface QuotaStore {
  readonly config: QuotaConfig;
  reserve(userId: string, now: number): MaybePromise<{ ok: true; reservation: Reservation } | { ok: false; reason: QuotaRefusal }>;
  /** Remplace le cout suppose par le cout reel (null : le suppose reste). Retourne le cout retenu (USD). */
  settle(r: Reservation, costUsd: number | null): MaybePromise<number>;
  refund(r: Reservation): MaybePromise<void>;
  remainingCalls(userId: string, now: number): MaybePromise<number>;
  /** Demandes hors perimetre deja comptees aujourd'hui (UTC) pour cette personne. Lecture seule. */
  outOfScopeCount(userId: string, now: number): MaybePromise<number>;
  /** Compte une demande hors perimetre (apres la reponse) ; retourne le total du jour. Un seul increment par appel. */
  recordOutOfScope(userId: string, now: number): MaybePromise<number>;
  /** Cout global du jour (USD), informatif. */
  globalCost(now?: number): MaybePromise<number>;
}

export class QuotaTracker implements QuotaStore {
  private day = "";
  /** Ordre d'insertion de Map = ordre d'activite (la plus ancienne en premier) : eviction LRU. */
  private readonly perUser = new Map<string, { calls: number; costUsd: number; outOfScope: number }>();
  private globalCostUsd = 0;
  readonly config: QuotaConfig;
  private readonly maxUsers: number;

  constructor(config: QuotaConfig = DEFAULT_QUOTA) {
    this.config = config;
    this.maxUsers = config.maxTrackedUsers ?? DEFAULT_MAX_TRACKED_USERS;
    if (!Number.isInteger(this.maxUsers) || this.maxUsers < 1) throw new Error("maxTrackedUsers invalide");
  }

  private roll(now: number): void {
    const d = dayKey(now);
    if (d !== this.day) {
      this.day = d;
      this.perUser.clear();
      this.globalCostUsd = 0;
    }
  }

  private touch(userId: string): { calls: number; costUsd: number; outOfScope: number } {
    const u = this.perUser.get(userId) ?? { calls: 0, costUsd: 0, outOfScope: 0 };
    this.perUser.delete(userId);
    this.perUser.set(userId, u);
    while (this.perUser.size > this.maxUsers) this.perUser.delete(this.perUser.keys().next().value as string);
    return u;
  }

  /** Nombre de personnes actuellement suivies (borne par maxTrackedUsers). */
  trackedUsers(): number {
    return this.perUser.size;
  }

  /**
   * Reserve un appel : verifie les plafonds PUIS incremente, sans point d'attente entre les deux (atomique en
   * JavaScript monothread). Le cout suppose est reserve ; `settle` l'ajuste, `refund` le rend.
   */
  reserve(userId: string, now: number): { ok: true; reservation: Reservation } | { ok: false; reason: QuotaRefusal } {
    this.roll(now);
    const c = this.config;
    const current = this.perUser.get(userId) ?? { calls: 0, costUsd: 0, outOfScope: 0 };
    if (current.calls >= c.maxAiCallsPerUserPerDay) return { ok: false, reason: "user_calls" };
    if (current.costUsd + c.assumedCostUsdPerCall > c.maxCostUsdPerUserPerDay) return { ok: false, reason: "user_cost" };
    if (this.globalCostUsd + c.assumedCostUsdPerCall > c.maxCostUsdGlobalPerDay) return { ok: false, reason: "global_cost" };
    const u = this.touch(userId);
    u.calls += 1;
    u.costUsd += c.assumedCostUsdPerCall;
    this.globalCostUsd += c.assumedCostUsdPerCall;
    return { ok: true, reservation: { userId, day: this.day, reservedCostUsd: c.assumedCostUsdPerCall, done: false } };
  }

  /** Remplace le cout suppose par le cout rapporte (null : le cout suppose reste). Retourne le cout retenu. */
  settle(r: Reservation, costUsd: number | null): number {
    const cost = costUsd ?? r.reservedCostUsd;
    if (r.done) return cost;
    r.done = true;
    if (r.day !== this.day) return cost; // la journee a change : les compteurs ont ete remis a zero.
    const u = this.perUser.get(r.userId);
    if (u) u.costUsd = Math.max(0, u.costUsd + cost - r.reservedCostUsd);
    this.globalCostUsd = Math.max(0, this.globalCostUsd + cost - r.reservedCostUsd);
    return cost;
  }

  /** Rend une reservation dont l'appel n'a finalement pas eu lieu. */
  refund(r: Reservation): void {
    if (r.done) return;
    r.done = true;
    if (r.day !== this.day) return;
    const u = this.perUser.get(r.userId);
    if (u) {
      u.calls = Math.max(0, u.calls - 1);
      u.costUsd = Math.max(0, u.costUsd - r.reservedCostUsd);
    }
    this.globalCostUsd = Math.max(0, this.globalCostUsd - r.reservedCostUsd);
  }

  /** Appels restants aujourd'hui pour cette personne (informatif). */
  remainingCalls(userId: string, now: number): number {
    this.roll(now);
    return Math.max(0, this.config.maxAiCallsPerUserPerDay - (this.perUser.get(userId)?.calls ?? 0));
  }

  outOfScopeCount(userId: string, now: number): number {
    this.roll(now);
    return this.perUser.get(userId)?.outOfScope ?? 0;
  }

  recordOutOfScope(userId: string, now: number): number {
    this.roll(now);
    const u = this.touch(userId);
    u.outOfScope += 1;
    return u.outOfScope;
  }

  globalCost(): number {
    return this.globalCostUsd;
  }
}

export type DecisionKind = "local" | "refinement" | "clarification" | "cache" | "ai" | "fallback" | "invalid";

export class DecisionStats {
  readonly counts: Record<DecisionKind, number> = { local: 0, refinement: 0, clarification: 0, cache: 0, ai: 0, fallback: 0, invalid: 0 };
  aiCostUsd = 0;

  count(kind: DecisionKind): void {
    this.counts[kind] += 1;
  }

  /** Demandes valides (hors refus d'entree). */
  total(): number {
    const c = this.counts;
    return c.local + c.refinement + c.clarification + c.cache + c.ai + c.fallback;
  }

  /** Part resolue sans nouvel appel a l'IA (local, affinage, clarification, cache) parmi les demandes valides. */
  shareWithoutAi(): number {
    const t = this.total();
    const c = this.counts;
    return t === 0 ? 1 : (c.local + c.refinement + c.clarification + c.cache) / t;
  }

  /** Part des demandes ayant entraine un appel IA reel. */
  aiShare(): number {
    const t = this.total();
    return t === 0 ? 0 : this.counts.ai / t;
  }
}
