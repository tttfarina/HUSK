import { REFUSED_CALL } from "../assistant/turn.ts";
import type { CallResult, ModelCaller } from "../openrouter/client.ts";
import type { CircuitBreaker } from "./breaker.ts";
import type { Semaphore } from "./semaphore.ts";
import type { QuotaRefusal, QuotaStore, Reservation } from "./usage.ts";

/** `storage` : le stockage des quotas est indisponible (on refuse l'appel plutot que de depenser sans compter). */
export type GuardRefusal = QuotaRefusal | "busy" | "circuit_open" | "storage";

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
  d: { quota: QuotaStore; gate: Semaphore; breaker: CircuitBreaker; now: () => number },
  userId: string,
  base: ModelCaller,
): Guarded {
  let refusal: GuardRefusal | null = null;
  let cost = 0;
  let sent = 0;
  // Reservation : une panne du stockage refuse l'appel (jamais de depense non comptee).
  const reserve = async (): Promise<{ ok: true; reservation: Reservation } | { ok: false; reason: GuardRefusal }> => {
    try {
      return await d.quota.reserve(userId, d.now());
    } catch {
      return { ok: false, reason: "storage" };
    }
  };
  // Remboursement et reglement : au mieux. En cas de panne, le cout SUPPOSE reste compte (erreur prudente) et la
  // reponse deja obtenue n'est pas perdue.
  const refund = async (r: Reservation): Promise<void> => {
    try {
      await d.quota.refund(r);
    } catch {
      /* cout suppose conserve */
    }
  };
  const settle = async (r: Reservation, actual: number | null): Promise<number> => {
    try {
      return await d.quota.settle(r, actual);
    } catch {
      return actual ?? r.reservedCostUsd;
    }
  };
  const call: ModelCaller = async (input) => {
    if (!d.breaker.wouldAllow(d.now())) {
      refusal ??= "circuit_open";
      return REFUSED_CALL;
    }
    const first = await reserve();
    if (!first.ok) {
      refusal ??= first.reason;
      return REFUSED_CALL;
    }
    if (!(await d.gate.acquire())) {
      await refund(first.reservation);
      refusal ??= "busy";
      return REFUSED_CALL;
    }
    // L'appel d'essai (etat semi-ouvert) n'est consomme qu'une fois la place obtenue : pas d'essai orphelin.
    if (!d.breaker.allow(d.now())) {
      await refund(first.reservation);
      d.gate.release();
      refusal ??= "circuit_open";
      return REFUSED_CALL;
    }
    const extras: Reservation[] = [];
    sent += 1;
    try {
      const r = await base({
        ...input,
        beforeExtraRequest: async () => {
          const more = await reserve();
          if (!more.ok) {
            refusal ??= more.reason;
            return false;
          }
          extras.push(more.reservation);
          sent += 1;
          return true;
        },
      });
      cost += await settle(first.reservation, r.usage.costUsd);
      for (const e of extras) cost += await settle(e, null);
      d.breaker.record(!isInfraFailure(r), d.now());
      return r;
    } catch (e) {
      cost += await settle(first.reservation, null);
      for (const x of extras) cost += await settle(x, null);
      d.breaker.record(false, d.now());
      throw e;
    } finally {
      d.gate.release();
    }
  };
  return { call, refusal: () => refusal, costUsd: () => cost, requestsSent: () => sent };
}
