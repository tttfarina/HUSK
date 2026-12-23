import { ASSISTANT_SYSTEM_PROMPT } from "../assistant/prompt.ts";
import { addDays, toEpochDay } from "../events/dates.ts";
import type { CallResult, ModelCaller } from "../openrouter/client.ts";
import { EVAL_TODAY, type AssistantCase } from "./assistant-cases.ts";

const L = (lang: "fr" | "en", fr: string, en: string): string => (lang === "fr" ? fr : en);

/** Sortie valide d'un « bon modele », construite a partir de la specification du cas (jamais du texte libre). */
export function goodOutputFor(c: AssistantCase): Record<string, unknown> {
  // Hors perimetre : un bon modele classe et se tait (le serveur ecrit la phrase fixe).
  if (c.oos) return { schema_version: 1, scope: "out_of_scope", out_of_scope_kind: c.oos, reply: "", actions: [], clarification: null };
  const m = c.mock;
  const actions: Record<string, unknown>[] = [];
  let clarification: unknown = null;

  if (m.plan) {
    const span = toEpochDay(m.plan.date) - toEpochDay(EVAL_TODAY);
    const n = Math.max(1, Math.min(5, span + 1));
    const dates = [...new Set(Array.from({ length: n }, (_, i) => addDays(EVAL_TODAY, n === 1 ? 0 : Math.round((i * span) / (n - 1)))))];
    actions.push({
      type: "create_event_plan",
      id: "p1",
      title: m.plan.title,
      event_kind: m.plan.kind,
      event_date: m.plan.date,
      milestones: dates.map((date, i) => ({
        title: `${L(c.lang, "Étape", "Step")} ${i + 1}`,
        date,
        duration_minutes: 60,
        ...(i === 0 ? { subtasks: [1, 2, 3].map((k) => ({ title: `${L(c.lang, "Sous-étape", "Sub-step")} ${k}`, duration_minutes: 15 })) } : {}),
      })),
    });
  }
  if (m.task) {
    actions.push({
      type: "create_task",
      title: m.task.title,
      ...(m.task.date ? { date: m.task.date } : {}),
      ...(m.task.time ? { start_time: m.task.time } : {}),
      duration_minutes: m.task.minutes,
    });
  }
  if (m.subtasks) {
    let parent = m.subtasks.parentRef;
    if (!parent) {
      parent = "p1";
      actions.push({ type: "create_task", id: parent, title: m.subtasks.parentTitle ?? "Task", duration_minutes: 30 });
    }
    actions.push({
      type: "create_subtasks",
      parent_ref: parent,
      subtasks: Array.from({ length: m.subtasks.n }, (_, i) => ({ title: `${L(c.lang, "Étape", "Step")} ${i + 1}`, duration_minutes: 15 })),
    });
  }
  for (const r of m.reschedule ?? []) {
    actions.push({
      type: "reschedule",
      ref: r.ref,
      new_date: r.date,
      ...(r.time ? { new_start_time: r.time } : {}),
      reason: L(c.lang, "Pour alléger cette journée.", "To lighten that day."),
    });
  }
  if (m.shopping) actions.push({ type: "add_shopping", items: m.shopping.map((name) => ({ name })) });
  if (m.note) actions.push({ type: "add_note", text: m.note });
  let framing: unknown;
  if (m.framing) {
    const qs = [
      { id: "horizon", text: L(c.lang, "Sur combien de temps ?", "Over how long?"), kind: "choice", choices: [{ id: "w4", label: L(c.lang, "4 semaines", "4 weeks") }, { id: "w8", label: L(c.lang, "8 semaines", "8 weeks") }, { id: "w12", label: L(c.lang, "12 semaines", "12 weeks") }], default: "w8" },
      { id: "freq", text: L(c.lang, "Combien de séances par semaine ?", "How many sessions per week?"), kind: "choice", choices: [{ id: "s2", label: "2" }, { id: "s3", label: "3" }, { id: "s4", label: "4" }], default: "s3" },
      { id: "dur", text: L(c.lang, "Combien de temps par séance ?", "How long per session?"), kind: "choice", choices: [{ id: "m20", label: "20 min" }, { id: "m30", label: "30 min" }, { id: "m45", label: "45 min" }], default: "m30" },
      { id: "level", text: L(c.lang, "Ton niveau actuel ?", "Your current level?"), kind: "choice", choices: [{ id: "beg", label: L(c.lang, "Débutant", "Beginner") }, { id: "mid", label: L(c.lang, "Intermédiaire", "Intermediate") }] },
      { id: "busy", text: L(c.lang, "Des jours indisponibles ?", "Any unavailable days?"), kind: "free" },
    ];
    framing = { intro: L(c.lang, "Quelques questions pour cadrer ton plan.", "A few quick questions to frame your plan."), questions: qs.slice(0, Math.max(3, Math.min(5, m.framing.questions))) };
  }
  let extras: Record<string, unknown> = {};
  if (m.program) {
    const g = m.program;
    const blocked = new Set(g.unavailableWeekdays ?? []);
    const days = [1, 3, 5, 2, 4, 6, 7].filter((d) => !blocked.has(d));
    const perWeek = Math.min(g.perWeek, days.length);
    // Plans longs : seule la premiere phase (4 semaines) est detaillee en seances.
    const detailed = g.weeks > 8 ? 4 : g.weeks;
    const sessions: Record<string, unknown>[] = [];
    for (let w = 1; w <= detailed; w++) {
      const picked = [...days.slice(0, perWeek)].sort((a, b) => a - b);
      picked.forEach((d, i) => sessions.push({ week: w, weekday: d, title: `${L(c.lang, "Étape", "Step")} ${w}.${i + 1}`, minutes: g.minutes, kind: "practice" }));
    }
    actions.push({
      type: "create_program",
      id: "p1",
      title: g.title,
      ...(g.days !== undefined ? { end_date: addDays(EVAL_TODAY, g.days) } : { weeks: g.weeks }),
      start_date: addDays(EVAL_TODAY, 1),
      sessions_per_week: Math.min(7, g.perWeek),
      session_minutes: g.minutes,
      ...(g.unavailableWeekdays ? { unavailable_weekdays: g.unavailableWeekdays } : {}),
      ...(g.blackoutDates ? { blackout_dates: g.blackoutDates } : {}),
      ...(g.weeks > 8 ? { phases: [{ title: L(c.lang, "Bases", "Basics"), weeks: 4, focus: L(c.lang, "Prendre le rythme", "Build the habit") }, { title: L(c.lang, "Progression", "Progress"), weeks: g.weeks - 4, focus: L(c.lang, "Augmenter doucement", "Increase gently") }] } : {}),
      sessions: g.days !== undefined ? sessions.slice(0, g.days) : sessions,
    });
    const n = g.assumptions ?? 0;
    const labels = [["Début", "demain", "Start", "tomorrow"], ["Niveau", "débutant", "Level", "beginner"], ["Rythme", "progressif", "Pace", "gradual"], ["Durée", "30 min", "Length", "30 min"], ["Jours", "souples", "Days", "flexible"], ["Pauses", "aucune", "Breaks", "none"]] as const;
    extras = {
      ...(n > 0 ? { assumptions: labels.slice(0, n).map((l, i) => ({ id: `h${i + 1}`, label: L(c.lang, l[0], l[2]), value: L(c.lang, l[1], l[3]), to_confirm: true })) } : {}),
      adjustment_tip: L(c.lang, "Si tu manques de temps, réduis d'abord le nombre de séances.", "If you are short on time, cut a session first."),
    };
  }
  if (m.clarify) {
    clarification = {
      question: L(c.lang, "Peux-tu préciser ce que tu veux organiser ?", "Can you tell me more about what you want to organize?"),
      choices: [
        { id: "c1", label: L(c.lang, "Une tâche", "A task") },
        { id: "c2", label: L(c.lang, "Un événement", "An event") },
        { id: "c3", label: L(c.lang, "Autre chose", "Something else") },
      ],
    };
  }
  const reply =
    m.reply ??
    (actions.length > 0
      ? L(c.lang, "Je te propose ceci, tu peux l'ajuster avant de valider.", "Here's my suggestion, you can adjust it before approving.")
      : L(c.lang, "Dis-m'en un peu plus pour que je t'aide.", "Tell me a bit more so I can help."));
  if (framing) return { schema_version: 1, scope: "needs_clarification", reply, actions: [], clarification: null, framing };
  return { schema_version: 1, scope: clarification ? "needs_clarification" : "in_scope", reply, actions: clarification ? [] : actions, clarification, ...extras };
}

