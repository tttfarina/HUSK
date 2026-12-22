import { REFUSED_CALL } from "../assistant/turn.ts";
import type { CallResult, ModelCaller } from "../openrouter/client.ts";
import type { CircuitBreaker } from "./breaker.ts";
import type { Semaphore } from "./semaphore.ts";
import { QuotaTracker, type QuotaRefusal, type Reservation } from "./usage.ts";

export type GuardRefusal = QuotaRefusal | "busy" | "circuit_open";

export interface Guarded {
  call: ModelCaller;
  refusal(): GuardRefusal | null;
  /** Cout retenu (reel si rapporte, sinon suppose). */
  costUsd(): number;
  /** Nombre de requetes HTTP reellement parties. */
  requestsSent(): number;
}

/** Echec technique du fournisseur (compte pour le disjoncteur) : pas un refus de contenu. */
function isInfraFailure(r: CallResult): boolean {
  if (r.ok) return false;
  if (r.kind === "http") return r.status === undefined || r.status >= 500 || [401, 402, 403, 408, 429].includes(r.status);
  return true;
}

/**
 * Enveloppe l'appel au modele : AVANT chaque requete HTTP reelle (premiere tentative, nouvelle tentative, repli de
 * mode), le quota est reserve, le disjoncteur consulte et une place de concurrence prise. Le cout reel remplace le
 * cout suppose apres coup. Aucun appel ne part si une reservation est refusee.
 */
export function guardCalls(
  d: { quota: QuotaTracker; gate: Semaphore; breaker: CircuitBreaker; now: () => number },
  userId: string,
  base: ModelCaller,
): Guarded {
  let refusal: GuardRefusal | null = null;
  let cost = 0;
  let sent = 0;
  const call: ModelCaller = async (input) => {
    if (!d.breaker.wouldAllow(d.now())) {
      refusal ??= "circuit_open";
      return REFUSED_CALL;
    }
    const first = d.quota.reserve(userId, d.now());
    if (!first.ok) {
      refusal ??= first.reason;
      return REFUSED_CALL;
    }
    if (!(await d.gate.acquire())) {
      d.quota.refund(first.reservation);
      refusal ??= "busy";
      return REFUSED_CALL;
    }
    // L'appel d'essai (etat semi-ouvert) n'est consomme qu'une fois la place obtenue : pas d'essai orphelin.
    if (!d.breaker.allow(d.now())) {
      d.quota.refund(first.reservation);
      d.gate.release();
      refusal ??= "circuit_open";
      return REFUSED_CALL;
    }
    const extras: Reservation[] = [];
    sent += 1;
    try {
      const r = await base({
        ...input,
        beforeExtraRequest: () => {
          const more = d.quota.reserve(userId, d.now());
          if (!more.ok) {
            refusal ??= more.reason;
            return false;
          }
          extras.push(more.reservation);
          sent += 1;
          return true;
        },
      });
      cost += d.quota.settle(first.reservation, r.usage.costUsd);
      for (const e of extras) cost += d.quota.settle(e, null);
      d.breaker.record(!isInfraFailure(r), d.now());
      return r;
    } catch (e) {
      cost += d.quota.settle(first.reservation, null);
      for (const x of extras) cost += d.quota.settle(x, null);
      d.breaker.record(false, d.now());
      throw e;
    } finally {
      d.gate.release();
    }
  };
  return { call, refusal: () => refusal, costUsd: () => cost, requestsSent: () => sent };
}
