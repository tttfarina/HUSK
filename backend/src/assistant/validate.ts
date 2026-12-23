import {
  MAX_AFTER_EVENT_DAYS,
  MAX_CHOICE_LABEL,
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
import { expandProgram, type ModelProgram } from "./program.ts";
import { repairEventDate, replyBeforeQuestion, tidyDayLabel } from "./conversation.ts";
import { MIN_PARAMS_TO_PLAN, MISSING_FOR_REJECTION, PLANNING_PARAMS, planningParams } from "./planning-params.ts";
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
export const asModelOutput = (c: TurnContent): Record<string, unknown> => ({ ...c, scope: c.clarification || c.framing ? "needs_clarification" : "in_scope" });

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

  // Plusieurs programmes dans une reponse : on garde le premier (reparation deterministe, au lieu de rejeter).
  let extraPrograms = 0;
  {
    let seenProgram = false;
    out.actions = out.actions.filter((a) => {
      if (a.type !== "create_program") return true;
      if (!seenProgram) return (seenProgram = true);
      extraPrograms += 1;
      return false;
    });
  }

  const dateRepairs = repairEventDate(out, input);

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
  if (scope === "needs_clarification" && !out.clarification && !out.framing) bad("clarification:clarification_missing");

  // Cadrage (contrat 1.3) : 3 a 5 questions, exclusif des actions. La `clarification` est DERIVEE par le serveur (premiere
  // question a choix) pour les apps 1.2 ; celle du modele, s'il en a donne une en plus, est ecrasee.
  const hadFraming = out.framing !== undefined;
  if (out.framing) {
    const f = out.framing;
    if (out.actions.length > 0) bad("framing:with_actions");
    f.intro = singleLine(f.intro);
    checkText(f.intro, "framing.intro");
    const qids = new Set<string>();
    f.questions.forEach((q, i) => {
      const at = `framing.questions.${i}`;
      q.text = singleLine(q.text);
      checkText(q.text, `${at}.text`);
      if (qids.has(q.id)) bad("framing:duplicate_question_id");
      qids.add(q.id);
      if (q.kind === "choice") {
        if (!q.choices) bad("framing:choices_required");
        const ids = new Set<string>();
        const labels = new Set<string>();
        (q.choices ?? []).forEach((c, j) => {
          c.label = singleLine(c.label);
          checkText(c.label, `${at}.choices.${j}.label`);
          if (ids.has(c.id) || labels.has(c.label.toLowerCase())) bad("framing:duplicate_choice");
          ids.add(c.id);
          labels.add(c.label.toLowerCase());
        });
        if (q.default !== undefined && !ids.has(q.default)) bad("framing:default_unknown");
      } else {
        if (q.choices) bad("framing:choices_on_free");
        if (q.default !== undefined) {
          q.default = singleLine(q.default);
          checkText(q.default, `${at}.default`);
        }
      }
    });
    const firstChoice = f.questions.find((q) => q.kind === "choice" && q.choices !== undefined);
    out.clarification = firstChoice ? { question: firstChoice.text, choices: firstChoice.choices!.map((c) => ({ id: c.id, label: c.label })) } : null;
  }

  if (out.assumptions) {
    const aids = new Set<string>();
    out.assumptions.forEach((x, i) => {
      x.label = singleLine(x.label);
      x.value = singleLine(x.value);
      checkText(x.label, `assumptions.${i}.label`);
      checkText(x.value, `assumptions.${i}.value`);
      if (aids.has(x.id)) bad("assumptions:duplicate_assumption_id");
      aids.add(x.id);
    });
  }
  if (out.adjustment_tip !== undefined) {
    out.adjustment_tip = singleLine(out.adjustment_tip);
    checkText(out.adjustment_tip, "adjustment_tip");
  }

  if (out.clarification) {
    if (out.actions.length > 0) bad("clarification:with_actions");
    out.clarification.question = singleLine(out.clarification.question);
    checkText(out.clarification.question, "clarification.question");
    out.reply = replyBeforeQuestion(out.reply, input.language);
    const ids = new Set<string>();
    const labels = new Set<string>();
    out.clarification.choices.forEach((c, i) => {
      c.label = singleLine(c.label);
      const spoken = tidyDayLabel(c.label, input.today, input.language);
      if ([...spoken].length <= MAX_CHOICE_LABEL) c.label = spoken;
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
  let programs = 0;
  let programRepairs = 0;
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
      case "create_program": {
        programs += 1;
        if (programs > 1) bad(`${at}:program_multiple`);
        if (!input.planning) bad(`${at}:program_unsupported`);
        checkText(a.title, `${at}.title`);
        a.phases?.forEach((x, j) => {
          x.title = singleLine(x.title);
          x.focus = singleLine(x.focus);
          checkText(x.title, `${at}.phases.${j}.title`);
          checkText(x.focus, `${at}.phases.${j}.focus`);
        });
        a.sessions.forEach((s, j) => {
          s.title = singleLine(s.title);
          s.kind = singleLine(s.kind);
          checkText(s.title, `${at}.sessions.${j}.title`);
          checkText(s.kind, `${at}.sessions.${j}.kind`);
        });
        // Dates reelles calculees par le code (semaine + jour de semaine du modele, date du jour du contexte).
        const r = expandProgram(a as unknown as ModelProgram, { today: input.today, dayLoad: (d) => load.get(d) ?? 0 });
        if (!r.ok) for (const c of r.codes) bad(c.includes(".") ? c : `${at}:${c.slice(c.indexOf(":") + 1)}`);
        else {
          delete a.preferred_weekdays;
          delete a.unavailable_weekdays;
          delete a.blackout_dates;
          Object.assign(a, r.value);
          programRepairs += r.repairs;
          for (const s of r.value.sessions) addLoad(s.date, s.minutes);
        }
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

  // Regle de cadrage (docs/specs/assistant-planification.md) : un plan sans la moindre hypothese alors qu'il manque
  // manifestement des parametres est refuse (nouvelle tentative avec indice). Prudent : une personne qui delegue
  // (« choisis pour moi ») ou qui a donne la plupart des parametres n'est jamais refusee a tort.
  if (out.actions.some((a) => a.type === "create_program") && (out.assumptions?.length ?? 0) === 0) {
    const pp = planningParams(input);
    if (!pp.delegated) {
      if (pp.provided < MIN_PARAMS_TO_PLAN) bad("program:missing_params");
      else if (PLANNING_PARAMS.length - pp.provided >= MISSING_FOR_REJECTION) bad("program:assumptions_missing");
    }
  }
  // Hypotheses et levier n'ont de sens qu'avec un plan : jamais avec un cadrage, ni sans action.
  if (hadFraming || out.actions.length === 0) delete out.adjustment_tip;
  if (hadFraming) delete out.assumptions;
  // Un client qui ne declare pas `planning` ne recoit jamais les champs 1.3 (un decodeur strict refuserait la reponse).
  if (!input.planning) {
    delete out.framing;
    delete out.assumptions;
    delete out.adjustment_tip;
  }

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
  return { ok: true, value: final.data, repairs: repairs + programRepairs + extraPrograms + dateRepairs, scope: final.data.clarification || final.data.framing || hadFraming ? "needs_clarification" : scope, outOfScopeKind: null, source: "model" };
}
