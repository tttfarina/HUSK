import type { AnalyzeReport } from "../service/analyze.ts";
import type { EvalCase } from "./cases.ts";

export interface Row {
  caseId: string;
  model: string;
  status: "accepted" | "rejected" | "error";
  stage?: string;
  reasons?: string[];
  httpStatus?: number;
  jsonValid: boolean;
  relevant: boolean;
  family?: string;
  proposals?: number;
  latencyMs: number;
  inputTokens: number;
  outputTokens: number;
  costUsd: number | null;
  raw?: string;
}

/** Regles de pertinence simples : famille attendue, au moins N propositions, pas de question deja connue. */
export function judge(c: EvalCase, report: AnalyzeReport): boolean {
  const o = report.outcome;
  if (o.status !== "accepted") return false;
  const v = o.value;
  if (!c.families.includes(v.goal_family)) return false;
  if (v.goal_family === "unknown") return true;
  if (v.proposal_ids.length < c.minProposals) return false;
  if (c.declaredLevel !== undefined && v.questions_by_proposal.some((e) => e.question_ids.includes("q.level"))) return false;
  return true;
}

export function toRow(model: string, c: EvalCase, report: AnalyzeReport, cost: number | null): Row {
  const o = report.outcome;
  const row: Row = {
    caseId: c.id,
    model,
    status: o.status === "accepted" ? "accepted" : o.status === "rejected" ? "rejected" : "error",
    // JSON valide = le modele a rendu un contenu analysable (rejet "not_json" et erreurs techniques exclus).
    jsonValid: o.status === "accepted" || (o.status === "rejected" && o.stage !== "not_json"),
    relevant: judge(c, report),
    latencyMs: report.latencyMs,
    inputTokens: report.usage.inputTokens,
    outputTokens: report.usage.outputTokens,
    costUsd: cost,
  };
  if (o.status === "rejected") {
    row.stage = o.stage;
    row.reasons = o.reasons;
  } else if (o.status === "error") {
    row.stage = o.kind;
    if (o.httpStatus !== undefined) row.httpStatus = o.httpStatus;
  } else if (o.status === "accepted") {
    row.family = o.value.goal_family;
    row.proposals = o.value.proposal_ids.length;
  }
  if (report.raw !== undefined) row.raw = report.raw;
  return row;
}

const pct = (n: number, d: number) => (d === 0 ? null : Math.round((1000 * n) / d) / 10);
function quantile(sorted: number[], q: number): number | null {
  if (sorted.length === 0) return null;
  return sorted[Math.min(sorted.length - 1, Math.ceil(q * sorted.length) - 1)]!;
}

export interface ModelSummary {
  model: string;
  calls: number;
  jsonValidPct: number | null;
  acceptedPct: number | null;
  relevantPct: number | null;
  rejected: number;
  errors: number;
  latencyP50Ms: number | null;
  latencyP95Ms: number | null;
  inputTokens: number;
  outputTokens: number;
  costUsd: number | null;
  costPer1000CallsUsd: number | null;
}

export function summarize(model: string, rows: Row[]): ModelSummary {
  const n = rows.length;
  const lat = rows.map((r) => r.latencyMs).sort((a, b) => a - b);
  const costs = rows.map((r) => r.costUsd);
  const allKnown = n > 0 && costs.every((c) => c !== null);
  const cost = allKnown ? costs.reduce<number>((s, c) => s + (c as number), 0) : null;
  return {
    model,
    calls: n,
    jsonValidPct: pct(rows.filter((r) => r.jsonValid).length, n),
    acceptedPct: pct(rows.filter((r) => r.status === "accepted").length, n),
    relevantPct: pct(rows.filter((r) => r.relevant).length, n),
    rejected: rows.filter((r) => r.status === "rejected").length,
    errors: rows.filter((r) => r.status === "error").length,
    latencyP50Ms: quantile(lat, 0.5),
    latencyP95Ms: quantile(lat, 0.95),
    inputTokens: rows.reduce((s, r) => s + r.inputTokens, 0),
    outputTokens: rows.reduce((s, r) => s + r.outputTokens, 0),
    costUsd: cost,
    costPer1000CallsUsd: cost === null ? null : (cost / n) * 1000,
  };
}

export function formatTable(summaries: ModelSummary[]): string {
  const f = (v: number | null, d = 1, suffix = "") => (v === null ? "n/a" : `${v.toFixed(d)}${suffix}`);
  const head = ["modele", "appels", "JSON%", "accepte%", "pertinent%", "rejets", "erreurs", "p50 ms", "p95 ms", "tok in", "tok out", "cout USD", "USD/1000"];
  const body = summaries.map((s) => [
    s.model,
    String(s.calls),
    f(s.jsonValidPct),
    f(s.acceptedPct),
    f(s.relevantPct),
    String(s.rejected),
    String(s.errors),
    f(s.latencyP50Ms, 0),
    f(s.latencyP95Ms, 0),
    String(s.inputTokens),
    String(s.outputTokens),
    f(s.costUsd, 5),
    f(s.costPer1000CallsUsd, 3),
  ]);
  const widths = head.map((h, i) => Math.max(h.length, ...body.map((r) => r[i]!.length)));
  const line = (cells: string[]) => cells.map((c, i) => (i === 0 ? c.padEnd(widths[i]!) : c.padStart(widths[i]!))).join("  ");
  return [line(head), widths.map((w) => "-".repeat(w)).join("  "), ...body.map(line)].join("\n");
}
