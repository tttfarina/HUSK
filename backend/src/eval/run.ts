import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";
import { loadBank, SCHEMA_VERSION, type Bank } from "../contract/bank.ts";
import { createOpenRouterClient, DEFAULT_BASE_URL, type ModelCaller } from "../openrouter/client.ts";
import { buildMessages, PROMPT_VERSION } from "../openrouter/prompt.ts";
import { requestSchema } from "../contract/request.ts";
import { analyzeGoal } from "../service/analyze.ts";
import { CASES, type EvalCase } from "./cases.ts";
import { formatTable, summarize, toRow, type ModelSummary, type Row } from "./metrics.ts";
import { createMockCaller, MOCK_MODELS, MOCK_PRICES } from "./mock.ts";
import { evaluateCompletionWithoutAi, formatCompletionEval } from "./completion.ts";
import { costOf, fetchPublicPrices, loadPriceFile, type Price } from "./pricing.ts";

const MAX_OUTPUT_TOKENS = 700;

export interface EvalOptions {
  models: string[];
  cases: EvalCase[];
  bank: Bank;
  call: ModelCaller;
  prices: Map<string, Price>;
  /** Nombre maximal d'appels (tous modeles confondus). */
  limit: number;
  /** Plafond de cout cumule en USD ; l'execution s'arrete avant de le depasser (pire cas inclus). */
  maxCostUsd: number;
  allowUnpriced: boolean;
  keepRaw: boolean;
  log: (line: string) => void;
}

export interface EvalResult {
  rows: Row[];
  summaries: ModelSummary[];
  prechecks: { total: number; passed: number };
  stoppedBy: "done" | "limit" | "cost";
  spentUsd: number;
  skippedModels: string[];
}

export async function runEval(o: EvalOptions): Promise<EvalResult> {
  const rows: Row[] = [];
  const skipped: string[] = [];
  const active = o.models.filter((m) => {
    if (o.prices.has(m) || o.allowUnpriced) return true;
    skipped.push(m);
    o.log(`ATTENTION : prix inconnu pour ${m}, modele ignore (garde-fou de cout). Utiliser --prices ou --allow-unpriced.`);
    return false;
  });

  // Cas refuses avant tout appel : verifies une fois, sans cout.
  const prechecks = { total: 0, passed: 0 };
  const callCases: EvalCase[] = [];
  for (const c of o.cases) {
    if (!c.expectPrecheckRejection) {
      callCases.push(c);
      continue;
    }
    prechecks.total += 1;
    const r = requestSchema.safeParse({ schema_version: SCHEMA_VERSION, goal_text: c.text });
    if (!r.success) prechecks.passed += 1;
  }

  let calls = 0;
  let spent = 0;
  let stoppedBy: EvalResult["stoppedBy"] = "done";
  outer: for (const c of callCases) {
    for (const model of active) {
      if (calls >= o.limit) {
        stoppedBy = "limit";
        break outer;
      }
      // Pire cas du prochain appel : entree estimee + sortie maximale.
      const price = o.prices.get(model);
      if (price) {
        const req = requestSchema.parse({
          schema_version: SCHEMA_VERSION,
          goal_text: c.text,
          ...(c.declaredLevel !== undefined ? { declared_level: c.declaredLevel } : {}),
        });
        const promptChars = buildMessages(req, o.bank).reduce((s, m) => s + m.content.length, 0);
        const worst = Math.ceil(promptChars / 3) * price.input + MAX_OUTPUT_TOKENS * price.output;
        if (spent + worst > o.maxCostUsd) {
          stoppedBy = "cost";
          break outer;
        }
      }
      calls += 1;
      const report = await analyzeGoal(
        {
          schema_version: SCHEMA_VERSION,
          goal_text: c.text,
          ...(c.declaredLevel !== undefined ? { declared_level: c.declaredLevel } : {}),
        },
        o.bank,
        o.call,
        model,
        { maxAttempts: 1, keepRaw: o.keepRaw },
      );
      const cost = costOf(report.usage, price);
      spent += cost ?? 0;
      const row = toRow(model, c, report, cost);
      rows.push(row);
      o.log(`  ${model.padEnd(40)} ${c.id.padEnd(20)} ${row.status}${row.stage ? ` (${row.stage})` : ""}${row.relevant ? "" : " [non pertinent]"}`);
    }
  }
  const summaries = active.map((m) => summarize(m, rows.filter((r) => r.model === m)));
  return { rows, summaries, prechecks, stoppedBy, spentUsd: spent, skippedModels: skipped };
}

