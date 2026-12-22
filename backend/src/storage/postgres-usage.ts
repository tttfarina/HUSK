import type { QuotaConfig, QuotaRefusal, QuotaStore, Reservation } from "../service/usage.ts";
import { assertUuid } from "./postgres-consent.ts";
import { StorageError, type Rpc } from "./rpc.ts";

/** 1 USD = 1 000 000 micro-USD : les compteurs SQL sont des entiers (pas de flottant). */
export const toMicro = (usd: number): number => Math.round(usd * 1_000_000);
const MAX_MICRO = 1_000_000_000_000; // 1 000 000 USD : plafond de securite d'un seul reglement.

const dayKey = (now: number): string => new Date(now).toISOString().slice(0, 10);
const REASONS: readonly QuotaRefusal[] = ["user_calls", "user_cost", "global_cost"];

/**
 * Quotas dans Postgres : memes regles que `QuotaTracker`, mais l'etat est en base (fonction sans etat), et la
 * reservation est atomique cote SQL (`quota_reserve` : verrou du compteur global, verification des plafonds, increments,
 * dans une transaction). Idempotence : un `Reservation` ne se regle ou ne se rend qu'UNE fois (`done`), et les
 * ecritures ne sont jamais rejouees automatiquement par le client HTTP.
 * Si la fonction s'arrete entre la reservation et le reglement, le cout SUPPOSE reste compte : l'erreur va dans le
 * sens de la prudence (jamais de depassement), jamais dans celui d'un credit gratuit.
 */
export class PostgresUsageStore implements QuotaStore {
  readonly config: QuotaConfig;
  private readonly rpc: Rpc;
  private readonly now: () => number;

  constructor(rpc: Rpc, config: QuotaConfig, now: () => number = Date.now) {
    this.rpc = rpc;
    this.config = config;
    this.now = now;
  }

  async reserve(userId: string, now: number): Promise<{ ok: true; reservation: Reservation } | { ok: false; reason: QuotaRefusal }> {
    assertUuid(userId, "quota_reserve");
    const c = this.config;
    const day = dayKey(now);
    const cost = toMicro(c.assumedCostUsdPerCall);
    const raw = (await this.rpc.call("quota_reserve", {
      p_user: userId,
      p_day: day,
      p_cost: cost,
      p_max_calls: c.maxAiCallsPerUserPerDay,
      p_max_user_cost: toMicro(c.maxCostUsdPerUserPerDay),
      p_max_global_cost: toMicro(c.maxCostUsdGlobalPerDay),
    })) as { ok?: unknown; reason?: unknown } | null;
    if (!raw || typeof raw.ok !== "boolean") throw new StorageError("quota_reserve");
    if (raw.ok) return { ok: true, reservation: { userId, day, reservedCostUsd: c.assumedCostUsdPerCall, done: false } };
    if (typeof raw.reason !== "string" || !(REASONS as readonly string[]).includes(raw.reason)) throw new StorageError("quota_reserve");
    return { ok: false, reason: raw.reason as QuotaRefusal };
  }

  async settle(r: Reservation, costUsd: number | null): Promise<number> {
    const cost = costUsd !== null && Number.isFinite(costUsd) && costUsd >= 0 ? costUsd : r.reservedCostUsd;
    if (r.done) return cost;
    r.done = true; // marque AVANT l'appel : un second reglement (ou un rejeu) ne compte jamais deux fois.
    const reserved = toMicro(r.reservedCostUsd);
    const actual = Math.min(toMicro(cost), MAX_MICRO);
    if (actual === reserved) return cost; // rien a ajuster : aucun aller-retour
    await this.rpc.call("quota_settle", { p_user: r.userId, p_day: r.day, p_reserved: reserved, p_actual: actual });
    return cost;
  }

  async refund(r: Reservation): Promise<void> {
    if (r.done) return;
    r.done = true;
    await this.rpc.call("quota_refund", { p_user: r.userId, p_day: r.day, p_reserved: toMicro(r.reservedCostUsd) });
  }

  async remainingCalls(userId: string, now: number): Promise<number> {
    assertUuid(userId, "quota_calls_used");
    const used = await this.rpc.call("quota_calls_used", { p_user: userId, p_day: dayKey(now) }, { idempotent: true });
    if (typeof used !== "number" || !Number.isFinite(used)) throw new StorageError("quota_calls_used");
    return Math.max(0, this.config.maxAiCallsPerUserPerDay - used);
  }

  async outOfScopeCount(userId: string, now: number): Promise<number> {
    assertUuid(userId, "quota_oos_count");
    const n = await this.rpc.call("quota_oos_count", { p_user: userId, p_day: dayKey(now) }, { idempotent: true });
    if (typeof n !== "number" || !Number.isInteger(n) || n < 0) throw new StorageError("quota_oos_count");
    return n;
  }

  /** Increment atomique cote SQL (upsert), jamais rejoue automatiquement (ecriture). */
  async recordOutOfScope(userId: string, now: number): Promise<number> {
    assertUuid(userId, "quota_oos_record");
    const n = await this.rpc.call("quota_oos_record", { p_user: userId, p_day: dayKey(now) });
    if (typeof n !== "number" || !Number.isInteger(n) || n < 1) throw new StorageError("quota_oos_record");
    return n;
  }

  /** Cout global du jour (USD), informatif. */
  async globalCost(now: number = this.now()): Promise<number> {
    const micro = await this.rpc.call("quota_global_cost", { p_day: dayKey(now) }, { idempotent: true });
    if (typeof micro !== "number" || !Number.isFinite(micro)) throw new StorageError("quota_global_cost");
    return micro / 1_000_000;
  }
}
