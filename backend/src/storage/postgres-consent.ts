import { CONSENT_KEYS, type ConsentKey, type ConsentState, type ConsentStore } from "../http/consent.ts";
import { StorageError, type Rpc } from "./rpc.ts";

export const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Consentements dans Postgres (tables `consents`, fonctions `consents_get` / `consents_set`). */
export class PostgresConsentStore implements ConsentStore {
  private readonly rpc: Rpc;
  constructor(rpc: Rpc) {
    this.rpc = rpc;
  }

  async get(userId: string): Promise<ConsentState> {
    assertUuid(userId, "consents_get");
    const raw = await this.rpc.call("consents_get", { p_user: userId }, { idempotent: true });
    return parseState(raw, "consents_get");
  }

  async update(userId: string, patch: Partial<Record<ConsentKey, boolean>>, policyVersion: string, nowIso: string): Promise<ConsentState> {
    assertUuid(userId, "consents_set");
    const kinds: string[] = [];
    const granted: boolean[] = [];
    for (const k of CONSENT_KEYS) {
      const v = patch[k];
      if (v !== undefined) {
        kinds.push(k);
        granted.push(v);
      }
    }
    // Patch vide : rien a ecrire (comme la version memoire, qui renvoie l'etat courant).
    if (kinds.length === 0) return this.get(userId);
    const ts = new Date(nowIso);
    if (Number.isNaN(ts.getTime())) throw new StorageError("consents_set");
    const raw = await this.rpc.call("consents_set", {
      p_user: userId,
      p_kinds: kinds,
      p_granted: granted,
      p_policy: policyVersion,
      p_now: ts.toISOString(),
    });
    return parseState(raw, "consents_set");
  }
}

export function assertUuid(id: string, fn: string): void {
  if (!UUID.test(id)) throw new StorageError(fn);
}

/** Valide la reponse de la base (jamais crue sur parole) et la convertit en ConsentState. */
function parseState(raw: unknown, fn: string): ConsentState {
  if (!Array.isArray(raw)) throw new StorageError(fn);
  const out: ConsentState = {};
  for (const row of raw) {
    const r = row as { kind?: unknown; granted?: unknown; updated_at?: unknown; policy_version?: unknown } | null;
    if (!r || typeof r.kind !== "string" || typeof r.granted !== "boolean" || typeof r.updated_at !== "string" || typeof r.policy_version !== "string") {
      throw new StorageError(fn);
    }
    if (!(CONSENT_KEYS as readonly string[]).includes(r.kind)) continue; // type inconnu : ignore
    const t = new Date(r.updated_at);
    if (Number.isNaN(t.getTime())) throw new StorageError(fn);
    out[r.kind as ConsentKey] = { granted: r.granted, updated_at: t.toISOString(), policy_version: r.policy_version };
  }
  return out;
}
