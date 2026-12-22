import { readFileSync } from "node:fs";
import { loadCompletionBank } from "../src/contract/completions.ts";
import { loadEventBanks } from "../src/contract/events.ts";
import { loadRefinementBank } from "../src/contract/refinement.ts";
import { CompletionEngine } from "../src/completion/engine.ts";
import { bank as plans } from "./helpers.ts";

export const completions = loadCompletionBank(plans);
export const refinement = loadRefinementBank(completions);
export const eventBanks = loadEventBanks(plans);
export const engine = new CompletionEngine(completions);
export { plans };

const read = (rel: string) => JSON.parse(readFileSync(new URL(rel, import.meta.url), "utf8")) as any;
export const rawCompletions = () => read("../banks/completions.json");
export const rawRefinement = () => read("../banks/refinement.json");
export const completionCases = () => read("./fixtures/completion-cases.json");
export const vagueCases = () => read("./fixtures/vague-cases.json");
export const eventCases = () => read("./fixtures/events-cases.json");
export const rawEvents = () => read("../banks/events.json");
export const rawIdeas = () => read("../banks/ideas.json");
export const rawMessages = () => read("../banks/message-templates.json");
