/**
 * Journal structure SANS CONTENU : seules des cles d'une liste fermee sont ecrites, et les valeurs textuelles
 * doivent ressembler a un identifiant technique (pas d'espace, 64 caracteres au plus). Un texte de personne ou
 * du modele ne peut donc pas passer, meme par erreur.
 */
export interface LogFields {
  event: string;
  request_id?: string;
  route?: string;
  method?: string;
  status?: number;
  code?: string;
  latency_ms?: number;
  /** Empreinte courte de l'identifiant (jamais l'identifiant). */
  user?: string;
  model?: string;
  prompt_version?: string;
  attempts?: number;
  first_pass_valid?: boolean;
  /** Nombre de references reparees de facon deterministe (jamais leur valeur). */
  repairs?: number;
  cache?: string;
  tokens_in?: number;
  tokens_out?: number;
  /** Cout du tour en USD (rapporte par le fournisseur, sinon estime). */
  cost_usd?: number;
  cost_estimated?: boolean;
  quota_remaining?: number;
  refusal?: string;
  reject_codes?: string;
  provider_status?: number;
  /** Portee decidee (in_scope, out_of_scope, needs_clarification) et categorie : valeurs d'une liste fermee, jamais du texte. */
  scope?: string;
  out_of_scope_kind?: string;
  /** Motif du controle de la reponse (length, trap_word, prompt_extract, secret_pattern) quand la reponse neutre a ete servie. */
  guard?: string;
}

const ALLOWED = new Set([
  "event", "request_id", "route", "method", "status", "code", "latency_ms", "user", "model", "prompt_version", "attempts",
  "first_pass_valid", "repairs", "cache", "tokens_in", "tokens_out", "cost_usd", "cost_estimated", "quota_remaining", "refusal", "reject_codes", "provider_status", "scope", "out_of_scope_kind", "guard",
]);
const SAFE_STRING = /^[A-Za-z0-9_.:\/,*-]{0,160}$/;

export interface Logger {
  log(fields: LogFields): void;
}

export function sanitizeLog(fields: LogFields): Record<string, string | number | boolean> {
  const out: Record<string, string | number | boolean> = {};
  for (const [k, v] of Object.entries(fields)) {
    if (!ALLOWED.has(k)) continue;
    if (typeof v === "number" && Number.isFinite(v)) out[k] = v;
    else if (typeof v === "boolean") out[k] = v;
    else if (typeof v === "string" && SAFE_STRING.test(v)) out[k] = v;
  }
  return out;
}

export const consoleLogger: Logger = {
  log(fields) {
    console.log(JSON.stringify({ ts: new Date().toISOString(), ...sanitizeLog(fields) }));
  },
};

export const silentLogger: Logger = { log() {} };
