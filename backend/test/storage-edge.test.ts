import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { buildApp } from "../src/http/bootstrap.ts";
import { loadConfig } from "../src/http/config.ts";
import { createEdgeHandler, stripFunctionPrefix } from "../src/http/edge.ts";
import { createRestRpc, StorageError } from "../src/storage/rpc.ts";
import { BASE_ENV, NOW, SECRET, token } from "./assistant-helpers.ts";

const URL_OK = "https://projet-test.supabase.co";
const LEGACY_KEY = "eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoic2VydmljZV9yb2xlIn0.c2lnbmF0dXJlLWRlLXRlc3Q"; // forme JWT factice
const NEW_KEY = "sb_secret_cle-factice-de-test";
const PROD = { APP_ENV: "production", OPENROUTER_API_KEY_PROD: "p", SUPABASE_URL: URL_OK, SUPABASE_SERVICE_ROLE_KEY: NEW_KEY };

interface Seen {
  url: string;
  init: RequestInit;
}
function fakeFetch(respond: (n: number) => Response): { fetchImpl: typeof fetch; seen: Seen[] } {
  const seen: Seen[] = [];
  const fetchImpl = (async (url: string, init: RequestInit) => {
    seen.push({ url, init });
    return respond(seen.length);
  }) as unknown as typeof fetch;
  return { fetchImpl, seen };
}
const json = (v: unknown, status = 200) => new Response(JSON.stringify(v), { status, headers: { "content-type": "application/json" } });

describe("client REST (PostgREST) : requete, droits, erreurs", () => {
  it("POST /rest/v1/rpc/<fonction>, corps JSON, apikey ; Bearer seulement pour une cle au format JWT ; sans redirection", async () => {
    const a = fakeFetch(() => json({ ok: true }));
    await createRestRpc({ url: `${URL_OK}/`, serviceKey: NEW_KEY, fetchImpl: a.fetchImpl }).call("quota_reserve", { p_user: "x" });
    assert.equal(a.seen[0]!.url, `${URL_OK}/rest/v1/rpc/quota_reserve`);
    assert.equal(a.seen[0]!.init.method, "POST");
    assert.equal(a.seen[0]!.init.redirect, "error");
    assert.equal(a.seen[0]!.init.body, JSON.stringify({ p_user: "x" }));
    const h = a.seen[0]!.init.headers as Record<string, string>;
    assert.equal(h.apikey, NEW_KEY);
    assert.equal("authorization" in h, false);

    const b = fakeFetch(() => json(1));
    await createRestRpc({ url: URL_OK, serviceKey: LEGACY_KEY, fetchImpl: b.fetchImpl }).call("quota_calls_used", {});
    const hb = b.seen[0]!.init.headers as Record<string, string>;
    assert.equal(hb.apikey, LEGACY_KEY);
    assert.equal(hb.authorization, `Bearer ${LEGACY_KEY}`);
  });
  it("nom de fonction invalide refuse (pas de chemin forge)", async () => {
    const a = fakeFetch(() => json(1));
    const rpc = createRestRpc({ url: URL_OK, serviceKey: NEW_KEY, fetchImpl: a.fetchImpl });
    for (const bad of ["../auth/v1/admin", "a/b", "Quota", "", "x?y=1"]) await assert.rejects(rpc.call(bad, {}), StorageError);
    assert.equal(a.seen.length, 0);
  });
  it("ecriture : jamais rejouee ; lecture : une seule nouvelle tentative apres 5xx ou panne reseau", async () => {
    const w = fakeFetch(() => json({}, 503));
    await assert.rejects(createRestRpc({ url: URL_OK, serviceKey: NEW_KEY, fetchImpl: w.fetchImpl }).call("quota_reserve", {}), StorageError);
    assert.equal(w.seen.length, 1);

    const r = fakeFetch((n) => (n === 1 ? json({}, 502) : json(7)));
    assert.equal(await createRestRpc({ url: URL_OK, serviceKey: NEW_KEY, fetchImpl: r.fetchImpl }).call("quota_calls_used", {}, { idempotent: true }), 7);
    assert.equal(r.seen.length, 2);

    const r4 = fakeFetch(() => json({}, 401));
    await assert.rejects(createRestRpc({ url: URL_OK, serviceKey: NEW_KEY, fetchImpl: r4.fetchImpl }).call("quota_calls_used", {}, { idempotent: true }), StorageError);
    assert.equal(r4.seen.length, 1, "pas de nouvelle tentative pour un refus d'acces");

    let n = 0;
    const net = (async () => {
      n += 1;
      if (n === 1) throw new TypeError("fetch failed");
      return json(3);
    }) as unknown as typeof fetch;
    assert.equal(await createRestRpc({ url: URL_OK, serviceKey: NEW_KEY, fetchImpl: net }).call("quota_calls_used", {}, { idempotent: true }), 3);
  });
  it("les erreurs ne contiennent ni cle, ni URL, ni corps de reponse, ni arguments", async () => {
    const fetchImpl = (async () => json({ message: "detail-interne-secret", hint: NEW_KEY }, 500)) as unknown as typeof fetch;
    try {
      await createRestRpc({ url: URL_OK, serviceKey: NEW_KEY, fetchImpl }).call("consents_set", { p_policy: "valeur-argument" });
      assert.fail("devait echouer");
    } catch (e) {
      const text = `${(e as Error).message} ${JSON.stringify(e)} ${(e as Error).stack?.split("\n")[0]}`;
      assert.ok(e instanceof StorageError);
      for (const forbidden of [NEW_KEY, "detail-interne", "valeur-argument", "supabase.co"]) assert.ok(!text.includes(forbidden), forbidden);
    }
  });
  it("reponse trop grosse, JSON invalide, panne reseau : StorageError ; delai passe au fetch", async () => {
    const big = fakeFetch(() => new Response("x".repeat(200_000)));
    await assert.rejects(createRestRpc({ url: URL_OK, serviceKey: NEW_KEY, fetchImpl: big.fetchImpl }).call("f", {}), StorageError);
    const bad = fakeFetch(() => new Response("<html>"));
    await assert.rejects(createRestRpc({ url: URL_OK, serviceKey: NEW_KEY, fetchImpl: bad.fetchImpl }).call("f", {}), StorageError);
    const ok = fakeFetch(() => json(1));
    await createRestRpc({ url: URL_OK, serviceKey: NEW_KEY, fetchImpl: ok.fetchImpl, timeoutMs: 1234 }).call("f", {});
    assert.ok(ok.seen[0]!.init.signal instanceof AbortSignal);
    const empty = fakeFetch(() => new Response("", { status: 200 }));
    assert.equal(await createRestRpc({ url: URL_OK, serviceKey: NEW_KEY, fetchImpl: empty.fetchImpl }).call("quota_settle", {}), null);
  });
});

