import { readFileSync } from "node:fs";
import { DEFAULT_BASE_URL, type Usage } from "../openrouter/client.ts";

/** Prix en USD par jeton. */
export interface Price {
  input: number;
  output: number;
}

/**
 * Fichier optionnel de prix (prioritaire), par exemple backend/prices.json :
 * { "mistralai/mistral-nemo": { "input_per_mtok_usd": 0.02, "output_per_mtok_usd": 0.04 } }
 */
export function loadPriceFile(path: string): Map<string, Price> {
  const raw = JSON.parse(readFileSync(path, "utf8")) as Record<string, { input_per_mtok_usd: number; output_per_mtok_usd: number }>;
  const out = new Map<string, Price>();
  for (const [model, p] of Object.entries(raw)) {
    if (typeof p?.input_per_mtok_usd === "number" && typeof p?.output_per_mtok_usd === "number") {
      out.set(model, { input: p.input_per_mtok_usd / 1e6, output: p.output_per_mtok_usd / 1e6 });
    }
  }
  return out;
}

/** Lit les prix dans l'API publique des modeles (aucune cle envoyee). Retourne seulement les modeles demandes. */
export async function fetchPublicPrices(
  models: readonly string[],
  opts: { baseUrl?: string; fetchImpl?: typeof fetch; timeoutMs?: number } = {},
): Promise<Map<string, Price>> {
  const doFetch = opts.fetchImpl ?? fetch;
  const url = `${(opts.baseUrl ?? DEFAULT_BASE_URL).replace(/\/+$/, "")}/models`;
  const res = await doFetch(url, { signal: AbortSignal.timeout(opts.timeoutMs ?? 15_000) });
  if (!res.ok) throw new Error(`prix indisponibles (HTTP ${res.status})`);
  const json = (await res.json()) as { data?: { id?: string; pricing?: { prompt?: string; completion?: string } }[] };
  const wanted = new Set(models);
  const out = new Map<string, Price>();
  for (const m of json.data ?? []) {
    if (!m.id || !wanted.has(m.id)) continue;
    const input = Number(m.pricing?.prompt);
    const output = Number(m.pricing?.completion);
    if (Number.isFinite(input) && Number.isFinite(output) && input >= 0 && output >= 0) out.set(m.id, { input, output });
  }
  return out;
}

/** Cout rapporte par OpenRouter si disponible, sinon estimation a partir des prix, sinon null. */
export function costOf(usage: Usage, price: Price | undefined): number | null {
  if (usage.costUsd !== null) return usage.costUsd;
  if (!price) return null;
  return usage.inputTokens * price.input + usage.outputTokens * price.output;
}
