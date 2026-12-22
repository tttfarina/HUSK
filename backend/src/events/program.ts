import type { Condition, EventBank, EventType, Milestone, MilestoneLink } from "../contract/events.ts";
import { defaultAnswer } from "../contract/events.ts";
import { checkValue } from "../contract/response.ts";
import { EventInputError, fromEpochDay, isoWeekday, toEpochDay } from "./dates.ts";

/**
 * Moteur de reference du programme date d'un evenement. Tout est en jours entiers (voir dates.ts) ; aucun
 * calcul flottant ; le resultat ne depend que des entrees (date du jour injectee, jamais lue ici).
 * Algorithme documente dans backend/README.md.
 */
export const PROGRAM_CONSTANTS = {
  ENGINE_VERSION: 1,
  /** Plafond de taches placees le meme jour (les suivantes sont deplacees au jour libre le plus proche). */
  MAX_TASKS_PER_DAY: 3,
  /** Jours fermes par defaut pour les jalons `business` : samedi (6) et dimanche (7). */
  DEFAULT_CLOSED_WEEKDAYS: [6, 7],
  /** Garde-fou de recherche d'un jour libre. */
  MAX_SEARCH_DAYS: 400,
} as const;

export type AnswerValue = string | number | string[];
export type Answers = Record<string, AnswerValue>;

export interface ProgramInput {
  type_id: string;
  /** Date de l'evenement (compte a rebours) ou du fait de depart (suivi), AAAA-MM-JJ. */
  anchor_date: string;
  /** Date du jour, AAAA-MM-JJ (injectee). */
  today: string;
  answers?: Answers;
  /** Jours fermes (1 = lundi ... 7 = dimanche) pour les jalons `business`. Defaut : 6 et 7. */
  closed_weekdays?: number[];
  /** Dates fermees supplementaires (jours feries, conges), AAAA-MM-JJ. */
  closed_dates?: string[];
}

export interface ProgramTask {
  milestone_id: string;
  date: string;
  /** Date theorique : date de l'evenement + decalage du jalon. */
  nominal_date: string;
  offset_days: number;
  /** Ecart en jours entre la date placee et la date theorique. */
  moved_days: number;
  minutes: number;
  domain: Milestone["domain"];
  quadrant: Milestone["quadrant"];
  link?: MilestoneLink;
  /** Jalon deja passe, ramene a aujourd'hui (ou apres). */
  caught_up: boolean;
  /** Le plafond par jour n'a pas pu etre respecte (aucun jour libre dans la fenetre). */
  over_cap: boolean;
  /** Nombre de taches du programme ce meme jour (regroupement). */
  same_day_count: number;
}

export type SkipReason = "condition" | "past" | "event_passed";

export interface Program {
  engine_version: number;
  type_id: string;
  kind: EventType["kind"];
  anchor_date: string;
  today: string;
  /** Jours entre aujourd'hui et la date de l'evenement (negatif si elle est passee). */
  days_until: number;
  status: "ok" | "event_passed";
  tasks: ProgramTask[];
  skipped: { milestone_id: string; reason: SkipReason }[];
}

// ---------------------------------------------------------------------------------------------- reponses

function resolveType(bank: EventBank, typeId: string): EventType {
  const t = bank.types.get(typeId);
  if (!t) throw new EventInputError("unknown_type");
  return t;
}

/** Reponses completees par les valeurs par defaut ; refuse une question inconnue du type ou une valeur hors bornes. */
export function resolveAnswers(bank: EventBank, type: EventType, given: Answers | undefined): Answers {
  const out: Answers = {};
  for (const qid of type.question_ids) {
    const q = bank.questions.get(qid)!;
    const d = defaultAnswer(q);
    if (typeof d === "string" || typeof d === "number" || Array.isArray(d)) out[qid] = d;
  }
  for (const [qid, value] of Object.entries(given ?? {})) {
    if (!type.question_ids.includes(qid)) throw new EventInputError("unknown_answer");
    const q = bank.questions.get(qid)!;
    if (checkValue(q, value) !== null) throw new EventInputError("bad_answer");
    out[qid] = value;
  }
  return out;
}

export function conditionHolds(c: Condition | undefined, answers: Answers): boolean {
  if (!c) return true;
  const v = answers[c.question_id];
  switch (c.op) {
    case "eq":
      return v === c.value;
    case "neq":
      return v !== c.value;
    case "includes":
      return Array.isArray(v) && v.includes(c.value);
    case "gte":
      return typeof v === "number" && v >= c.value;
    case "lte":
      return typeof v === "number" && v <= c.value;
  }
}

// ---------------------------------------------------------------------------------------------- placement

