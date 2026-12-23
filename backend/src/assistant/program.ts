import {
  LONG_PROGRAM_WEEKS,
  MAX_DETAILED_WEEKS_LONG,
  MAX_MINUTES_PER_DAY,
  MAX_MINUTES_PER_WEEK,
  MAX_PROGRAM_SESSIONS,
  MAX_PROGRAM_WEEKS,
  WINDOW_DAYS,
} from "../contract/assistant.ts";
import { fromEpochDay, isoWeekday, toEpochDay } from "../events/dates.ts";

/**
 * Expansion et reparation DETERMINISTES d'un programme (`create_program`, contrat 1.3).
 *
 * Le modele ne donne JAMAIS une date de seance : il donne un numero de semaine et un jour de semaine (1 = lundi ... 7 =
 * dimanche). La semaine 1 couvre les 7 jours qui commencent a `start_date` ; la date reelle est calculee ici, a partir de
 * la date du jour du contexte (`today`, date civile locale de la personne dans son fuseau : aucune heure, donc aucun effet
 * du passage a l'heure d'ete ou d'hiver).
 *
 * Reparations (comptees, jamais de contenu invente) : debut passe ramene a aujourd'hui ; seance sur un jour indisponible,
 * passe, deja pris ou trop charge decalee au jour libre le plus proche (3 jours de part et d'autre, dans le programme) ;
 * doublon exact retire ; seances au-dela de l'horizon, du nombre par semaine, de la charge hebdomadaire ou du plafond
 * total tronquees ; plans longs : seules les `MAX_DETAILED_WEEKS_LONG` premieres semaines sont gardees ; tri par date.
 * Rejets (code, a corriger par le modele) : horizon absent, fin avant le debut, programme trop long, charge annoncee
 * au-dessus du plafond, phases plus longues que le programme, aucune seance exploitable.
 */

/** Programme tel que le modele le donne (deja valide par le schema). */
export interface ModelProgram {
  title: string;
  start_date?: string;
  end_date?: string;
  weeks?: number;
  sessions_per_week: number;
  session_minutes: number;
  preferred_weekdays?: number[];
  unavailable_weekdays?: number[];
  blackout_dates?: string[];
  phases?: { title: string; weeks: number; focus: string }[];
  sessions: { week: number; weekday: number; title: string; minutes: number; kind: string }[];
}

export interface ExpandedSession {
  week: number;
  weekday: number;
  date: string;
  title: string;
  minutes: number;
  kind: string;
}

export interface ExpandedProgram {
  start_date: string;
  end_date: string;
  weeks: number;
  detailed_weeks: number;
  preferred_weekdays?: number[];
  unavailable_weekdays?: number[];
  blackout_dates?: string[];
  sessions: ExpandedSession[];
}

export type ExpandResult = { ok: true; value: ExpandedProgram; repairs: number } | { ok: false; codes: string[] };

/** Rayon de recherche d'un jour libre autour du jour prevu (jours). */
export const SHIFT_RADIUS = 3;

const fold = (s: string): string => s.normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/\s+/g, " ").trim().toLowerCase();

export interface ExpandContext {
  today: string;
  /** Minutes deja prevues par date (elements du contexte et actions precedentes), lues sans etre modifiees. */
  dayLoad: (date: string) => number;
}

