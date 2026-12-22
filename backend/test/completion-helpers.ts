import { readFileSync } from "node:fs";
import { loadCompletionBank } from "../src/contract/completions.ts";
import { loadRefinementBank } from "../src/contract/refinement.ts";
import { CompletionEngine } from "../src/completion/engine.ts";
import { bank as plans } from "./helpers.ts";

export const completions = loadCompletionBank(plans);
export const refinement = loadRefinementBank(completions);
export const engine = new CompletionEngine(completions);
export { plans };

const read = (rel: string) => JSON.parse(readFileSync(new URL(rel, import.meta.url), "utf8")) as any;
export const rawCompletions = () => read("../banks/completions.json");
export const rawRefinement = () => read("../banks/refinement.json");
export const completionCases = () => read("./fixtures/completion-cases.json");
export const vagueCases = () => read("./fixtures/vague-cases.json");
