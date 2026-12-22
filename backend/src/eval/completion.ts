import { readFileSync } from "node:fs";
import { loadBank } from "../contract/bank.ts";
import { loadCompletionBank } from "../contract/completions.ts";
import { loadRefinementBank } from "../contract/refinement.ts";
import { DecisionLadder, type LadderInput } from "../service/ladder.ts";

export interface CompletionEvalResult {
  phrases: number;
  /** Decisions de l'echelle sans IA (l'etape IA est desactivee : `fallback/ai_disabled` = aurait demande l'IA). */
  counts: Record<string, number>;
  resolvedWithoutAi: number;
  wouldNeedAi: number;
  rejectedInput: number;
  /** Part des phrases valides resolues sans IA (local, affinage, clarification). */
  shareWithoutAi: number;
  /** Decision de chaque phrase (texte tronque a 60 caracteres, pour relecture). */
  details: { text: string; kind: string }[];
}

const read = (rel: string) => JSON.parse(readFileSync(new URL(rel, import.meta.url), "utf8")) as any;

/**
 * Mesure la part de phrases resolues sans IA sur le jeu de cas du depot. Aucun appel reseau.
 * ATTENTION : le jeu de cas est un jeu de TEST (il contient des pieges et des phrases hors banque
 * ecrites expres) ; ce taux n'est pas une mesure de production. Il sert a detecter une regression.
 */
export async function evaluateCompletionWithoutAi(): Promise<CompletionEvalResult> {
  const plans = loadBank();
  const cb = loadCompletionBank(plans);
  const rb = loadRefinementBank(cb);
  const ladder = new DecisionLadder({ completions: cb, refinement: rb, plans });
  const cc = read("../../test/fixtures/completion-cases.json");
  const vague = read("../../test/fixtures/vague-cases.json");

  const inputs: LadderInput[] = [];
  for (const c of cc.completion) if (c.input.text.trim() !== "" && !c.input.context_family) inputs.push({ text: c.input.text, profile: c.input.profile });
  for (const c of cc.ladder) inputs.push(c.input);
  for (const c of vague.cases) inputs.push({ text: c.text, profile: c.profile, hour: c.hour, recent_family_ids: c.recent_family_ids });

  const details: CompletionEvalResult["details"] = [];
  for (const input of inputs) {
    const d = await ladder.decide(input);
    details.push({ text: input.text.slice(0, 60), kind: d.kind === "fallback" ? `fallback:${d.reason}` : d.kind });
  }
  const c = ladder.stats.counts;
  const resolved = c.local + c.refinement + c.clarification + c.cache;
  const valid = ladder.stats.total();
  return {
    phrases: inputs.length,
    counts: { ...c },
    resolvedWithoutAi: resolved,
    wouldNeedAi: details.filter((d) => d.kind === "fallback:ai_disabled").length,
    rejectedInput: c.invalid,
    shareWithoutAi: valid === 0 ? 1 : resolved / valid,
    details,
  };
}

export function formatCompletionEval(r: CompletionEvalResult): string[] {
  const pct = (x: number) => `${(x * 100).toFixed(1)} %`;
  return [
    `Echelle de decision sans IA (${r.phrases} phrases du jeu de cas, aucun appel reseau) :`,
    `  local ${r.counts.local}, affinage ${r.counts.refinement}, clarification ${r.counts.clarification}, repli ${r.counts.fallback} (dont ${r.wouldNeedAi} auraient demande l'IA), refuses a l'entree ${r.rejectedInput}`,
    `  Part resolue sans IA : ${pct(r.shareWithoutAi)} des phrases valides (objectif de production : au moins 90 %, a mesurer sur de vraies saisies ; ce jeu de test contient des pieges ecrits expres).`,
  ];
}
