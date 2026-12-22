/**
 * Disjoncteur du fournisseur d'IA : si une part importante des derniers appels echoue pour une raison technique
 * (delai, reseau, HTTP 5xx/401/402/403/429), les appels sont suspendus pour une courte periode, puis un seul appel
 * d'essai est autorise. Evite de payer et d'attendre un fournisseur en panne (ou une cle epuisee).
 */
export interface BreakerConfig {
  /** Nombre d'appels recents observes (fenetre glissante). */
  window: number;
  /** Echecs dans la fenetre qui ouvrent le disjoncteur. */
  failureThreshold: number;
  /** Duree d'ouverture avant l'appel d'essai. */
  cooldownMs: number;
}
export const DEFAULT_BREAKER: BreakerConfig = { window: 10, failureThreshold: 5, cooldownMs: 30_000 };

export class CircuitBreaker {
  private readonly cfg: BreakerConfig;
  private outcomes: boolean[] = []; // true = succes
  private openedAt: number | null = null;
  private probing = false;

  constructor(cfg: BreakerConfig = DEFAULT_BREAKER) {
    if (cfg.window < 1 || cfg.failureThreshold < 1 || cfg.failureThreshold > cfg.window || cfg.cooldownMs < 0) throw new Error("disjoncteur invalide");
    this.cfg = cfg;
  }

  /** Autorise un appel ? En etat ouvert, un seul appel d'essai passe une fois le delai ecoule. */
  allow(now: number): boolean {
    if (this.openedAt === null) return true;
    if (now - this.openedAt < this.cfg.cooldownMs) return false;
    if (this.probing) return false;
    this.probing = true;
    return true;
  }

  /** Meme decision que allow() sans consommer l'appel d'essai. */
  wouldAllow(now: number): boolean {
    return this.openedAt === null || (now - this.openedAt >= this.cfg.cooldownMs && !this.probing);
  }

  record(success: boolean, now: number): void {
    if (this.openedAt !== null) {
      // Resultat de l'appel d'essai.
      this.probing = false;
      if (success) {
        this.openedAt = null;
        this.outcomes = [];
      } else this.openedAt = now;
      return;
    }
    this.outcomes.push(success);
    if (this.outcomes.length > this.cfg.window) this.outcomes.shift();
    if (this.outcomes.filter((x) => !x).length >= this.cfg.failureThreshold) this.openedAt = now;
  }

  isOpen(): boolean {
    return this.openedAt !== null;
  }

  /** Secondes avant le prochain essai (0 si ferme). */
  retryAfterSeconds(now: number): number {
    if (this.openedAt === null) return 0;
    return Math.max(1, Math.ceil((this.cfg.cooldownMs - (now - this.openedAt)) / 1000));
  }
}
