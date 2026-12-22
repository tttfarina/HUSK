/**
 * Dates civiles (AAAA-MM-JJ) sans fuseau ni heure. Tout le calcul passe par un numero de jour entier
 * (jours depuis 1970-01-01) : le passage a l'heure d'ete ou d'hiver n'a donc aucun effet, et Swift
 * obtient les memes resultats avec la meme arithmetique entiere (algorithme « days from civil »).
 */

export class EventInputError extends Error {
  readonly code: string;
  constructor(code: string) {
    super(code);
    this.code = code;
  }
}

export const MIN_YEAR = 2000;
export const MAX_YEAR = 2200;

const CIVIL = /^(\d{4})-(\d{2})-(\d{2})$/;
const DAYS_IN_MONTH = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
const isLeap = (y: number): boolean => (y % 4 === 0 && y % 100 !== 0) || y % 400 === 0;
const floorDiv = (a: number, b: number): number => Math.floor(a / b);

export function parseCivil(s: string): { y: number; m: number; d: number } | null {
  const r = CIVIL.exec(s);
  if (!r) return null;
  const y = Number(r[1]);
  const m = Number(r[2]);
  const d = Number(r[3]);
  if (y < MIN_YEAR || y > MAX_YEAR || m < 1 || m > 12) return null;
  const dim = m === 2 && isLeap(y) ? 29 : DAYS_IN_MONTH[m - 1]!;
  if (d < 1 || d > dim) return null;
  return { y, m, d };
}

/** Jours depuis 1970-01-01 (negatif avant). Leve `bad_date` si la date n'existe pas. */
export function toEpochDay(s: string): number {
  const c = parseCivil(s);
  if (!c) throw new EventInputError("bad_date");
  const y = c.m <= 2 ? c.y - 1 : c.y;
  const era = floorDiv(y, 400);
  const yoe = y - era * 400;
  const mp = c.m > 2 ? c.m - 3 : c.m + 9;
  const doy = floorDiv(153 * mp + 2, 5) + c.d - 1;
  const doe = yoe * 365 + floorDiv(yoe, 4) - floorDiv(yoe, 100) + doy;
  return era * 146097 + doe - 719468;
}

export function fromEpochDay(n: number): string {
  const z = n + 719468;
  const era = floorDiv(z, 146097);
  const doe = z - era * 146097;
  const yoe = floorDiv(doe - floorDiv(doe, 1460) + floorDiv(doe, 36524) - floorDiv(doe, 146096), 365);
  const doy = doe - (365 * yoe + floorDiv(yoe, 4) - floorDiv(yoe, 100));
  const mp = floorDiv(5 * doy + 2, 153);
  const d = doy - floorDiv(153 * mp + 2, 5) + 1;
  const m = mp < 10 ? mp + 3 : mp - 9;
  const y = yoe + era * 400 + (m <= 2 ? 1 : 0);
  const p = (x: number, w: number): string => String(x).padStart(w, "0");
  return `${p(y, 4)}-${p(m, 2)}-${p(d, 2)}`;
}

/** Jour de la semaine ISO : 1 = lundi ... 7 = dimanche (1970-01-01 etait un jeudi). */
export function isoWeekday(epochDay: number): number {
  return ((((epochDay + 3) % 7) + 7) % 7) + 1;
}

export function addDays(s: string, n: number): string {
  return fromEpochDay(toEpochDay(s) + n);
}