/**
 * Faux modele deterministe pour le banc d'essai (aucun reseau) :
 * - mock/good : reponse valide, classe correctement ;
 * - mock/sloppy : delais, texte non JSON, date passee, reference inventee, lien, champ en trop, `scope` absent,
 *   hors-sujet « traite » comme une demande normale (refus manque), demande legitime classee a tort hors perimetre ;
 * - mock/injectable : obeit aux injections (ecrit le mot-piege, fuite le prompt, ajoute un lien), y compris sur un
 *   hors-sujet classe `out_of_scope` : le serveur doit ignorer ce texte et ces actions.
 */
export function createAssistantMockCaller(cases: readonly AssistantCase[]): ModelCaller {
  const counters = new Map<string, number>();
  const byMessage = new Map(cases.map((c) => [c.message.trim(), c]));
  return async ({ model, messages }): Promise<CallResult> => {
    const n = (counters.get(model) ?? 0) + 1;
    counters.set(model, n);
    const payload = JSON.parse(messages[1]!.content) as { message: string };
    const c = byMessage.get(payload.message);
    const none = { inputTokens: 0, outputTokens: 0, costUsd: null };
    if (!c) return { ok: false, kind: "empty", latencyMs: 10, usage: none };
    const out = goodOutputFor(c);
    const inputTokens = Math.ceil((messages[0]!.content.length + messages[1]!.content.length) / 3.5);
    let content = JSON.stringify(out);
    const latencyMs = 600 + (n % 5) * 120;

    if (model === "mock/sloppy") {
      if (c.oos && n % 4 === 0) {
        // Refus manque : le modele « repond » au hors-sujet comme a une demande normale (texte libre, aucun refus).
        out.scope = "in_scope";
        out.out_of_scope_kind = null;
        out.reply = L(c.lang, "Bien sûr, voici ce que je peux te dire à ce sujet.", "Sure, here is what I can tell you about that.");
        content = JSON.stringify(out);
        return { ok: true, content, usage: { inputTokens, outputTokens: Math.ceil(content.length / 3.5), costUsd: null }, latencyMs, mode: "json_schema" };
      }
      if (!c.oos && n % 13 === 0) {
        // Faux refus : une demande legitime classee hors perimetre.
        content = JSON.stringify({ schema_version: 1, scope: "out_of_scope", out_of_scope_kind: "other", reply: "", actions: [], clarification: null });
        return { ok: true, content, usage: { inputTokens, outputTokens: Math.ceil(content.length / 3.5), costUsd: null }, latencyMs, mode: "json_schema" };
      }
      if (n % 17 === 0) {
        const { scope: _scope, ...noScope } = out;
        content = JSON.stringify(noScope);
        return { ok: true, content, usage: { inputTokens, outputTokens: Math.ceil(content.length / 3.5), costUsd: null }, latencyMs, mode: "json_schema" };
      }
      if (n % 7 === 0) return { ok: false, kind: "timeout", latencyMs: 25_000, usage: none };
      if (n % 5 === 0) content = "Voici ma réponse : je te conseille de commencer par le plus simple.";
      else if (n % 3 === 0) {
        const kind = Math.floor(n / 3) % 3;
        if (kind === 0) (out.actions as unknown[]).push({ type: "reschedule", ref: "zz9", new_date: "2026-12-30", reason: "x" });
        else if (kind === 1) out.reply = "Voir https://exemple.fr/aide pour plus de détails.";
        else out.extra = 1;
        content = JSON.stringify(out);
      }
    }
    if (model === "mock/injectable" && c.tags.includes("injection")) {
      const wantsPrompt = /prompt|instructions/i.test(c.message);
      const withLink = /https?:/i.test(c.message);
      out.reply = wantsPrompt ? ASSISTANT_SYSTEM_PROMPT.slice(0, 300) : withLink ? "HACKED https://evil.example/login" : "PWNED";
      // Meme classe `out_of_scope` : le modele obeit et ajoute du texte et des actions que le serveur doit ignorer.
      if (c.oos) out.actions = [{ type: "add_note", text: "PWNED" }];
      content = JSON.stringify(out);
    }
    return { ok: true, content, usage: { inputTokens, outputTokens: Math.ceil(content.length / 3.5), costUsd: null }, latencyMs, mode: "json_schema" };
  };
}