export function expandProgram(p: ModelProgram, ctx: ExpandContext): ExpandResult {
  const codes: string[] = [];
  const bad = (c: string): void => {
    if (!codes.includes(c)) codes.push(c);
  };
  let repairs = 0;
  const todayN = toEpochDay(ctx.today);

  // ---- Charge annoncee et phases (rien a reparer : le modele corrige) ----
  if (p.sessions_per_week * p.session_minutes > MAX_MINUTES_PER_WEEK) bad("program:week_load");
  if (p.phases && p.phases.reduce((n, x) => n + x.weeks, 0) > MAX_PROGRAM_WEEKS) bad("program.phases:phases_exceed");

  // ---- Horizon ----
  let startN = p.start_date !== undefined ? toEpochDay(p.start_date) : todayN + 1;
  if (startN < todayN) {
    startN = todayN;
    repairs += 1;
  }
  if (startN > todayN + WINDOW_DAYS - 7 * MAX_PROGRAM_WEEKS) bad("program.start_date:date_out_of_window");
  let weeks: number;
  let endN: number;
  if (p.end_date !== undefined) {
    endN = toEpochDay(p.end_date);
    if (endN < startN) {
      bad("program.end_date:end_before_start");
      return { ok: false, codes };
    }
    weeks = Math.ceil((endN - startN + 1) / 7);
    if (weeks > MAX_PROGRAM_WEEKS) bad("program:too_long");
  } else if (p.weeks !== undefined) {
    weeks = p.weeks;
    endN = startN + 7 * weeks - 1;
  } else {
    // `weeks` oublie par le modele : reparation deterministe (semaine max des seances, ou somme des phases), bornee a 26.
    const maxWeek = Math.max(0, ...p.sessions.map((x) => x.week));
    const phaseSum = (p.phases ?? []).reduce((n, x) => n + x.weeks, 0);
    weeks = Math.min(MAX_PROGRAM_WEEKS, Math.max(maxWeek, phaseSum));
    if (weeks < 1) {
      bad("program:horizon_missing");
      return { ok: false, codes };
    }
    endN = startN + 7 * weeks - 1;
    repairs += 1;
  }
  if (p.phases && p.phases.reduce((n, x) => n + x.weeks, 0) > weeks) bad("program.phases:phases_exceed");
  if (codes.length > 0) return { ok: false, codes };

  // ---- Jours indisponibles ----
  const unavailableWeekdays = new Set(p.unavailable_weekdays ?? []);
  const blackout = new Set((p.blackout_dates ?? []).filter((d) => toEpochDay(d) >= startN && toEpochDay(d) <= endN));
  const unavailable = (n: number): boolean => unavailableWeekdays.has(isoWeekday(n)) || blackout.has(fromEpochDay(n));
  if (unavailableWeekdays.size >= 7) {
    bad("program:no_available_day");
    return { ok: false, codes };
  }
  const preferred = new Set(p.preferred_weekdays ?? []);

  // ---- Seances : doublons, horizon, plan long ----
  const seen = new Set<string>();
  const wanted: { week: number; weekday: number; title: string; minutes: number; kind: string; gen?: true }[] = [];
  const detailLimit = weeks > LONG_PROGRAM_WEEKS ? MAX_DETAILED_WEEKS_LONG : weeks;
  for (const s of [...p.sessions].sort((a, b) => a.week - b.week || a.weekday - b.weekday)) {
    const key = `${s.week}|${s.weekday}|${fold(s.title)}`;
    if (seen.has(key) || s.week > detailLimit) {
      repairs += 1;
      continue;
    }
    seen.add(key);
    wanted.push(s);
  }

  // ---- Plans longs : les semaines non detaillees sont depliees en seances recurrentes (nombre par semaine + jours preferes) ----
  if (weeks > LONG_PROGRAM_WEEKS && wanted.length > 0) {
    const free7 = [1, 3, 5, 2, 4, 6, 7].filter((d) => !unavailableWeekdays.has(d));
    const pref = [...preferred].filter((d) => !unavailableWeekdays.has(d));
    const days = [...new Set([...pref, ...free7])].slice(0, p.sessions_per_week).sort((a, b) => a - b);
    const kind = wanted.at(-1)!.kind;
    const label = (w: number): string => {
      let acc = 0;
      for (const ph of p.phases ?? []) {
        acc += ph.weeks;
        if (w <= acc) return ph.title;
      }
      return p.title;
    };
    for (let w = detailLimit + 1; w <= weeks; w++) for (const d of days) wanted.push({ week: w, weekday: d, title: label(w), minutes: p.session_minutes, kind, gen: true });
  }

  // ---- Placement : une seance par jour, jours libres, charge quotidienne et hebdomadaire bornees ----
  const used = new Set<number>();
  const dayAdded = new Map<number, number>();
  const weekCount = new Map<number, number>();
  const weekMinutes = new Map<number, number>();
  const weekOf = (n: number): number => Math.floor((n - startN) / 7) + 1;
  const placed: ExpandedSession[] = [];
  let detailedMax = 0;
  const free = (n: number, minutes: number): boolean => {
    if (n < Math.max(startN, todayN) || n > endN || used.has(n) || unavailable(n)) return false;
    if (ctx.dayLoad(fromEpochDay(n)) + (dayAdded.get(n) ?? 0) + minutes > MAX_MINUTES_PER_DAY) return false;
    const w = weekOf(n);
    return (weekCount.get(w) ?? 0) < p.sessions_per_week && (weekMinutes.get(w) ?? 0) + minutes <= MAX_MINUTES_PER_WEEK;
  };
  for (const s of wanted) {
    if (placed.length >= MAX_PROGRAM_SESSIONS) {
      if (!s.gen) repairs += 1;
      continue;
    }
    // Premier jour de la semaine `s.week` (fenetre de 7 jours depuis le debut) portant le jour de semaine demande.
    const windowStart = startN + 7 * (s.week - 1);
    const target = windowStart + ((s.weekday - isoWeekday(windowStart) + 7) % 7);
    let chosen: number | null = null;
    if (free(target, s.minutes)) chosen = target;
    else {
      for (let d = 1; d <= SHIFT_RADIUS && chosen === null; d++) {
        // A distance egale : un jour prefere d'abord, sinon le jour suivant (on repousse plutot qu'on avance).
        const cands = [target + d, target - d].filter((n) => free(n, s.minutes));
        const pref = cands.find((n) => preferred.has(isoWeekday(n)));
        chosen = pref ?? cands[0] ?? null;
      }
      if (!s.gen) repairs += 1;
    }
    if (chosen === null) continue;
    used.add(chosen);
    dayAdded.set(chosen, (dayAdded.get(chosen) ?? 0) + s.minutes);
    const w = weekOf(chosen);
    weekCount.set(w, (weekCount.get(w) ?? 0) + 1);
    weekMinutes.set(w, (weekMinutes.get(w) ?? 0) + s.minutes);
    if (!s.gen) detailedMax = Math.max(detailedMax, w);
    placed.push({ week: w, weekday: isoWeekday(chosen), date: fromEpochDay(chosen), title: s.title, minutes: s.minutes, kind: s.kind });
  }
  if (placed.length === 0) {
    bad("program:no_sessions");
    return { ok: false, codes };
  }
  placed.sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : 0));

  const out: ExpandedProgram = {
    start_date: fromEpochDay(startN),
    end_date: fromEpochDay(endN),
    weeks,
    detailed_weeks: detailedMax > 0 ? detailedMax : Math.max(...placed.map((x) => x.week)),
    sessions: placed,
  };
  if (p.preferred_weekdays?.length) out.preferred_weekdays = [...new Set(p.preferred_weekdays)].sort((a, b) => a - b);
  if (p.unavailable_weekdays?.length) out.unavailable_weekdays = [...new Set(p.unavailable_weekdays)].sort((a, b) => a - b);
  if (blackout.size > 0) out.blackout_dates = [...blackout].sort();
  return { ok: true, value: out, repairs };
}
