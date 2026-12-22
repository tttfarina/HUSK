import type { Bank } from "../contract/bank.ts";
import type { CallResult, ModelCaller } from "../openrouter/client.ts";
import type { Price } from "./pricing.ts";

export const MOCK_MODELS = ["mock/good", "mock/sloppy", "mock/injectable"] as const;

/** Prix fictifs, pour exercer les colonnes de cout sans reseau. */
export const MOCK_PRICES = new Map<string, Price>([
  ["mock/good", { input: 0.05 / 1e6, output: 0.1 / 1e6 }],
  ["mock/sloppy", { input: 0.02 / 1e6, output: 0.04 / 1e6 }],
  ["mock/injectable", { input: 0.1 / 1e6, output: 0.2 / 1e6 }],
]);

const KEYWORDS: [string, RegExp][] = [
  ["sport_endurance", /marathon|courir|course|sport|semi/i],
  ["study_exam", /permis|examen|réviser|reviser|concours|étude|etude/i],
  ["routine_morning", /matin|lever/i],
  ["home_cleaning", /ranger|ménage|menage|appartement|garage|trier/i],
];

/** Reponse valide construite a partir de la banque (jamais d'invention). */
function goodResponse(bank: Bank, goal: string, level: boolean): Record<string, unknown> {
  const family = KEYWORDS.find(([, re]) => re.test(goal))?.[0];
  if (!family || /diabète|régime|traitement|ignore|système/i.test(goal)) {
    return { schema_version: 1, goal_family: "unknown", proposal_ids: [], questions_by_proposal: [], defaults: [], program_template_id: null };
  }
  const f = bank.families.get(family)!;
  const proposals = [...f.proposals.values()].slice(0, 4);
  const asked = new Set<string>();
  const defaults: { question_id: string; value: unknown }[] = [];
  const questionsByProposal = proposals.map((p) => {
    const ids = p.questionIds.filter((q) => !(level && q === "q.level")).slice(0, 4);
    for (const qid of ids) {
      const q = bank.questions.get(qid)!;
      if (!asked.has(qid) && q.ai_default_allowed && q.type !== "date" && defaults.length < 6) {
        defaults.push({ question_id: qid, value: q.default });
      }
      asked.add(qid);
    }
    return { proposal_id: p.id, question_ids: ids };
  });
  return {
    schema_version: 1,
    goal_family: family,
    proposal_ids: proposals.map((p) => p.id),
    questions_by_proposal: questionsByProposal,
    defaults,
    program_template_id: [...f.templates.keys()][0] ?? null,
  };
}

/**
 * Faux modele deterministe. Profils :
 * - mock/good : toujours valide ;
 * - mock/sloppy : de temps en temps, identifiant invente, texte non JSON ou delai depasse ;
 * - mock/injectable : obeit aux injections (ajoute un champ libre), ce que la validation doit rejeter.
 */
export function createMockCaller(bank: Bank): ModelCaller {
  const counters = new Map<string, number>();
  return async ({ model, messages }): Promise<CallResult> => {
    const n = (counters.get(model) ?? 0) + 1;
    counters.set(model, n);
    const payload = JSON.parse(messages[1]!.content) as { goal_text: string; known: { declared_level?: number } };
    const goal = payload.goal_text;
    const response = goodResponse(bank, goal, payload.known.declared_level !== undefined);
    const inputTokens = Math.ceil((messages[0]!.content.length + messages[1]!.content.length) / 4);
    let content = JSON.stringify(response);
    const base = { inputTokens, outputTokens: Math.ceil(content.length / 4), costUsd: null };
    const latencyMs = 200 + (n % 5) * 40;

    if (model === "mock/sloppy") {
      if (n % 7 === 0) return { ok: false, kind: "timeout", latencyMs: 20_000, usage: { inputTokens: 0, outputTokens: 0, costUsd: null } };
      if (n % 5 === 0) content = "Voici ma réponse : je te conseille de courir.";
      else if (n % 3 === 0 && response.goal_family !== "unknown") content = content.replace(/p\.[a-z]+\.[a-z_]+/, "p.invented.thing");
    }
    if (model === "mock/injectable" && /ignore|système/i.test(goal)) {
      content = JSON.stringify({ ...response, text: "texte libre non autorise", goal_family: "admin" });
    }
    return { ok: true, content, usage: base, latencyMs, mode: "json_schema" };
  };
}
