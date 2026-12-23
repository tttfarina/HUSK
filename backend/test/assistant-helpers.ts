import { createHmac } from "node:crypto";
import { buildApp } from "../src/http/bootstrap.ts";
import type { LogFields } from "../src/http/logger.ts";
import type { CallResult, ModelCaller } from "../src/openrouter/client.ts";
import type { TurnInput } from "../src/contract/assistant.ts";

export const SECRET = "test-only-jwt-secret-not-a-real-one";
export const USER = "11111111-1111-4111-8111-111111111111";
export const USER2 = "22222222-2222-4222-8222-222222222222";
export const NOW = Date.UTC(2026, 11, 22, 15, 30); // 2026-12-22 15:30 UTC (mardi)
export const TODAY = "2026-12-22";

const b64 = (o: unknown): string => Buffer.from(JSON.stringify(o)).toString("base64url");

export function signHs256(claims: Record<string, unknown>, secret = SECRET, header: Record<string, unknown> = { alg: "HS256", typ: "JWT" }): string {
  const data = `${b64(header)}.${b64(claims)}`;
  return `${data}.${createHmac("sha256", secret).update(data).digest("base64url")}`;
}

export const token = (sub = USER, over: Record<string, unknown> = {}): string =>
  signHs256({ sub, aud: "authenticated", role: "authenticated", is_anonymous: true, exp: Math.floor(NOW / 1000) + 3600, ...over });

export function turnBody(message: string, over: Record<string, unknown> = {}, ctx: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    schema_version: 1,
    message,
    context: { today: TODAY, local_time: "15:30", timezone: "Europe/Paris", language: "fr", ...ctx },
    ...over,
  };
}

export const ITEMS = [
  { ref: "t1", kind: "task", title: "Appeler la banque", date: "2026-12-23", start_time: "10:00", duration_minutes: 15 },
  { ref: "t2", kind: "task", title: "Rapport trimestriel", date: "2026-12-23", duration_minutes: 120 },
  { ref: "t4", kind: "task", title: "Ranger le bureau", duration_minutes: 45 },
  { ref: "e1", kind: "event", title: "Dentiste", date: "2026-12-28", start_time: "09:00", duration_minutes: 45 },
];

/** Reponse valide de reference : une tache demain. */
export function goodOutput(over: Record<string, unknown> = {}): Record<string, unknown> {
  return {
    schema_version: 1,
    scope: "in_scope",
    reply: "Je te propose d'ajouter cette tache demain.",
    actions: [{ type: "create_task", title: "Appeler le plombier", date: "2026-12-23", start_time: "14:00", duration_minutes: 20 }],
    clarification: null,
    ...over,
  };
}

export const usage = { inputTokens: 900, outputTokens: 120, costUsd: 0.0002 };
export const okCall = (content: unknown): CallResult => ({
  ok: true,
  content: typeof content === "string" ? content : JSON.stringify(content),
  usage,
  latencyMs: 5,
  mode: "json_schema",
});

export interface FakeModel extends ModelCaller {
  calls: number;
  sent: string[];
  models: string[];
}
/** Faux modele : repond selon `script(n)` (n = numero d'appel, depuis 1) ; capture tout ce qui lui est envoye. */
export function fakeModel(script: (n: number) => CallResult | Promise<CallResult> = () => okCall(goodOutput())): FakeModel {
  const f = (async (input: Parameters<ModelCaller>[0]) => {
    f.calls += 1;
    f.sent.push(...input.messages.map((m) => m.content));
    f.models.push(input.model);
    return script(f.calls);
  }) as FakeModel;
  f.calls = 0;
  f.sent = [];
  f.models = [];
  return f;
}

export const BASE_ENV: Record<string, string> = {
  SUPABASE_JWT_SECRET: SECRET,
  AI_MODEL: "fake/model",
  AI_BASE_URL: "https://ai.example.test/v1",
  OPENROUTER_API_KEY_DEV: "sk-test-dummy-key-0000",
};

export function makeApp(env: Record<string, string> = {}, model: ModelCaller = fakeModel(), now: () => number = () => NOW) {
  const logs: LogFields[] = [];
  const built = buildApp({ ...BASE_ENV, ...env }, { modelCaller: model, now, logger: { log: (f) => logs.push(f) } });
  return { ...built, logs, model: model as FakeModel };
}

/** Accorde le consentement IA a un utilisateur directement dans le magasin. */
export async function grant(deps: ReturnType<typeof makeApp>["deps"], user = USER, version = "2026-12-01"): Promise<void> {
  await deps.consents.update(user, { ai_text_processing: true }, version, new Date(NOW).toISOString());
}

export async function post(app: ReturnType<typeof makeApp>["app"], path: string, body: unknown, headers: Record<string, string> = {}) {
  return app.request(path, {
    method: "POST",
    headers: { "content-type": "application/json", authorization: `Bearer ${token()}`, ...headers },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
}

export const input = (over: Partial<TurnInput> = {}): TurnInput => ({
  message: "Ajoute appeler le plombier demain a 14h",
  today: TODAY,
  local_time: "15:30",
  timezone: "Europe/Paris",
  language: "fr",
  tone: "neutral",
  items: ITEMS.map((i) => ({ ...i, done: false })) as TurnInput["items"],
  history: [],
  planning: true,
  droppedContext: 0,
  ...over,
});
