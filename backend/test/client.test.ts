import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { createOpenRouterClient } from "../src/openrouter/client.ts";

const KEY = "test-key-not-a-real-secret-123";
const input = { model: "vendor/model", messages: [{ role: "user" as const, content: "x" }], jsonSchema: { type: "object" } };

const envelope = (content: unknown, usage: object = { prompt_tokens: 10, completion_tokens: 5, cost: 0.0001 }) =>
  new Response(JSON.stringify({ choices: [{ message: { content } }], usage }), { status: 200 });

function client(fetchImpl: typeof fetch, timeoutMs = 1000) {
  return createOpenRouterClient({ apiKey: KEY, baseUrl: "https://example.test/api/v1", timeoutMs, fetchImpl });
}

describe("client OpenRouter (faux fetch)", () => {
  it("retourne le contenu et l'usage", async () => {
    const r = await client(async () => envelope('{"a":1}'))(input);
    assert.ok(r.ok);
    if (r.ok) {
      assert.equal(r.content, '{"a":1}');
      assert.equal(r.usage.inputTokens, 10);
      assert.equal(r.usage.costUsd, 0.0001);
      assert.equal(r.mode, "json_schema");
    }
  });

  it("envoie la cle seulement dans l'en-tete Authorization et demande la sortie structuree", async () => {
    let seen: { headers: Record<string, string>; body: any } | undefined;
    await client(async (_u, init) => {
      seen = { headers: init!.headers as Record<string, string>, body: JSON.parse(init!.body as string) };
      return envelope("{}");
    })(input);
    assert.equal(seen!.headers.authorization, `Bearer ${KEY}`);
    assert.equal(seen!.body.response_format.type, "json_schema");
    assert.equal(seen!.body.temperature, 0);
    assert.equal(JSON.stringify(seen!.body).includes(KEY), false);
  });

  it("replie sur json_object puis plain si le modele ne supporte pas la sortie structuree", async () => {
    const modes: string[] = [];
    const c = client(async (_u, init) => {
      const rf = JSON.parse(init!.body as string).response_format?.type ?? "plain";
      modes.push(rf);
      return rf === "plain" ? envelope("{}") : new Response("unsupported", { status: 400 });
    });
    const r = await c(input);
    assert.ok(r.ok);
    assert.deepEqual(modes, ["json_schema", "json_object", "plain"]);
    if (r.ok) assert.equal(r.mode, "plain");
    // Le repli est retenu pour les appels suivants.
    modes.length = 0;
    await c(input);
    assert.deepEqual(modes, ["plain"]);
  });

  it("delai depasse : kind timeout, sans attendre indefiniment", async () => {
    const hang: typeof fetch = (_u, init) =>
      new Promise((_res, rej) => init!.signal!.addEventListener("abort", () => rej(init!.signal!.reason)));
    const t0 = Date.now();
    const r = await client(hang, 60)(input);
    assert.equal(r.ok, false);
    if (!r.ok) assert.equal(r.kind, "timeout");
    assert.ok(Date.now() - t0 < 1500);
  });

  it("erreur reseau : kind network, sans detail", async () => {
    const r = await client(async () => {
      throw new TypeError(`fetch failed ${KEY}`);
    })(input);
    assert.equal(r.ok, false);
    if (!r.ok) {
      assert.equal(r.kind, "network");
      assert.equal(JSON.stringify(r).includes(KEY), false);
    }
  });

  it("HTTP 500 et 429 : kind http avec le code, sans le corps", async () => {
    for (const status of [500, 429]) {
      const r = await client(async () => new Response(`corps contenant ${KEY}`, { status }))(input);
      assert.equal(r.ok, false);
      if (!r.ok) {
        assert.equal(r.kind, "http");
        assert.equal(r.status, status);
        assert.equal(JSON.stringify(r).includes(KEY), false);
      }
    }
  });

  it("enveloppe non JSON : bad_envelope", async () => {
    const r = await client(async () => new Response("<html>oops</html>", { status: 200 }))(input);
    assert.equal(r.ok, false);
    if (!r.ok) assert.equal(r.kind, "bad_envelope");
  });

  it("contenu vide ou non texte : empty", async () => {
    for (const content of ["", "   ", null, [{ type: "text" }]]) {
      const r = await client(async () => envelope(content))(input);
      assert.equal(r.ok, false);
      if (!r.ok) assert.equal(r.kind, "empty");
    }
  });

  it("n'ecrit rien dans la console", async () => {
    const original = { log: console.log, error: console.error, warn: console.warn };
    const out: string[] = [];
    console.log = console.error = console.warn = (...a: unknown[]) => void out.push(a.join(" "));
    try {
      await client(async () => envelope("{}"))(input);
      await client(async () => new Response("x", { status: 500 }))(input);
    } finally {
      Object.assign(console, original);
    }
    assert.deepEqual(out, []);
  });
});