async function main(): Promise<void> {
  const { values } = parseArgs({
    options: {
      mock: { type: "boolean", default: false },
      limit: { type: "string" },
      "max-cost": { type: "string", default: "0.20" },
      models: { type: "string" },
      prices: { type: "string" },
      timeout: { type: "string", default: "20000" },
      "keep-raw": { type: "boolean", default: false },
      "allow-unpriced": { type: "boolean", default: false },
      out: { type: "string" },
    },
    strict: true,
  });
  const num = (v: string | undefined, name: string, fallback: number): number => {
    if (v === undefined) return fallback;
    const n = Number(v);
    if (!Number.isFinite(n) || n < 0) throw new Error(`option invalide : --${name}`);
    return n;
  };

  const bank = loadBank();
  const limit = num(values.limit, "limit", Number.POSITIVE_INFINITY);
  const maxCostUsd = num(values["max-cost"], "max-cost", 0.2);
  const log = (s: string) => console.log(s);

  let call: ModelCaller;
  let models: string[];
  let prices: Map<string, Price>;
  if (values.mock) {
    call = createMockCaller(bank);
    models = values.models ? values.models.split(",").map((s) => s.trim()).filter(Boolean) : [...MOCK_MODELS];
    prices = new Map(MOCK_PRICES);
  } else {
    const apiKey = process.env.OPENROUTER_API_KEY;
    if (!apiKey) {
      console.error("OPENROUTER_API_KEY absente. Creer backend/.env (voir README) puis lancer : npm run eval. Sans cle : npm run eval:mock");
      process.exit(2);
    }
    models = (values.models ?? process.env.OPENROUTER_MODELS ?? "").split(",").map((s) => s.trim()).filter(Boolean);
    if (models.length === 0) {
      console.error("Aucun modele : definir OPENROUTER_MODELS (liste separee par des virgules) ou passer --models.");
      process.exit(2);
    }
    const baseUrl = process.env.OPENROUTER_BASE_URL || DEFAULT_BASE_URL;
    call = createOpenRouterClient({ apiKey, baseUrl, timeoutMs: num(values.timeout, "timeout", 20000), maxTokens: MAX_OUTPUT_TOKENS });
    prices = new Map();
    try {
      for (const [k, v] of await fetchPublicPrices(models, { baseUrl })) prices.set(k, v);
    } catch (e) {
      log(`Prix publics non lus (${(e as Error).message}). Utiliser --prices fichier.json.`);
    }
    if (values.prices) for (const [k, v] of loadPriceFile(values.prices)) prices.set(k, v);
  }

  log(`Banc d'essai : ${models.length} modele(s), ${CASES.length} cas, prompt v${PROMPT_VERSION}, banque v${bank.version}${values.mock ? " (MOCK)" : ""}`);
  log(`Garde-fous : limite ${Number.isFinite(limit) ? limit : "aucune"} appels, cout max ${maxCostUsd} USD`);
  const result = await runEval({
    models,
    cases: CASES,
    bank,
    call,
    prices,
    limit,
    maxCostUsd,
    allowUnpriced: values["allow-unpriced"] ?? false,
    keepRaw: values["keep-raw"] ?? false,
    log,
  });

  log("");
  log(formatTable(result.summaries));
  log("");
  log(`Verifications avant appel (texte vide, trop long, donnee personnelle) : ${result.prechecks.passed}/${result.prechecks.total} refusees comme attendu`);
  log(`Cout cumule : ${result.spentUsd.toFixed(5)} USD. Arret : ${result.stoppedBy === "done" ? "tous les cas executes" : result.stoppedBy === "limit" ? "limite d'appels atteinte" : "plafond de cout atteint"}.`);

  const completionEval = await evaluateCompletionWithoutAi();
  log("");
  for (const line of formatCompletionEval(completionEval)) log(line);

  const dir = values.out ?? fileURLToPath(new URL("../../eval-results/", import.meta.url));
  mkdirSync(dir, { recursive: true });
  const file = join(dir, `${values.mock ? "mock" : "eval"}-${new Date().toISOString().replace(/[:.]/g, "-")}.json`);
  writeFileSync(
    file,
    JSON.stringify(
      {
        generatedAt: new Date().toISOString(),
        mock: values.mock,
        promptVersion: PROMPT_VERSION,
        bankVersion: bank.version,
        schemaVersion: SCHEMA_VERSION,
        options: { limit: Number.isFinite(limit) ? limit : null, maxCostUsd, keepRaw: values["keep-raw"] ?? false },
        stoppedBy: result.stoppedBy,
        spentUsd: result.spentUsd,
        skippedModels: result.skippedModels,
        prechecks: result.prechecks,
        completionWithoutAi: { ...completionEval, details: undefined },
        summaries: result.summaries,
        rows: result.rows,
      },
      null,
      2,
    ),
  );
  log(`Resultats : ${file}`);
}

if (import.meta.main) {
  main().catch((e) => {
    // Message seulement : jamais d'objet d'erreur complet (il pourrait contenir des en-tetes).
    console.error(`Echec : ${(e as Error).message}`);
    process.exit(1);
  });
}
