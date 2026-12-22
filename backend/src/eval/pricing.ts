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

/** Fichier de prix local versionne (repli) : par defaut backend/prices.local.json. */
export const LOCAL_PRICE_FILE = new URL("../../prices.local.json", import.meta.url);

/**
 * Lit un fichier de prix et signale les modeles dont le prix n'est pas renseigne (valeur `null` ou absente).
 * Un fichier absent n'est pas une erreur.
 */
export function readLocalPrices(file: URL | string = LOCAL_PRICE_FILE): { prices: Map<string, Price>; unfilled: Set<string>; found: boolean } {
  let raw: string;
  try {
    raw = readFileSync(file, "utf8");
  } catch {
    return { prices: new Map(), unfilled: new Set(), found: false };
  }
  const json = JSON.parse(raw) as Record<string, { input_per_mtok_usd?: number | null; output_per_mtok_usd?: number | null } | string>;
  const prices = new Map<string, Price>();
  const unfilled = new Set<string>();
  for (const [model, p] of Object.entries(json)) {
    if (model.startsWith("_") || typeof p !== "object" || p === null) continue;
    if (typeof p.input_per_mtok_usd === "number" && typeof p.output_per_mtok_usd === "number" && p.input_per_mtok_usd >= 0 && p.output_per_mtok_usd >= 0) {
      prices.set(model, { input: p.input_per_mtok_usd / 1e6, output: p.output_per_mtok_usd / 1e6 });
    } else unfilled.add(model);
  }
  return { prices, unfilled, found: true };
}

/**
 * Prix des modeles, dans l'ordre : fichier explicite (`--prices`) > liste publique du fournisseur > fichier local versionne.
 * `notes` explique, pour chaque modele resté sans prix, POURQUOI (panne de lecture, absent de la liste, non renseigne).
 */
export async function resolvePrices(
  models: readonly string[],
  o: { baseUrl?: string; fetchImpl?: typeof fetch; localFile?: URL | string; overrideFile?: string },
): Promise<{ prices: Map<string, Price>; notes: Map<string, string>; publicError: string | null }> {
  const prices = new Map<string, Price>();
  const notes = new Map<string, string>();
  let publicError: string | null = null;
  let publicOk = false;
  try {
    const pub = await fetchPublicPrices(models, {
      ...(o.baseUrl ? { baseUrl: o.baseUrl } : {}),
      ...(o.fetchImpl ? { fetchImpl: o.fetchImpl } : {}),
    });
    publicOk = true;
    for (const [k, v] of pub) prices.set(k, v);
  } catch (e) {
    publicError = (e as Error).message;
  }
  const local = readLocalPrices(o.localFile);
  for (const m of models) {
    if (prices.has(m)) continue;
    const l = local.prices.get(m);
    if (l) {
      prices.set(m, l);
      continue;
    }
    const why: string[] = [];
    why.push(publicOk ? "absent de la liste publique des modeles (identifiant a verifier)" : `liste publique des prix illisible (${publicError})`);
    if (!local.found) why.push("fichier prices.local.json introuvable");
    else if (local.unfilled.has(m)) why.push("prix non renseigne dans prices.local.json");
    else why.push("modele absent de prices.local.json");
    notes.set(m, why.join(" ; "));
  }
  if (o.overrideFile) for (const [k, v] of loadPriceFile(o.overrideFile)) (prices.set(k, v), notes.delete(k));
  return { prices, notes, publicError };
}