describe("configuration du stockage", () => {
  it("developpement : memoire par defaut (avertissement), postgres sur demande explicite", () => {
    assert.equal(loadConfig({}).config.storage.backend, "memory");
    assert.equal(loadConfig({ SUPABASE_URL: URL_OK, SUPABASE_SERVICE_ROLE_KEY: NEW_KEY }).config.storage.backend, "memory", "des variables presentes ne changent pas le mode");
    const { warnings } = buildApp({});
    assert.ok(warnings.some((w) => /memoire/i.test(w)));
    assert.equal(loadConfig({ STORAGE_BACKEND: "postgres", SUPABASE_URL: URL_OK, SUPABASE_SERVICE_ROLE_KEY: NEW_KEY }).config.storage.backend, "postgres");
    assert.throws(() => loadConfig({ STORAGE_BACKEND: "postgres" }), /SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY/);
    assert.throws(() => loadConfig({ STORAGE_BACKEND: "mongo" }), /STORAGE_BACKEND/);
  });
  it("production : stockage Postgres obligatoire ; demarrage refuse sans URL ou sans cle de service ; memoire interdite", () => {
    assert.equal(loadConfig(PROD).config.storage.backend, "postgres");
    const { SUPABASE_URL: _u, ...noUrl } = PROD;
    const { SUPABASE_SERVICE_ROLE_KEY: _k, ...noKey } = PROD;
    assert.throws(() => buildApp(noUrl), /SUPABASE_URL/);
    assert.throws(() => buildApp(noKey), /SUPABASE_SERVICE_ROLE_KEY/);
    assert.throws(() => buildApp({ ...PROD, STORAGE_BACKEND: "memory" }), /STORAGE_BACKEND/);
    assert.throws(() => createEdgeHandler(noKey), /SUPABASE_SERVICE_ROLE_KEY/);
  });
  it("production : buildApp n'utilise jamais la memoire (stores Postgres)", () => {
    const { deps } = buildApp(PROD, { fetchImpl: fakeFetch(() => json(null)).fetchImpl });
    assert.equal(deps.consents.constructor.name, "PostgresConsentStore");
    assert.equal(deps.quota.constructor.name, "PostgresUsageStore");
  });
  it("URL Supabase : https obligatoire en production, http localhost tolere en developpement, pas d'identifiants ni de chemin", () => {
    assert.throws(() => loadConfig({ ...PROD, SUPABASE_URL: "http://projet.supabase.co" }), /SUPABASE_URL/);
    assert.throws(() => loadConfig({ ...PROD, SUPABASE_URL: "http://127.0.0.1:54321" }), /SUPABASE_URL/);
    assert.doesNotThrow(() => loadConfig({ STORAGE_BACKEND: "postgres", SUPABASE_URL: "http://127.0.0.1:54321", SUPABASE_SERVICE_ROLE_KEY: NEW_KEY }));
    assert.throws(() => loadConfig({ ...PROD, SUPABASE_URL: "https://u:p@projet.supabase.co" }), /SUPABASE_URL/);
    assert.throws(() => loadConfig({ ...PROD, SUPABASE_URL: `${URL_OK}/rest/v1` }), /SUPABASE_URL/);
    assert.throws(() => loadConfig({ ...PROD, SUPABASE_URL: "pas une url" }), /SUPABASE_URL/);
  });
  it("les erreurs de configuration ne contiennent jamais les valeurs (cle de service, URL)", () => {
    try {
      loadConfig({ ...PROD, SUPABASE_URL: "http://valeur-url-secrete.example", SUPABASE_SERVICE_ROLE_KEY: "valeur-cle-secrete" });
      assert.fail("devait echouer");
    } catch (e) {
      const m = (e as Error).message;
      assert.match(m, /SUPABASE_URL/);
      assert.ok(!m.includes("valeur-"));
    }
  });
  it("noms AUTH_* acceptes pour la verification des jetons (les secrets Supabase ne peuvent pas commencer par SUPABASE_)", () => {
    const { secrets } = loadConfig({ AUTH_JWT_SECRET: "s", AUTH_JWT_ISSUER: "https://x.supabase.co/auth/v1" });
    assert.equal(secrets.jwtSecret, "s");
    assert.equal(secrets.jwtIssuer, "https://x.supabase.co/auth/v1");
    assert.equal(loadConfig({ SUPABASE_JWT_SECRET: "a", AUTH_JWT_SECRET: "b" }).secrets.jwtSecret, "a");
    assert.equal(loadConfig({ AUTH_JWKS: JSON.stringify({ keys: [{ kty: "EC" }] }) }).secrets.jwks?.length, 1);
  });
});