export interface PlaceItem {
  key: string;
  /** Jour theorique (numero de jour). */
  nominal: number;
  business: boolean;
}
export interface PlaceContext {
  kind: EventType["kind"];
  anchor: number;
  today: number;
  closedWeekdays: ReadonlySet<number>;
  closedDates: ReadonlySet<number>;
  /** Taches deja posees par jour (modifie par `place`). */
  counts: Map<number, number>;
}
export interface Placed {
  day: number;
  over_cap: boolean;
}

/**
 * Place les elements (dans l'ordre chronologique du fichier) sans jamais depasser le plafond par jour quand
 * c'est possible, en conservant l'ordre des jalons.
 *
 * - Compte a rebours : les jalons de la date de l'evenement (et avant) sont places en partant du jour J
 *   vers le passe : un jour plein ou ferme (jalon `business`) recule au jour precedent, sans passer sous
 *   aujourd'hui. Les jalons deja passes sont ramenes a aujourd'hui puis avances jusqu'a un jour libre, sans
 *   depasser le premier jalon futur. Les jalons apres la date sont avances au premier jour libre.
 * - Suivi : tous les jalons avancent dans le temps (jamais avant aujourd'hui) jusqu'a un jour libre.
 */
export function place(items: PlaceItem[], ctx: PlaceContext): Map<string, Placed> {
  const out = new Map<string, Placed>();
  const max = PROGRAM_CONSTANTS.MAX_TASKS_PER_DAY;
  const closed = (d: number): boolean => ctx.closedWeekdays.has(isoWeekday(d)) || ctx.closedDates.has(d);
  const full = (d: number): boolean => (ctx.counts.get(d) ?? 0) >= max;
  const unavailable = (it: PlaceItem, d: number): boolean => full(d) || (it.business && closed(d));
  const put = (it: PlaceItem, d: number): void => {
    out.set(it.key, { day: d, over_cap: full(d) });
    ctx.counts.set(d, (ctx.counts.get(d) ?? 0) + 1);
  };
  const forward = (it: PlaceItem, from: number, limit: number): number => {
    let d = from;
    let guard = 0;
    while (unavailable(it, d) && d < limit && guard++ < PROGRAM_CONSTANTS.MAX_SEARCH_DAYS) d += 1;
    return d;
  };

  if (ctx.kind === "follow_up") {
    let floor = ctx.today;
    for (const it of items) {
      const d = forward(it, Math.max(it.nominal, floor, ctx.today), Number.MAX_SAFE_INTEGER);
      put(it, d);
      floor = d;
    }
    return out;
  }

  const pre = items.filter((i) => i.nominal >= ctx.today && i.nominal <= ctx.anchor);
  const past = items.filter((i) => i.nominal < ctx.today);
  const post = items.filter((i) => i.nominal > ctx.anchor);

  let ceiling = ctx.anchor;
  let earliest = ctx.anchor;
  for (let k = pre.length - 1; k >= 0; k--) {
    const it = pre[k]!;
    let d = Math.min(it.nominal, ceiling);
    let guard = 0;
    while (unavailable(it, d) && d > ctx.today && guard++ < PROGRAM_CONSTANTS.MAX_SEARCH_DAYS) d -= 1;
    put(it, d);
    ceiling = d;
    earliest = d;
  }

  let floor = ctx.today;
  for (const it of past) {
    const d = forward(it, floor, earliest);
    put(it, d);
    floor = d;
  }

  floor = ctx.anchor;
  for (const it of post) {
    const d = forward(it, Math.max(it.nominal, floor), Number.MAX_SAFE_INTEGER);
    put(it, d);
    floor = d;
  }
  return out;
}

// ---------------------------------------------------------------------------------------------- generation

function closedSets(input: { closed_weekdays?: number[] | undefined; closed_dates?: string[] | undefined }): { weekdays: Set<number>; dates: Set<number> } {
  const wd = input.closed_weekdays ?? [...PROGRAM_CONSTANTS.DEFAULT_CLOSED_WEEKDAYS];
  if (!wd.every((d) => Number.isInteger(d) && d >= 1 && d <= 7) || new Set(wd).size !== wd.length || wd.length > 6) {
    throw new EventInputError("bad_closed_weekdays");
  }
  const dates = (input.closed_dates ?? []).map((s) => toEpochDay(s));
  return { weekdays: new Set(wd), dates: new Set(dates) };
}

