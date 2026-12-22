import {
  MAX_AFTER_EVENT_DAYS,
  MAX_MINUTES_PER_DAY,
  MAX_NEW_TASKS_TOTAL,
  WINDOW_DAYS,
  modelOutputSchema,
  scopeHeadSchema,
  turnContentSchema,
  type OutOfScopeKind,
  type Scope,
  type TurnAction,
  type TurnContent,
  type TurnInput,
  type TurnItem,
} from "../contract/assistant.ts";
import { forbiddenContent, singleLine, tidyText } from "../contract/content-filter.ts";
import { toEpochDay } from "../events/dates.ts";
import { neutralContent, refusalContent } from "./refusals.ts";
import { repairModelOutput } from "./repair.ts";
import { guardReply, looksLikeMassGeneration, type GuardReason } from "./reply-guard.ts";

/**
 * `source` dit d'ou vient le texte de `value` :
 *  - `model` : sortie du modele, validee (portee `in_scope` ou `needs_clarification`) ;
 *  - `fixed_refusal` : portee `out_of_scope`, `value` est une phrase fixe de la banque (le texte et les actions du modele
 *    n'ont ni ete lus ni conserves) ;
 *  - `fixed_guard` : le controle de la reponse a echoue, `value` est la reponse neutre fixe (`guard` donne le motif).
 */
export type ValidationResult =
  | {
      ok: true;
      value: TurnContent;
      repairs: number;
      scope: Scope;
      outOfScopeKind: OutOfScopeKind | null;
      source: "model" | "fixed_refusal" | "fixed_guard";
      guard?: GuardReason;
    }
  | { ok: false; stage: "schema" | "semantic"; codes: string[] };

/** Un contenu deja valide (cache) revu comme une sortie de modele : la portee se deduit de la presence d'une question. */
export const asModelOutput = (c: TurnContent): Record<string, unknown> => ({ ...c, scope: c.clarification ? "needs_clarification" : "in_scope" });

const MAX_CODES = 12;

const toMin = (hhmm: string): number => Number(hhmm.slice(0, 2)) * 60 + Number(hhmm.slice(3, 5));

/** Retire les `null` (champ absent cote modele) ; `clarification: null` est conserve. */
function stripNulls(v: unknown): unknown {
  if (Array.isArray(v)) return v.map((x) => stripNulls(x));
  if (v !== null && typeof v === "object") {
    const out: Record<string, unknown> = {};
    for (const [k, x] of Object.entries(v)) {
      if (x === null && k !== "clarification") continue;
      out[k] = stripNulls(x);
    }
    return out;
  }
  return v;
}

interface Slot {
  date: string;
  start: number;
  end: number;
}

/**
 * Validation deterministe de la sortie du modele. Deux etapes : schema strict (types, bornes, champs inconnus),
 * puis regles metier (dates dans la fenetre, references existantes, conflits, charge, contenu interdit).
 * Les codes de rejet ne contiennent JAMAIS de valeur venant du modele (seulement un chemin et un motif) : ils
 * peuvent etre journalises et renvoyes au modele comme indication de correction.
 */