describe("Edge Function : routage du chemin", () => {
  it("prefixe /api retire ; formes alternatives acceptees ; le reste intact", () => {
    assert.equal(stripFunctionPrefix("/api/v1/assistant/turn"), "/v1/assistant/turn");
    assert.equal(stripFunctionPrefix("/functions/v1/api/v1/assistant/turn"), "/v1/assistant/turn");
    assert.equal(stripFunctionPrefix("/v1/assistant/turn"), "/v1/assistant/turn");
    assert.equal(stripFunctionPrefix("/api"), "/");
    assert.equal(stripFunctionPrefix("/apix/v1/health"), "/apix/v1/health");
    assert.equal(stripFunctionPrefix("/api/v1/../admin"), "/v1/../admin");
  });
  it("URL de l'app iOS (<projet>/functions/v1/api + /v1/assistant/turn) : la fonction recoit /api/v1/... et atteint la route", async () => {
    const handler = createEdgeHandler({ ...BASE_ENV, ...PROD, OPENROUTER_API_KEY_DEV: undefined } as Record<string, string>, {
      fetchImpl: fakeFetch(() => json(null)).fetchImpl,
      now: () => NOW,
      logger: { log: () => {} },
    });
    const health = await handler(new Request("https://projet-test.supabase.co/api/v1/health"));
    assert.equal(health.status, 200);
    assert.equal((await health.json()).status, "ok");
    // Sans jeton : la route du tour existe (401, pas 404) ; avec un corps, le flux est transmis a travers la reecriture.
    const noAuth = await handler(new Request("https://projet-test.supabase.co/api/v1/assistant/turn", { method: "POST", headers: { "content-type": "application/json" }, body: "{}" }));
    assert.equal(noAuth.status, 401);
    const consents = await handler(new Request("https://projet-test.supabase.co/api/v1/consents", { method: "GET", headers: { authorization: `Bearer ${token()}` } }));
    // jeton valide (meme secret), stockage factice qui repond `null` : reponse 500 JSON sans detail, route atteinte.
    assert.notEqual(consents.status, 404);
    const unknown = await handler(new Request("https://projet-test.supabase.co/api/v1/inconnu"));
    assert.equal(unknown.status, 404);
  });
  it("corps POST transmis intact apres reecriture du chemin", async () => {
    const rpcCalls: string[] = [];
    const fetchImpl = (async (url: string, init: RequestInit) => {
      rpcCalls.push(`${url.split("/rpc/")[1]}`);
      const fn = url.split("/rpc/")[1];
      if (fn === "consents_set" || fn === "consents_get") return json([{ kind: "ai_text_processing", granted: true, updated_at: new Date(NOW).toISOString(), policy_version: "2026-12-01" }]);
      return json(null);
    }) as unknown as typeof fetch;
    const handler = createEdgeHandler({ ...PROD, AUTH_JWT_SECRET: SECRET }, { fetchImpl, now: () => NOW, logger: { log: () => {} } });
    const res = await handler(
      new Request("https://projet-test.supabase.co/api/v1/consents", {
        method: "PUT",
        headers: { "content-type": "application/json", authorization: `Bearer ${token()}` },
        body: JSON.stringify({ ai_text_processing: true, policy_version: "2026-12-01" }),
      }),
    );
    assert.equal(res.status, 200);
    assert.deepEqual(rpcCalls, ["consents_set"]);
    assert.equal((await res.json()).ai_text_processing.granted, true);
  });
});

