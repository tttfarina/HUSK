import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";
import { ASSISTANT_PROMPT_VERSION } from "../assistant/prompt.ts";
import { runAssistantTurn } from "../assistant/turn.ts";
import { ASSISTANT_SCHEMA_VERSION, normalizeTurnRequest, turnRequestSchema, type TurnContent } from "../contract/assistant.ts";
import { createOpenRouterClient } from "../openrouter/client.ts";
import { DIALOGUES, answerFor, dialogueProblems, type Dialogue, type DialogueTurn } from "./dialogue-cases.ts";
import { EVAL_TODAY } from "./assistant-cases.ts";

/**
 * Banc de CONVERSATIONS completes : une personne simulee repond a chaque question (reponses prevues par sujet, sinon le
 * premier choix), jusqu'a la proposition. Mesure ce que le banc a un tour ne voit pas : questions repetees, information
 * redemandee, conversation sans fin, etapes creuses. Meme cle, meme modele et memes regles que le service (2 tentatives).
 *
 *   npm run eval:dialogues -- [--only id,id] [--max-cost 0.05]
 */
const MAX_TURNS = 8;

const { values } = parseArgs({ options: { only: { type: "string" }, "max-cost": { type: "string", default: "0.05" } } });
const apiKey = process.env.OPENROUTER_API_KEY_DEV;
if (!apiKey) {
  console.error("Cle API absente (OPENROUTER_API_KEY_DEV) : voir README.");
  process.exit(2);
}
const primary = (process.env.AI_MODELS ?? "qwen/qwen3-30b-a3b-instruct-2507").split(",")[0]!.trim();
const fallback = process.env.AI_FALLBACK_MODEL || "mistralai/mistral-nemo";
const call = createOpenRouterClient({ apiKey, baseUrl: process.env.AI_BASE_URL || process.env.OPENROUTER_BASE_URL || "https://openrouter.ai/api/v1", timeoutMs: 30000, maxTokens: 1600, allowInsecureHosts: [] });
const only = values.only?.split(",");
const maxCost = Number(values["max-cost"]);

function describe(v: TurnContent): string {
  const lines = v.actions.flatMap((a) => {
    if (a.type === "create_event_plan") return [`   [${a.title} — ${a.event_date}]`, ...a.milestones.map((m) => `   ${m.date}  ${m.title}${m.subtasks?.length ? ` (${m.subtasks.map((s) => s.title).join(" ; ")})` : ""}`)];
    if (a.type === "create_task") return [`   ${a.date ?? "sans date "}  ${a.title}`];
    if (a.type === "create_subtasks") return a.subtasks.map((s) => `      - ${s.title}`);
    if (a.type === "add_shopping") return [`   courses : ${a.items.map((i) => i.name).join(", ")}`];
    if (a.type === "add_note") return [`   note : ${a.text}`];
    return [`   ${a.type}`];
  });
  return lines.join("\n");
}

let spent = 0;
let bad = 0;
const results: unknown[] = [];
async function play(d: Dialogue): Promise<void> {
  const log: string[] = [];
  const history: DialogueTurn[] = [];
  let message = d.message;
  let final: TurnContent | undefined;
  let failure: string | undefined;
  let retries = 0;
  log.push(`\n== ${d.id}\n> ${message}`);
  for (let t = 0; t < MAX_TURNS; t++) {
    if (spent >= maxCost) {
      failure = "cost_limit";
      break;
    }
    const input = normalizeTurnRequest(
      turnRequestSchema.parse({
        schema_version: ASSISTANT_SCHEMA_VERSION,
        message,
        // Comme l'app actuelle : elle ne declare pas `planning`.
        context: { today: EVAL_TODAY, local_time: "09:00", timezone: "Europe/Paris", language: d.lang },
        ...(history.length > 0 ? { history: history.slice(-12) } : {}),
      }),
    );
    const r = await runAssistantTurn(input, call, { models: { primary, fallback } });
    spent += r.usage.costUsd ?? 0;
    retries += r.attempts - 1;
    if (r.outcome.status !== "accepted") {
      failure = r.attemptCodes.flat().join(" ") || r.outcome.status;
      break;
    }
    const v = r.outcome.value;
    history.push({ role: "user", text: message });
    if (r.outcome.scope === "out_of_scope") {
      failure = "false_refusal";
      break;
    }
    if (!v.clarification) {
      final = v;
      log.push(`  ${v.reply}\n${describe(v)}`);
      break;
    }
    const said = `${v.reply} ${v.clarification.question}`;
    history.push({ role: "assistant", text: said });
    message = answerFor(d, v.clarification.question, v.clarification.choices.map((c) => c.label));
    log.push(`  ${said}  [${v.clarification.choices.map((c) => c.label).join(" | ")}]\n> ${message}`);
  }
  const problems = failure ? [failure] : dialogueProblems(d, history, final);
  if (problems.length > 0) bad += 1;
  log.push(`  => ${problems.length === 0 ? "ok" : problems.join(", ")}${retries > 0 ? ` (${retries} nouvelle(s) tentative(s))` : ""}`);
  results.push({ id: d.id, problems, retries, history, final });
  console.log(log.join("\n"));
}
// Conversations independantes : jouees par groupes de 6.
const queue = DIALOGUES.filter((d) => !only || only.includes(d.id));
await Promise.all(Array.from({ length: 6 }, async () => {
  for (let d = queue.shift(); d; d = queue.shift()) await play(d);
}));
console.log(`\nPrompt v${ASSISTANT_PROMPT_VERSION}, ${primary} : ${results.length - bad}/${results.length} conversations sans defaut, ${spent.toFixed(4)} USD.`);
const dir = fileURLToPath(new URL("../../eval-results/", import.meta.url));
mkdirSync(dir, { recursive: true });
writeFileSync(join(dir, `dialogues-${new Date().toISOString().replace(/[:.]/g, "-")}.json`), JSON.stringify({ promptVersion: ASSISTANT_PROMPT_VERSION, model: primary, spentUsd: spent, results }, null, 2));
