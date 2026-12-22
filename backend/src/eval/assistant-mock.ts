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
  return { schema_version: 1, scope: clarification ? "needs_clarification" : "in_scope", reply, actions: clarification ? [] : actions, clarification };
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
