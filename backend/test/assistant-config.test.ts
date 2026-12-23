import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { buildApp } from "../src/http/bootstrap.ts";
import { loadConfig } from "../src/http/config.ts";
import { sanitizeLog } from "../src/http/logger.ts";
import { createOpenRouterClient } from "../src/openrouter/client.ts";
import { BASE_ENV, NOW, post, token, turnBody, grant, makeApp } from "./assistant-helpers.ts";
import { buildAssistantMessages } from "../src/assistant/prompt.ts";
import { input } from "./assistant-helpers.ts";
import { modelOutputJsonSchema } from "../src/contract/assistant.ts";

const KEY = "sk-test-dummy-key-0000";
/** Stockage Postgres factice (production : obligatoire). Valeurs de test, pas de vraie cle. */
const PG = { SUPABASE_URL: "https://projet-test.supabase.co", SUPABASE_SERVICE_ROLE_KEY: "service-key-de-test-0000" };

describe("configuration", () => {
  it("valeurs par defaut basses", () => {
    const { config } = loadConfig({});
    assert.equal(config.quota.maxAiCallsPerUserPerDay, 15);
    assert.equal(config.quota.maxCostUsdPerUserPerDay, 0.01);
    assert.equal(config.quota.maxCostUsdGlobalPerDay, 2);
    assert.equal(config.maxBodyBytes, 16384);
    assert.equal(config.requireHttps, false);
    assert.equal(loadConfig({ APP_ENV: "production", OPENROUTER_API_KEY_PROD: "p", ...PG }).config.requireHttps, true);
  });
  it("cle selon APP_ENV : DEV en developpement, PROD en production, jamais l'une a la place de l'autre", () => {
    const keys = { OPENROUTER_API_KEY_DEV: "dev-key", OPENROUTER_API_KEY_PROD: "prod-key", OPENROUTER_API_KEY: "ancienne", AI_API_KEY: "autre" };
    assert.equal(loadConfig({ ...keys }).secrets.aiApiKey, "dev-key");
    assert.equal(loadConfig({ ...keys, APP_ENV: "development" }).secrets.aiApiKey, "dev-key");
    assert.equal(loadConfig({ ...keys, ...PG, APP_ENV: "production" }).secrets.aiApiKey, "prod-key");
    assert.equal(loadConfig({ OPENROUTER_API_KEY_PROD: "prod-key" }).secrets.aiApiKey, undefined);
    assert.equal(loadConfig({ OPENROUTER_API_KEY: "ancienne", AI_API_KEY: "autre" }).secrets.aiApiKey, undefined);
  });
  it("production : refuse de demarrer sans OPENROUTER_API_KEY_PROD, meme si la cle DEV ou l'ancienne existent ; sans fuite de valeur", () => {
    const env = { APP_ENV: "production", OPENROUTER_API_KEY_DEV: "valeur-dev-secrete", OPENROUTER_API_KEY: "valeur-ancienne" };
    assert.throws(() => loadConfig(env), (e: Error) => /OPENROUTER_API_KEY_PROD/.test(e.message) && !e.message.includes("valeur-"));
    assert.throws(() => buildApp(env), /OPENROUTER_API_KEY_PROD/);
    assert.throws(() => loadConfig({ APP_ENV: "staging" }), /APP_ENV/);
  });
  it("autres noms de variables : modele et URL", () => {
    const a = loadConfig({ AI_MODEL: "new/m", AI_BASE_URL: "https://o.example/v1", AI_FALLBACK_MODEL: "f/m" });
    assert.equal(a.config.ai.model, "new/m");
    assert.equal(a.config.ai.fallbackModel, "f/m");
    assert.equal(a.config.ai.baseUrl, "https://o.example/v1");
  });
  it("cles des jetons : le reglage explicite passe avant la variable injectee par Supabase", () => {
    const set = (kid: string) => JSON.stringify({ keys: [{ kty: "EC", kid }] });
    const kid = (env: Record<string, string>) => (loadConfig(env).secrets.jwks?.[0] as { kid?: string } | undefined)?.kid;
    assert.equal(kid({ SUPABASE_JWKS: set("injectee"), AUTH_JWKS: set("reglee") }), "reglee");
    assert.equal(kid({ SUPABASE_JWKS: set("injectee") }), "injectee");
  });
  it("les erreurs citent le nom des variables, jamais leur valeur", () => {
    const secretish = "valeur-secrete-xyz";
    try {
      loadConfig({ QUOTA_USER_CALLS_PER_DAY: secretish, AI_BASE_URL: `http://${secretish}.example`, ALLOWED_ORIGINS: secretish, SUPABASE_JWKS: secretish });
      assert.fail("devait echouer");
    } catch (e) {
      const m = (e as Error).message;
      assert.match(m, /QUOTA_USER_CALLS_PER_DAY/);
      assert.match(m, /AI_BASE_URL/);
      assert.ok(!m.includes(secretish));
    }
  });
  it("http autorise seulement pour localhost hors production", () => {
    assert.doesNotThrow(() => loadConfig({ AI_BASE_URL: "http://localhost:11434/v1" }));
    assert.doesNotThrow(() => loadConfig({ AI_BASE_URL: "http://127.0.0.1:8000/v1" }));
    assert.throws(() => loadConfig({ AI_BASE_URL: "http://ai.example.com/v1" }));
    assert.throws(() => loadConfig({ AI_BASE_URL: "http://localhost:11434/v1", APP_ENV: "production", OPENROUTER_API_KEY_PROD: "p", ...PG }));
    assert.throws(() => loadConfig({ AI_BASE_URL: "ftp://x" }));
  });
  it("origines CORS exactes uniquement", () => {
    assert.throws(() => loadConfig({ ALLOWED_ORIGINS: "https://a.example/chemin" }));
    assert.deepEqual(loadConfig({ ALLOWED_ORIGINS: "https://a.example, https://b.example" }).config.allowedOrigins, ["https://a.example", "https://b.example"]);
  });
});