/**
 * Programme date d'un evenement.
 *
 * 1. Jalons actifs : ceux dont la condition (reponses, valeurs par defaut comprises) est vraie.
 * 2. Date theorique = date de l'evenement + decalage.
 * 3. Passe (aujourd'hui = jour 0, un jalon d'aujourd'hui n'est pas passe) :
 *    - compte a rebours, evenement a venir ou aujourd'hui : un jalon passe est ramene a aujourd'hui, sauf s'il est
 *      facultatif (ignore) ;
 *    - compte a rebours, evenement passe : seuls les jalons apres la date encore a venir sont gardes ;
 *    - suivi : les jalons passes sont ignores, sauf le dernier jalon passe non facultatif, ramene a aujourd'hui
 *      (la personne reprend a l'etape ou elle en est).
 * 4. Placement (voir `place`) : plafond de taches par jour, jalons `business` hors jours fermes.
 */
export function generateProgram(bank: EventBank, input: ProgramInput): Program {
  const type = resolveType(bank, input.type_id);
  const anchor = toEpochDay(input.anchor_date);
  const today = toEpochDay(input.today);
  const closed = closedSets(input);
  const answers = resolveAnswers(bank, type, input.answers);

  const skipped: Program["skipped"] = [];
  const active: { m: Milestone; index: number; nominal: number }[] = [];
  type.milestones.forEach((m, index) => {
    if (!conditionHolds(m.condition, answers)) skipped.push({ milestone_id: m.id, reason: "condition" });
    else active.push({ m, index, nominal: anchor + m.offset_days });
  });

  let kept = active;
  const status: Program["status"] = type.kind === "countdown" && anchor < today ? "event_passed" : "ok";
  if (type.kind === "countdown") {
    if (status === "event_passed") {
      kept = [];
      for (const a of active) {
        if (a.nominal > anchor && a.nominal >= today) kept.push(a);
        else skipped.push({ milestone_id: a.m.id, reason: "event_passed" });
      }
    } else {
      kept = [];
      for (const a of active) {
        if (a.nominal < today && a.m.optional) skipped.push({ milestone_id: a.m.id, reason: "past" });
        else kept.push(a);
      }
    }
  } else {
    const pastIdx = active.map((a, i) => (a.nominal < today ? i : -1)).filter((i) => i >= 0);
    let keepPast = -1;
    for (let k = pastIdx.length - 1; k >= 0; k--) {
      if (!active[pastIdx[k]!]!.m.optional) {
        keepPast = pastIdx[k]!;
        break;
      }
    }
    kept = [];
    active.forEach((a, i) => {
      if (a.nominal < today && i !== keepPast) skipped.push({ milestone_id: a.m.id, reason: "past" });
      else kept.push(a);
    });
  }

  const items: PlaceItem[] = kept.map((a) => ({ key: a.m.id, nominal: a.nominal, business: a.m.day_rule === "business" }));
  // En compte a rebours avec evenement passe, les jalons gardes sont tous « apres la date » : le placement les avance.
  const ctx: PlaceContext = {
    kind: type.kind,
    anchor,
    today,
    closedWeekdays: closed.weekdays,
    closedDates: closed.dates,
    counts: new Map(),
  };
  const placed = place(items, ctx);

  const tasks: ProgramTask[] = kept.map((a) => {
    const p = placed.get(a.m.id)!;
    const t: ProgramTask = {
      milestone_id: a.m.id,
      date: fromEpochDay(p.day),
      nominal_date: fromEpochDay(a.nominal),
      offset_days: a.m.offset_days,
      moved_days: p.day - a.nominal,
      minutes: a.m.minutes,
      domain: a.m.domain,
      quadrant: a.m.quadrant,
      caught_up: a.nominal < today,
      over_cap: p.over_cap,
      same_day_count: 0,
    };
    if (a.m.link) t.link = a.m.link;
    return t;
  });
  const order = new Map(kept.map((a) => [a.m.id, a.index]));
  tasks.sort((x, y) => (x.date < y.date ? -1 : x.date > y.date ? 1 : order.get(x.milestone_id)! - order.get(y.milestone_id)!));
  const perDay = new Map<string, number>();
  for (const t of tasks) perDay.set(t.date, (perDay.get(t.date) ?? 0) + 1);
  for (const t of tasks) t.same_day_count = perDay.get(t.date)!;

  return {
    engine_version: PROGRAM_CONSTANTS.ENGINE_VERSION,
    type_id: type.id,
    kind: type.kind,
    anchor_date: input.anchor_date,
    today: input.today,
    days_until: anchor - today,
    status,
    tasks,
    skipped,
  };
}

// ---------------------------------------------------------------------------------------------- changement de date

