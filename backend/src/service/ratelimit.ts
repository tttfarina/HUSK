/** Limitation de debit : fenetre fixe par cle, table bornee (eviction de la cle la moins recemment utilisee). */
export class RateLimiter {
  private readonly hits = new Map<string, { windowStart: number; count: number }>();
  private readonly limit: number;
  private readonly windowMs: number;
  private readonly maxKeys: number;

  constructor(opts: { limit: number; windowMs?: number; maxKeys?: number }) {
    this.limit = opts.limit;
    this.windowMs = opts.windowMs ?? 60_000;
    this.maxKeys = opts.maxKeys ?? 50_000;
    if (!Number.isInteger(this.limit) || this.limit < 1) throw new Error("limite invalide");
  }

  /** Compte une requete. `retryAfterSeconds` : delai avant la prochaine fenetre si refus. */
  hit(key: string, now: number): { ok: true } | { ok: false; retryAfterSeconds: number } {
    let e = this.hits.get(key);
    if (!e || now - e.windowStart >= this.windowMs) e = { windowStart: now, count: 0 };
    this.hits.delete(key);
    this.hits.set(key, e);
    while (this.hits.size > this.maxKeys) this.hits.delete(this.hits.keys().next().value as string);
    if (e.count >= this.limit) return { ok: false, retryAfterSeconds: Math.max(1, Math.ceil((this.windowMs - (now - e.windowStart)) / 1000)) };
    e.count += 1;
    return { ok: true };
  }

  size(): number {
    return this.hits.size;
  }
}