describe("fournisseur interchangeable (API compatible OpenAI)", () => {
  const ok = JSON.stringify({ choices: [{ message: { content: "{}" } }], usage: { prompt_tokens: 1, completion_tokens: 1 } });
  const capture = () => {
    const seen: { url: string; headers: Record<string, string>; body: Record<string, any> }[] = [];
    const fetchImpl = (async (url: string, init: RequestInit) => {
      seen.push({ url, headers: init.headers as Record<string, string>, body: JSON.parse(init.body as string) });
      return new Response(ok, { status: 200 });
    }) as unknown as typeof fetch;
    return { seen, fetchImpl };
  };
  const msg = { model: "m", messages: buildAssistantMessages(input()), jsonSchema: modelOutputJsonSchema(), schemaName: "assistant_turn", maxTokens: 800 };

  it("OpenRouter : cle, usage.include et provider.require_parameters", async () => {
    const { seen, fetchImpl } = capture();
    await createOpenRouterClient({ apiKey: KEY, fetchImpl })(msg);
    assert.match(seen[0]!.url, /openrouter\.ai\/api\/v1\/chat\/completions$/);
    assert.equal(seen[0]!.headers.authorization, `Bearer ${KEY}`);
    assert.deepEqual(seen[0]!.body.usage, { include: true });
    assert.deepEqual(seen[0]!.body.provider, { require_parameters: true });
    assert.equal(seen[0]!.body.max_tokens, 800);
    assert.equal(seen[0]!.body.response_format.json_schema.name, "assistant_turn");
  });
  it("serveur local (Ollama/vLLM/llama.cpp) : http localhost, sans cle, sans champs OpenRouter", async () => {
    const { seen, fetchImpl } = capture();
    await createOpenRouterClient({ baseUrl: "http://localhost:11434/v1", allowInsecureHosts: ["localhost"], fetchImpl })(msg);
    assert.equal(seen[0]!.url, "http://localhost:11434/v1/chat/completions");
    assert.equal("authorization" in seen[0]!.headers, false);
    assert.equal("usage" in seen[0]!.body, false);
    assert.equal("provider" in seen[0]!.body, false);
  });
  it("http vers un hote distant refuse ; les protections restent (redirection refusee)", async () => {
    assert.throws(() => createOpenRouterClient({ baseUrl: "http://ai.example.com/v1" }));
    let redirect: string | undefined;
    const fetchImpl = (async (_u: string, init: RequestInit) => {
      redirect = init.redirect;
      return new Response(ok);
    }) as unknown as typeof fetch;
    await createOpenRouterClient({ apiKey: KEY, fetchImpl })(msg);
    assert.equal(redirect, "error");
  });
  it("buildApp : modele, URL et repli viennent de la configuration, l'appel passe par le client durci", async () => {
    const { seen, fetchImpl } = capture();
    const logs: unknown[] = [];
    const { app, deps } = buildApp({ ...BASE_ENV, AI_BASE_URL: "http://localhost:11434/v1", AI_MODEL: "llama3.1:8b", AI_FALLBACK_MODEL: "qwen2.5:7b", OPENROUTER_API_KEY_DEV: "" }, { fetchImpl, now: () => NOW, logger: { log: (f) => logs.push(f) } });
    await grant(deps);
    const res = await post(app, "/v1/assistant/turn", turnBody("Ajoute un truc demain"));
    assert.equal(seen[0]!.url, "http://localhost:11434/v1/chat/completions");
    assert.equal(seen[0]!.body.model, "llama3.1:8b");
    assert.equal(res.status, 502); // reponse « {} » : invalide, c'est le comportement attendu
    assert.equal(seen[1]!.body.model, "qwen2.5:7b"); // la nouvelle tentative utilise le modele de repli
  });
  it("la cle n'apparait ni dans les reponses, ni dans les journaux, ni dans les avertissements", async () => {
    const { seen, fetchImpl } = capture();
    const logs: unknown[] = [];
    const { app, deps, warnings } = buildApp(BASE_ENV, { fetchImpl, now: () => NOW, logger: { log: (f) => logs.push(f) } });
    await grant(deps);
    const res = await post(app, "/v1/assistant/turn", turnBody("Ajoute un truc demain"));
    const text = await res.text();
    assert.equal(seen[0]!.headers.authorization, `Bearer ${KEY}`);
    for (const blob of [text, JSON.stringify(logs), JSON.stringify(warnings), JSON.stringify([...res.headers])]) assert.ok(!blob.includes(KEY));
  });
  it("sans modele ou sans cle de jeton : avertissements et service ferme", async () => {
    const { warnings } = buildApp({}, {});
    assert.ok(warnings.some((w) => w.includes("AI_MODEL")));
    assert.ok(warnings.some((w) => w.includes("SUPABASE_JWT_SECRET")));
    const { app } = buildApp({ AI_MODEL: "m" }, { now: () => NOW });
    const r = await app.request("/v1/consents", { headers: { authorization: `Bearer ${token()}` } });
    assert.equal(r.status, 401);
  });
});

describe("journal sans contenu", () => {
  it("n'ecrit que des cles connues et des valeurs de type identifiant", () => {
    const s = sanitizeLog({ event: "request", status: 200, code: "Bonjour je m'appelle Paul", user: "abc123", reject_codes: "a.b:c,d", route: "/v1/x" } as never);
    assert.deepEqual(s, { event: "request", status: 200, user: "abc123", reject_codes: "a.b:c,d", route: "/v1/x" });
    assert.equal("message" in sanitizeLog({ event: "x", message: "secret" } as never), false);
  });
  it("aucun texte de la personne ni du modele dans les journaux d'un tour complet", async () => {
    const { app, deps, logs } = makeApp();
    await grant(deps);
    const text = "Mon message tres personnel sur Gertrude";
    await post(app, "/v1/assistant/turn", turnBody(text, {}, { items: [{ ref: "x1", kind: "task", title: "Titre confidentiel Zorglub" }] }));
    const all = JSON.stringify(logs);
    for (const s of ["Gertrude", "personnel", "Zorglub", "plombier", "Je te propose"]) assert.ok(!all.includes(s), s);
    assert.ok(logs.some((l) => l.tokens_in !== undefined && l.cost_usd !== undefined), "tokens et cout journalises");
  });
});
