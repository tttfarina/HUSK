import { createHash } from "node:crypto";

/**
 * Stockage de cache remplacable (memoire ici ; table Supabase plus tard). Asynchrone pour ne pas
 * imposer le mode de stockage. Les valeurs sont des identifiants de banque, jamais du texte utilisateur.
 */
export interface CacheStore<V> {
  get(key: string, now: number): Promise<V | undefined>;
  set(key: string, value: V, ttlMs: number, now: number): Promise<void>;
  size(): number;
}

/** Cache en memoire : duree de vie (TTL) et taille bornees, eviction du moins recemment utilise. */
export class MemoryCache<V> implements CacheStore<V> {
  private readonly map = new Map<string, { value: V; expiresAt: number }>();
  private readonly maxEntries: number;

  constructor(opts: { maxEntries: number }) {
    if (!Number.isInteger(opts.maxEntries) || opts.maxEntries < 1) throw new Error("maxEntries invalide");
    this.maxEntries = opts.maxEntries;
  }

  async get(key: string, now: number): Promise<V | undefined> {
    const hit = this.map.get(key);
    if (!hit) return undefined;
    if (hit.expiresAt <= now) {
      this.map.delete(key);
      return undefined;
    }
    // Reinsertion : l'ordre d'insertion de Map sert d'ordre d'usage.
    this.map.delete(key);
    this.map.set(key, hit);
    return hit.value;
  }

  async set(key: string, value: V, ttlMs: number, now: number): Promise<void> {
    this.map.delete(key);
    this.map.set(key, { value, expiresAt: now + ttlMs });
    while (this.map.size > this.maxEntries) {
      const oldest = this.map.keys().next().value as string;
      this.map.delete(oldest);
    }
  }

  size(): number {
    return this.map.size;
  }
}

/**
 * Cle de cache : SHA-256 de la phrase normalisee (mots significatifs tries et dedoublonnes) et de la famille
 * de contexte. Le texte d'origine n'est ni conserve ni reconstructible ; aucun identifiant de personne n'entre dans la cle.
 */
export function cacheKey(tokens: string[], contextFamily: string | undefined, version: number): string {
  const normalized = [...new Set(tokens)].sort().join(" ");
  return createHash("sha256").update(`v${version}\n${contextFamily ?? ""}\n${normalized}`).digest("hex");
}
