import { StorageError } from "./rpc.ts";

/** Suppression d'un compte. Les tables rattachees (consentements, compteurs) partent avec lui (ON DELETE CASCADE). */
export interface AccountStore {
  /** Idempotent : un compte deja supprime n'est pas une erreur. Leve StorageError si la suppression n'est pas certaine. */
  remove(userId: string): Promise<void>;
}

export interface SupabaseAccountOptions {
  url: string;
  /** Cle de service (secret serveur), jamais journalisee ni renvoyee. */
  serviceKey: string;
  fetchImpl?: typeof fetch;
  timeoutMs?: number;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const JWT_LIKE = /^eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/;

/** `DELETE /auth/v1/admin/users/<id>` de Supabase Auth. L'identifiant vient d'un jeton verifie, et sa forme est revue ici. */
export function createSupabaseAccounts(o: SupabaseAccountOptions): AccountStore {
  const base = o.url.replace(/\/+$/, "");
  const fetchImpl = o.fetchImpl ?? fetch;
  const headers: Record<string, string> = { apikey: o.serviceKey, "content-type": "application/json" };
  if (JWT_LIKE.test(o.serviceKey)) headers.authorization = `Bearer ${o.serviceKey}`;
  return {
    async remove(userId) {
      if (!UUID.test(userId)) throw new StorageError("account_remove");
      let res: Response;
      try {
        res = await fetchImpl(`${base}/auth/v1/admin/users/${userId}`, {
          method: "DELETE",
          headers,
          body: JSON.stringify({ should_soft_delete: false }),
          redirect: "error",
          signal: AbortSignal.timeout(o.timeoutMs ?? 8000),
        });
      } catch {
        throw new StorageError("account_remove");
      }
      await res.body?.cancel().catch(() => {});
      if (!res.ok && res.status !== 404) throw new StorageError("account_remove", res.status);
    },
  };
}
