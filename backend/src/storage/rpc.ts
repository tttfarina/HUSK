/**
 * Acces Postgres par l'API REST de Supabase (PostgREST) : chaque operation est une fonction SQL appelee par
 * `POST <url>/rest/v1/rpc/<fonction>` avec un corps JSON d'arguments. Choix : aucune dependance (juste `fetch`),
 * portable Deno / Edge / Node, pas de connexion TCP a gerer dans une fonction sans etat, et AUCUNE construction de SQL
 * cote code : les arguments sont des parametres types de fonctions (pas d'injection possible).
 *
 * La cle de service ne sert qu'ici, dans des en-tetes ; elle n'est ni journalisee, ni renvoyee, ni placee dans une
 * erreur (StorageError ne porte que le nom de la fonction et un code de statut).
 */

export type RpcArgs = Record<string, unknown>;

export interface Rpc {
  /** Appelle une fonction SQL et retourne son resultat JSON. Leve StorageError en cas d'echec. */
  call(fn: string, args: RpcArgs, opts?: { idempotent?: boolean }): Promise<unknown>;
}

/** Echec du stockage. Message technique court : jamais de corps de reponse, de cle, d'URL ni de valeur d'argument. */
export class StorageError extends Error {
  readonly fn: string;
  readonly status: number | undefined;
  constructor(fn: string, status?: number) {
    super(`storage_error:${fn}${status !== undefined ? `:${status}` : ""}`);
    this.name = "StorageError";
    this.fn = fn;
    this.status = status;
  }
}

export interface RestRpcOptions {
  /** URL du projet, ex. https://<ref>.supabase.co (sans chemin). */
  url: string;
  /** Cle de service (secret serveur). */
  serviceKey: string;
  fetchImpl?: typeof fetch;
  timeoutMs?: number;
  /** Reponse lue au plus a cette taille (defaut 64 Ko). */
  maxResponseBytes?: number;
}

const FN_NAME = /^[a-z][a-z0-9_]{0,62}$/;
const JWT_LIKE = /^eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/;

export function createRestRpc(o: RestRpcOptions): Rpc {
  const base = o.url.replace(/\/+$/, "");
  const fetchImpl = o.fetchImpl ?? fetch;
  const timeoutMs = o.timeoutMs ?? 4000;
  const maxBytes = o.maxResponseBytes ?? 64 * 1024;
  // `apikey` toujours ; `Authorization: Bearer` seulement pour une cle de service au format JWT (anciennes cles).
  // Les nouvelles cles secretes (sb_secret_...) ne sont pas des JWT et vont uniquement dans `apikey`.
  const auth: Record<string, string> = { apikey: o.serviceKey };
  if (JWT_LIKE.test(o.serviceKey)) auth.authorization = `Bearer ${o.serviceKey}`;

  async function once(fn: string, args: RpcArgs): Promise<unknown> {
    let res: Response;
    try {
      res = await fetchImpl(`${base}/rest/v1/rpc/${fn}`, {
        method: "POST",
        headers: { ...auth, "content-type": "application/json", accept: "application/json" },
        body: JSON.stringify(args),
        redirect: "error",
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch {
      throw new StorageError(fn);
    }
    if (!res.ok) {
      await res.body?.cancel().catch(() => {});
      throw new StorageError(fn, res.status);
    }
    // Lecture plafonnee : une reponse anormalement grosse est refusee.
    const reader = res.body?.getReader();
    if (!reader) throw new StorageError(fn, res.status);
    const chunks: Uint8Array[] = [];
    let total = 0;
    for (;;) {
      let chunk: ReadableStreamReadResult<Uint8Array>;
      try {
        chunk = await reader.read();
      } catch {
        throw new StorageError(fn, res.status);
      }
      const { done, value } = chunk;
      if (done) break;
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel().catch(() => {});
        throw new StorageError(fn, res.status);
      }
      chunks.push(value);
    }
    const merged = new Uint8Array(total);
    let off = 0;
    for (const c of chunks) {
      merged.set(c, off);
      off += c.byteLength;
    }
    const text = new TextDecoder().decode(merged);
    if (text === "") return null; // fonction `returns void`
    try {
      return JSON.parse(text);
    } catch {
      throw new StorageError(fn, res.status);
    }
  }

  return {
    async call(fn, args, opts) {
      if (!FN_NAME.test(fn)) throw new StorageError("invalid_function_name");
      try {
        return await once(fn, args);
      } catch (e) {
        // Une seule nouvelle tentative, et seulement pour une LECTURE (idempotente) apres une panne reseau / 5xx.
        // Jamais pour une ecriture : rejouer une reservation ou un reglement fausserait les compteurs.
        const retryable = e instanceof StorageError && (e.status === undefined || e.status >= 500);
        if (opts?.idempotent && retryable) return once(fn, args);
        throw e;
      }
    },
  };
}
