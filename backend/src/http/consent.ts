export const CONSENT_KEYS = ["server_sync", "ai_text_processing", "ai_profile_personalization"] as const;
export type ConsentKey = (typeof CONSENT_KEYS)[number];

export interface ConsentRecord {
  granted: boolean;
  /** Horodatage serveur (preuve) ; jamais fourni par le client. */
  updated_at: string;
  /** Version de la politique de confidentialite presentee au moment du choix. */
  policy_version: string;
}
export type ConsentState = Partial<Record<ConsentKey, ConsentRecord>>;

/** Stockage des consentements. En production : table Supabase (voir README) ; la memoire sert aux tests et au dev. */
export interface ConsentStore {
  get(userId: string): Promise<ConsentState>;
  update(userId: string, patch: Partial<Record<ConsentKey, boolean>>, policyVersion: string, nowIso: string): Promise<ConsentState>;
}

/** Table bornee : l'eviction est sans danger (consentement perdu = la personne doit le redonner). */
export class MemoryConsentStore implements ConsentStore {
  private readonly map = new Map<string, ConsentState>();
  private readonly max: number;
  constructor(max = 50_000) {
    this.max = max;
  }
  async get(userId: string): Promise<ConsentState> {
    const s = this.map.get(userId);
    return s ? { ...s } : {};
  }
  async update(userId: string, patch: Partial<Record<ConsentKey, boolean>>, policyVersion: string, nowIso: string): Promise<ConsentState> {
    const cur = this.map.get(userId) ?? {};
    for (const k of CONSENT_KEYS) {
      const v = patch[k];
      if (v !== undefined) cur[k] = { granted: v, updated_at: nowIso, policy_version: policyVersion };
    }
    this.map.delete(userId);
    this.map.set(userId, cur);
    while (this.map.size > this.max) this.map.delete(this.map.keys().next().value as string);
    return { ...cur };
  }
}