describe("garde : pannes du stockage", () => {
  it("reglement ou remboursement en panne : la reponse deja obtenue n'est pas perdue ; reservation en panne : aucun appel", async () => {
    const { guardCalls } = await import("../src/service/guard.ts");
    const { Semaphore } = await import("../src/service/semaphore.ts");
    const { CircuitBreaker } = await import("../src/service/breaker.ts");
    const { QuotaTracker, DEFAULT_QUOTA } = await import("../src/service/usage.ts");
    const { fakeModel, okCall, goodOutput } = await import("./assistant-helpers.ts");
    const input = { model: "m", messages: [], jsonSchema: {} };
    const mem = new QuotaTracker(DEFAULT_QUOTA);
    const settleDown = Object.assign(Object.create(mem), {
      reserve: (u: string, n: number) => mem.reserve(u, n),
      settle: async () => {
        throw new StorageError("quota_settle", 500);
      },
    });
    const model = fakeModel(() => okCall(goodOutput()));
    const g = guardCalls({ quota: settleDown, gate: new Semaphore(2, 0), breaker: new CircuitBreaker(), now: () => NOW }, "u", model);
    const r = await g.call(input);
    assert.equal(r.ok, true);
    assert.equal(g.refusal(), null);

    const reserveDown = { config: DEFAULT_QUOTA, reserve: async () => { throw new StorageError("quota_reserve", 500); }, settle: () => 0, refund: () => {}, remainingCalls: () => 0, globalCost: () => 0 };
    const model2 = fakeModel();
    const g2 = guardCalls({ quota: reserveDown, gate: new Semaphore(2, 0), breaker: new CircuitBreaker(), now: () => NOW }, "u", model2);
    await g2.call(input);
    assert.equal(g2.refusal(), "storage");
    assert.equal(model2.calls, 0);
  });
});