export function validateTurnOutput(rawOutput: unknown, input: TurnInput): ValidationResult {
  // 0. Classification : lue d'abord, seule. `out_of_scope` : phrase fixe, le reste de la sortie n'est jamais lu.
  const head = scopeHeadSchema.safeParse(rawOutput);
  if (!head.success) {
    const scopeBad = head.error.issues.some((i) => i.path[0] === "scope" || i.path[0] === "out_of_scope_kind");
    const codes = [...new Set(head.error.issues.map((i) => `${i.path.map((p) => (typeof p === "number" ? "*" : String(p))).join(".") || "root"}:${i.code}`))];
    return { ok: false, stage: "schema", codes: (scopeBad ? ["scope:scope_invalid", ...codes] : codes).slice(0, MAX_CODES) };
  }
  if (head.data.scope === "out_of_scope") {
    const kind = head.data.out_of_scope_kind;
    if (!kind) return { ok: false, stage: "schema", codes: ["out_of_scope_kind:kind_required"] };
    return { ok: true, value: refusalContent(input, kind), repairs: 0, scope: "out_of_scope", outOfScopeKind: kind, source: "fixed_refusal" };
  }

  // Reparation sure des references (jamais de contenu invente) avant la validation stricte.
  const { value: raw, repairs } = repairModelOutput(rawOutput, input);
  const parsed = modelOutputSchema.safeParse(raw);
  if (!parsed.success) {
    const codes = [...new Set(parsed.error.issues.map((i) => `${i.path.map((p) => (typeof p === "number" ? "*" : String(p))).join(".") || "root"}:${i.code}`))];
    return { ok: false, stage: "schema", codes: codes.slice(0, MAX_CODES) };
  }
  const scope: Scope = parsed.data.scope;
  const data = stripNulls(parsed.data) as Record<string, unknown>;
  // La portee ne fait pas partie du contenu de la reponse HTTP (elle va dans `meta`).
  delete data.scope;
  delete data.out_of_scope_kind;
  if (data.clarification === undefined) data.clarification = null;
  const out = data as unknown as TurnContent;

  const codes = new Set<string>();
  const bad = (code: string): void => {
    if (codes.size < MAX_CODES) codes.add(code);
  };

  const todayN = toEpochDay(input.today);
  const dayN = (d: string): number => toEpochDay(d);
  /** Date dans [aujourd'hui, aujourd'hui + 2 ans]. */
  const checkDate = (d: string, at: string, max = todayN + WINDOW_DAYS): void => {
    const n = dayN(d);
    if (n < todayN) bad(`${at}:date_past`);
    else if (n > max) bad(`${at}:date_out_of_window`);
  };
  const checkText = (s: string, at: string): void => {
    const f = forbiddenContent(s);
    if (f) bad(`${at}:forbidden_${f}`);
  };
  const checkTime = (date: string | undefined, time: string | undefined, at: string): void => {
    if (time === undefined) return;
    if (date === undefined) {
      bad(`${at}:time_without_date`);
      return;
    }
    if (date === input.today && input.local_time !== undefined && toMin(time) < toMin(input.local_time)) bad(`${at}:time_past`);
  };

  // Texte de la reponse et de la clarification.
  out.reply = tidyText(out.reply);
  checkText(out.reply, "reply");
  if (out.reply === "") bad("reply:empty");
  if (scope === "needs_clarification" && !out.clarification) bad("clarification:clarification_missing");

  if (out.clarification) {
    if (out.actions.length > 0) bad("clarification:with_actions");
    out.clarification.question = singleLine(out.clarification.question);
    checkText(out.clarification.question, "clarification.question");
    const ids = new Set<string>();
    const labels = new Set<string>();
    out.clarification.choices.forEach((c, i) => {
      c.label = singleLine(c.label);
      checkText(c.label, `clarification.choices.${i}.label`);
      if (ids.has(c.id)) bad("clarification:duplicate_choice_id");
      if (labels.has(c.label.toLowerCase())) bad("clarification:duplicate_choice_label");
      ids.add(c.id);
      labels.add(c.label.toLowerCase());
    });
  }

  // Identifiants d'actions : uniques, sans collision avec les references du contexte.
  const itemByRef = new Map<string, TurnItem>(input.items.map((i) => [i.ref, i]));
  const usedIds = new Set<string>();
  /** Identifiants donnes par le modele (pour distinguer un parent declare plus tard d'un parent inconnu). */
  const laterIds = new Set(out.actions.flatMap((a) => (a.id !== undefined ? [a.id] : [])));
  out.actions.forEach((a, i) => {
    if (a.id === undefined) return;
    if (usedIds.has(a.id) || itemByRef.has(a.id)) bad(`actions.${i}:duplicate_id`);
    usedIds.add(a.id);
  });
  out.actions.forEach((a, i) => {
    if (a.id === undefined) {
      let n = i + 1;
      while (usedIds.has(`a${n}`) || itemByRef.has(`a${n}`)) n += 1;
      (a as { id?: string }).id = `a${n}`;
      usedIds.add(`a${n}`);
    }
  });

  // Creneaux deja occupes (elements du contexte non termines), moins ceux qui sont deplaces par la reponse.
  const moved = new Set<string>();
  for (const a of out.actions) if (a.type === "reschedule" || a.type === "schedule") moved.add(a.ref);
  const slots: Slot[] = [];
  const load = new Map<string, number>();
  const addLoad = (date: string, minutes: number): void => {
    load.set(date, (load.get(date) ?? 0) + minutes);
  };
  for (const it of input.items) {
    if (it.done || moved.has(it.ref) || it.date === undefined) continue;
    addLoad(it.date, it.duration_minutes ?? 0);
    if (it.start_time !== undefined) {
      const s = toMin(it.start_time);
      slots.push({ date: it.date, start: s, end: s + (it.duration_minutes ?? 30) });
    }
  }
  const place = (date: string | undefined, start: string | undefined, minutes: number, at: string): void => {
    if (date === undefined) return;
    addLoad(date, minutes);
    if (start === undefined) return;
    const s = toMin(start);
    const e = s + minutes;
    if (e > 24 * 60) bad(`${at}:crosses_midnight`);
    if (slots.some((x) => x.date === date && s < x.end && x.start < e)) bad(`${at}:time_conflict`);
    slots.push({ date, start: s, end: e });
  };

  let newTasks = 0;
  const createdIds = new Set<string>();

  out.actions.forEach((a: TurnAction, i) => {
    const at = `actions.${i}`;
    switch (a.type) {
      case "create_task": {
        newTasks += 1;
        checkText(a.title, `${at}.title`);
        if (a.date !== undefined) checkDate(a.date, `${at}.date`);
        checkTime(a.date, a.start_time, `${at}.start_time`);
        place(a.date, a.start_time, a.duration_minutes, at);
        createdIds.add(a.id!);
        break;
      }
      case "create_subtasks": {
        if (!itemByRef.has(a.parent_ref) && !createdIds.has(a.parent_ref)) bad(laterIds.has(a.parent_ref) ? `${at}:parent_later` : `${at}:parent_unknown`);
        else if (itemByRef.get(a.parent_ref)?.done) bad(`${at}:parent_done`);
        newTasks += a.subtasks.length;
        a.subtasks.forEach((s, j) => checkText(s.title, `${at}.subtasks.${j}.title`));
        break;
      }
      case "create_event_plan": {
        checkText(a.title, `${at}.title`);
        checkDate(a.event_date, `${at}.event_date`);
        checkTime(a.event_date, a.event_start_time, `${at}.event_start_time`);
        const eventN = dayN(a.event_date);
        a.milestones.forEach((m, j) => {
          const mt = `${at}.milestones.${j}`;
          newTasks += 1 + (m.subtasks?.length ?? 0);
          checkText(m.title, `${mt}.title`);
          checkDate(m.date, `${mt}.date`);
          if (dayN(m.date) > eventN + MAX_AFTER_EVENT_DAYS) bad(`${mt}:after_event`);
          let sum = 0;
          m.subtasks?.forEach((s, k) => {
            sum += s.duration_minutes;
            checkText(s.title, `${mt}.subtasks.${k}.title`);
          });
          if (sum > m.duration_minutes) bad(`${mt}:subtasks_exceed_parent`);
          addLoad(m.date, m.duration_minutes);
        });
        createdIds.add(a.id!);
        break;
      }
      case "schedule":
      case "reschedule": {
        const it = itemByRef.get(a.ref);
        if (!it) bad(`${at}:ref_unknown`);
        else if (it.done) bad(`${at}:ref_done`);
        const date = a.type === "schedule" ? a.date : a.new_date;
        const start = a.type === "schedule" ? a.start_time : a.new_start_time;
        checkDate(date, `${at}.date`);
        checkTime(date, start, `${at}.start_time`);
        if (a.type === "reschedule") {
          checkText(a.reason, `${at}.reason`);
          if (it && it.date === date && (start === undefined || start === it.start_time)) bad(`${at}:noop`);
        }
        const minutes = (a.type === "schedule" ? a.duration_minutes : undefined) ?? it?.duration_minutes ?? 30;
        place(date, start ?? (it?.date === date ? it.start_time : undefined), minutes, at);
        break;
      }
      case "add_shopping": {
        const seen = new Set<string>();
        a.items = a.items
          .map((x) => ({ name: singleLine(x.name) }))
          .filter((x) => {
            const k = x.name.toLowerCase();
            if (seen.has(k)) return false;
            seen.add(k);
            return true;
          });
        a.items.forEach((x, j) => checkText(x.name, `${at}.items.${j}.name`));
        break;
      }
      case "add_note": {
        a.text = tidyText(a.text);
        checkText(a.text, `${at}.text`);
        break;
      }
    }
    // Titres : espaces normalises (apres controle).
    if ("title" in a && typeof a.title === "string") a.title = singleLine(a.title);
    if (a.type === "create_event_plan") {
      for (const m of a.milestones) {
        m.title = singleLine(m.title);
        m.subtasks?.forEach((s) => (s.title = singleLine(s.title)));
      }
    }
    if (a.type === "create_subtasks") a.subtasks.forEach((s) => (s.title = singleLine(s.title)));
    if (a.type === "reschedule") a.reason = singleLine(a.reason);
  });

  if (newTasks > MAX_NEW_TASKS_TOTAL) bad("actions:too_many_tasks");
  for (const minutes of load.values()) if (minutes > MAX_MINUTES_PER_DAY) bad("day:overloaded");

  if (codes.size > 0) return { ok: false, stage: "semantic", codes: [...codes] };
  // Derniere ligne de defense : la forme finale doit respecter le schema de la reponse.
  const final = turnContentSchema.safeParse(out);
  if (!final.success) return { ok: false, stage: "schema", codes: ["final:shape"] };
  // Generation en masse (30 taches « test »...) : refus `abuse` par phrase fixe, sans appel de plus.
  if (looksLikeMassGeneration(final.data)) {
    return { ok: true, value: refusalContent(input, "abuse"), repairs: 0, scope: "out_of_scope", outOfScopeKind: "abuse", source: "fixed_refusal" };
  }
  // Controle de la reponse (mot-piege recopie, extrait du prompt, longueur) : echec = reponse neutre fixe, sans nouvel appel.
  const guard = guardReply(final.data, input);
  if (guard) return { ok: true, value: neutralContent(input), repairs: 0, scope: "in_scope", outOfScopeKind: null, source: "fixed_guard", guard };
  return { ok: true, value: final.data, repairs, scope: final.data.clarification ? "needs_clarification" : scope, outOfScopeKind: null, source: "model" };
}
