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
}

/** Valeurs de depart a calibrer apres l'evaluation reelle (voir README). */
export const DEFAULT_QUOTA: QuotaConfig = {
  maxAiCallsPerUserPerDay: 20,
  maxCostUsdPerUserPerDay: 0.02,
  maxCostUsdGlobalPerDay: 5,
  assumedCostUsdPerCall: 0.0005,
};

const dayKey = (now: number): string => new Date(now).toISOString().slice(0, 10);

export class QuotaTracker {
  private day = "";
  private readonly perUser = new Map<string, { calls: number; costUsd: number }>();
  private globalCostUsd = 0;
  readonly config: QuotaConfig;

  constructor(config: QuotaConfig = DEFAULT_QUOTA) {
    this.config = config;
  }

  private roll(now: number): void {
    const d = dayKey(now);
    if (d !== this.day) {
      this.day = d;
      this.perUser.clear();
      this.globalCostUsd = 0;
    }
  }

  /** `null` si un appel est permis, sinon la raison du refus. */
  check(userId: string, now: number): "user_calls" | "user_cost" | "global_cost" | null {
    this.roll(now);
    const u = this.perUser.get(userId) ?? { calls: 0, costUsd: 0 };
    const c = this.config;
    if (u.calls >= c.maxAiCallsPerUserPerDay) return "user_calls";
    if (u.costUsd + c.assumedCostUsdPerCall > c.maxCostUsdPerUserPerDay) return "user_cost";
    if (this.globalCostUsd + c.assumedCostUsdPerCall > c.maxCostUsdGlobalPerDay) return "global_cost";
    return null;
  }

  record(userId: string, costUsd: number | null, now: number): number {
    this.roll(now);
    const cost = costUsd ?? this.config.assumedCostUsdPerCall;
    const u = this.perUser.get(userId) ?? { calls: 0, costUsd: 0 };
    u.calls += 1;
    u.costUsd += cost;
    this.perUser.set(userId, u);
    this.globalCostUsd += cost;
    return cost;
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
