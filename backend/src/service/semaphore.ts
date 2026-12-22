/** Semaphore simple : plafonne la concurrence vers OpenRouter, avec une file d'attente bornee. */
export class Semaphore {
  private active = 0;
  private readonly waiters: (() => void)[] = [];
  private readonly max: number;
  private readonly maxQueue: number;

  constructor(max: number, maxQueue: number) {
    if (!Number.isInteger(max) || max < 1) throw new Error("concurrence maximale invalide");
    if (!Number.isInteger(maxQueue) || maxQueue < 0) throw new Error("file d'attente invalide");
    this.max = max;
    this.maxQueue = maxQueue;
  }

  /** Retourne `false` sans attendre si la file est pleine ; sinon attend une place et retourne `true`. */
  async acquire(): Promise<boolean> {
    if (this.active < this.max) {
      this.active += 1;
      return true;
    }
    if (this.waiters.length >= this.maxQueue) return false;
    await new Promise<void>((resolve) => this.waiters.push(resolve));
    return true; // la place a ete transmise par release (active n'a pas change)
  }

  release(): void {
    const next = this.waiters.shift();
    if (next) next();
    else this.active -= 1;
  }

  inFlight(): number {
    return this.active;
  }

  queued(): number {
    return this.waiters.length;
  }
}