export interface ExistingTask {
  milestone_id: string;
  date: string;
  done: boolean;
}
export interface ShiftInput {
  type_id: string;
  old_anchor_date: string;
  new_anchor_date: string;
  today: string;
  tasks: ExistingTask[];
  closed_weekdays?: number[];
  closed_dates?: string[];
}
export interface ShiftedTask {
  milestone_id: string;
  old_date: string;
  new_date: string;
  /** moved : date changee ; unchanged : meme date ; done : terminee, jamais deplacee ; missed : en retard, a replanifier par la personne. */
  state: "moved" | "unchanged" | "done" | "missed";
  over_cap: boolean;
}
export interface ShiftResult {
  engine_version: number;
  type_id: string;
  kind: EventType["kind"];
  old_anchor_date: string;
  new_anchor_date: string;
  delta_days: number;
  tasks: ShiftedTask[];
}

/**
 * Decale les taches d'un evenement quand sa date change.
 *
 * - Taches terminees ou en retard (date avant aujourd'hui) : inchangees (les secondes sont marquees `missed`).
 * - Compte a rebours : la distance restante a l'evenement est mise a l'echelle de la nouvelle duree restante,
 *   `reste_nouveau = (2 × reste_ancien × duree_nouvelle + duree_ancienne) / (2 × duree_ancienne)` (division entiere,
 *   arrondi a la moitie superieure), avec duree = date de l'evenement − aujourd'hui. Les taches apres la date
 *   suivent la nouvelle date a l'identique.
 * - Suivi : translation rigide de la difference entre les deux dates (jamais avant aujourd'hui).
 * - Le plafond par jour et les jours fermes sont ensuite appliques comme pour la generation, en comptant les taches
 *   immobiles. Une nouvelle date de compte a rebours anterieure a aujourd'hui est refusee (`new_date_in_past`).
 */
export function shiftProgram(bank: EventBank, input: ShiftInput): ShiftResult {
  const type = resolveType(bank, input.type_id);
  const oldAnchor = toEpochDay(input.old_anchor_date);
  const newAnchor = toEpochDay(input.new_anchor_date);
  const today = toEpochDay(input.today);
  const closed = closedSets(input);
  if (type.kind === "countdown" && newAnchor < today) throw new EventInputError("new_date_in_past");

  const seen = new Set<string>();
  const entries = input.tasks.map((t, position) => {
    const info = bank.milestoneIndex.get(t.milestone_id);
    if (!info || info.typeId !== type.id) throw new EventInputError("unknown_milestone");
    if (seen.has(t.milestone_id)) throw new EventInputError("duplicate_task");
    seen.add(t.milestone_id);
    return { t, day: toEpochDay(t.date), position, ms: type.milestones[info.index]! };
  });

  const counts = new Map<number, number>();
  const fixed = new Set<string>();
  for (const e of entries) {
    if (e.t.done || e.day < today) {
      fixed.add(e.t.milestone_id);
      counts.set(e.day, (counts.get(e.day) ?? 0) + 1);
    }
  }

  const oldSpan = oldAnchor - today;
  const newSpan = newAnchor - today;
  const delta = newAnchor - oldAnchor;
  const movable = entries
    .filter((e) => !fixed.has(e.t.milestone_id))
    .sort((a, b) => a.day - b.day || a.position - b.position);
  const items: PlaceItem[] = movable.map((e) => {
    let nominal: number;
    if (type.kind === "follow_up") nominal = Math.max(e.day + delta, today);
    else if (e.day > oldAnchor) nominal = newAnchor + (e.day - oldAnchor);
    else if (oldSpan === 0) nominal = newAnchor;
    else {
      const remOld = oldAnchor - e.day;
      const remNew = Math.floor((2 * remOld * newSpan + oldSpan) / (2 * oldSpan));
      nominal = newAnchor - remNew;
    }
    return { key: e.t.milestone_id, nominal, business: e.ms.day_rule === "business" };
  });
  const placed = place(items, { kind: type.kind, anchor: newAnchor, today, closedWeekdays: closed.weekdays, closedDates: closed.dates, counts });

  const tasks: ShiftedTask[] = entries.map((e) => {
    const base = { milestone_id: e.t.milestone_id, old_date: e.t.date };
    if (e.t.done) return { ...base, new_date: e.t.date, state: "done", over_cap: false };
    if (fixed.has(e.t.milestone_id)) return { ...base, new_date: e.t.date, state: "missed", over_cap: false };
    const p = placed.get(e.t.milestone_id)!;
    const nd = fromEpochDay(p.day);
    return { ...base, new_date: nd, state: nd === e.t.date ? "unchanged" : "moved", over_cap: p.over_cap };
  });
  return {
    engine_version: PROGRAM_CONSTANTS.ENGINE_VERSION,
    type_id: type.id,
    kind: type.kind,
    old_anchor_date: input.old_anchor_date,
    new_anchor_date: input.new_anchor_date,
    delta_days: delta,
    tasks,
  };
}
