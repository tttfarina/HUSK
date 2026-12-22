import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { REFUSED_CALL, runAssistantTurn } from "../src/assistant/turn.ts";
import { CircuitBreaker } from "../src/service/breaker.ts";
import { guardCalls } from "../src/service/guard.ts";
import { RateLimiter } from "../src/service/ratelimit.ts";
import { Semaphore } from "../src/service/semaphore.ts";
import { DEFAULT_QUOTA, QuotaTracker } from "../src/service/usage.ts";
import { fakeModel, goodOutput, input, okCall, USER } from "./assistant-helpers.ts";
import type { CallResult } from "../src/openrouter/client.ts";

const models = { primary: "m/primary", fallback: "m/fallback" };
const fail = (kind: "timeout" | "network" | "http" | "empty" | "bad_envelope", status?: number): CallResult => ({
  ok: false,
  kind,
  ...(status !== undefined ? { status } : {}),
  latencyMs: 10,
  usage: { inputTokens: 0, outputTokens: 0, costUsd: null },
});

describe("tour d'assistant : reessai unique", () => {
  it("valide du premier coup : un appel", async () => {
    const m = fakeModel();
    const r = await runAssistantTurn(input(), m, { models });
    assert.equal(r.outcome.status, "accepted");
    assert.equal(r.attempts, 1);
    assert.equal(r.acceptedAttempt, 1);
    assert.deepEqual(m.models, ["m/primary"]);
  });
  it("sortie invalide puis valide : une nouvelle tentative, avec les codes en indication et le modele de repli", async () => {
    const m = fakeModel((n) => (n === 1 ? okCall(goodOutput({ reply: "voir https://x.io" })) : okCall(goodOutput())));
    const r = await runAssistantTurn(input(), m, { models });
    assert.equal(r.outcome.status, "accepted");
    assert.equal(r.attempts, 2);
    assert.equal(r.acceptedAttempt, 2);
    assert.deepEqual(m.models, ["m/primary", "m/fallback"]);
    assert.match(m.sent[2]!, /rejected by the validator \(reply:forbidden_link\)/);
    assert.ok(!m.sent[2]!.includes("https://x.io"), "la sortie du modele n'est pas renvoyee");
    assert.deepEqual(r.usage.inputTokens, 1800);
  });
  it("deux sorties invalides : rejet (jamais plus de 2 appels)", async () => {
    const m = fakeModel(() => okCall("pas du json"));
    const r = await runAssistantTurn(input(), m, { models });
    assert.equal(m.calls, 2);
    assert.deepEqual(r.outcome, { status: "rejected", stage: "not_json", codes: ["not_json"] });
  });
  it("maxAttempts 1 : un seul appel", async () => {
    const m = fakeModel(() => okCall("x"));
    await runAssistantTurn(input(), m, { models, maxAttempts: 1 });
    assert.equal(m.calls, 1);
  });
  it("erreurs techniques : delai, HTTP ; pas d'indication de correction sur une panne", async () => {
    const m = fakeModel((n) => (n === 1 ? fail("timeout") : fail("http", 503)));
    const r = await runAssistantTurn(input(), m, { models });
    assert.deepEqual(r.outcome, { status: "error", kind: "http", httpStatus: 503 });
    assert.ok(!m.sent[2]!.includes("rejected by the validator"));
  });
  it("shouldStop et appel refuse arretent sans nouvelle tentative", async () => {
    const m = fakeModel(() => okCall("x"));
    const r = await runAssistantTurn(input(), m, { models, shouldStop: () => true });
    assert.equal(m.calls, 1);
    assert.equal(r.attempts, 1);
    const refused = await runAssistantTurn(input(), async () => REFUSED_CALL, { models });
    assert.equal(refused.outcome.status, "stopped");
    assert.equal(refused.attempts, 1);
  });
  it("budget de temps : pas de nouvelle tentative si la moitie est consommee", async () => {
    const m = fakeModel(() => ({ ...fail("timeout"), latencyMs: 900 }));
    await runAssistantTurn(input(), m, { models, deadlineMs: 1000 });
    assert.equal(m.calls, 1);
  });
  it("demande max_tokens borne et un schema nomme", async () => {
    let seen: Parameters<typeof fakeModel>[0] extends never ? never : unknown;
    const m = async (i: Parameters<ReturnType<typeof fakeModel>>[0]) => {
      seen = { max: i.maxTokens, name: i.schemaName };
      return okCall(goodOutput());
    };
    await runAssistantTurn(input(), m, { models, maxTokens: 900 });
    assert.deepEqual(seen, { max: 900, name: "assistant_turn" });
  });
});

describe("garde : quota reserve avant l'appel, concurrence, disjoncteur", () => {
  const deps = (quota = new QuotaTracker(DEFAULT_QUOTA), gate = new Semaphore(2, 0), breaker = new CircuitBreaker()) => ({ quota, gate, breaker, now: () => 1_000_000 });

  it("refuse sans appeler le modele quand le quota est epuise", async () => {
    const quota = new QuotaTracker({ ...DEFAULT_QUOTA, maxAiCallsPerUserPerDay: 1 });
    const m = fakeModel();
    const g = guardCalls(deps(quota), USER, m);
    const r1 = await runAssistantTurn(input(), g.call, { models, maxAttempts: 1 });
    assert.equal(r1.outcome.status, "accepted");
    const g2 = guardCalls(deps(quota), USER, m);
    const r2 = await runAssistantTurn(input(), g2.call, { models });
    assert.equal(r2.outcome.status, "stopped");
    assert.equal(g2.refusal(), "user_calls");
    assert.equal(m.calls, 1);
  });
  it("la reservation precede l'appel : N demandes simultanees, au plus `limite` appels", async () => {
    const quota = new QuotaTracker({ ...DEFAULT_QUOTA, maxAiCallsPerUserPerDay: 3 });
    const gate = new Semaphore(50, 50);
    const m = fakeModel(async () => {
      await new Promise((r) => setImmediate(r));
      return okCall(goodOutput());
    });
    const results = await Promise.all(
      Array.from({ length: 10 }, () => runAssistantTurn(input(), guardCalls(deps(quota, gate), USER, m).call, { models, maxAttempts: 1 })),
    );
    assert.equal(m.calls, 3);
    assert.equal(results.filter((r) => r.outcome.status === "accepted").length, 3);
  });
  it("plafond de cout journalier global", async () => {
    const quota = new QuotaTracker({ ...DEFAULT_QUOTA, maxCostUsdGlobalPerDay: 0.0009, assumedCostUsdPerCall: 0.0004, maxCostUsdPerUserPerDay: 1 });
    const m = fakeModel(() => ({ ...okCall(goodOutput()), usage: { inputTokens: 1, outputTokens: 1, costUsd: 0.0006 } }));
    const g = guardCalls(deps(quota), USER, m);
    await runAssistantTurn(input(), g.call, { models, maxAttempts: 1 });
    const g2 = guardCalls(deps(quota), "autre", m);
    await runAssistantTurn(input(), g2.call, { models, maxAttempts: 1 });
    assert.equal(g2.refusal(), "global_cost");
    assert.equal(m.calls, 1);
  });
  it("file pleine : ai_busy et reservation rendue", async () => {
    const quota = new QuotaTracker(DEFAULT_QUOTA);
    const gate = new Semaphore(1, 0);
    let release!: () => void;
    const m = fakeModel(() => new Promise((r) => (release = () => r(okCall(goodOutput())))));
    const first = runAssistantTurn(input(), guardCalls(deps(quota, gate), USER, m).call, { models, maxAttempts: 1 });
    await new Promise((r) => setImmediate(r));
    const g2 = guardCalls(deps(quota, gate), USER, m);
    const r2 = await runAssistantTurn(input(), g2.call, { models, maxAttempts: 1 });
    assert.equal(g2.refusal(), "busy");
    assert.equal(r2.outcome.status, "stopped");
    assert.equal(quota.remainingCalls(USER, 1_000_000), DEFAULT_QUOTA.maxAiCallsPerUserPerDay - 1);
    release();
    await first;
  });
  it("le disjoncteur s'ouvre apres des pannes, refuse sans appel, puis reessaie apres le delai", async () => {
    let now = 1_000_000;
    const breaker = new CircuitBreaker({ window: 4, failureThreshold: 3, cooldownMs: 10_000 });
    const quota = new QuotaTracker(DEFAULT_QUOTA);
    let healthy = false;
    const m = fakeModel(() => (healthy ? okCall(goodOutput()) : fail("http", 503)));
    const d = () => ({ quota, gate: new Semaphore(2, 0), breaker, now: () => now });
    for (let i = 0; i < 3; i++) await runAssistantTurn(input(), guardCalls(d(), USER, m).call, { models, maxAttempts: 1 });
    assert.equal(breaker.isOpen(), true);
    const calls = m.calls;
    const g = guardCalls(d(), USER, m);
    await runAssistantTurn(input(), g.call, { models, maxAttempts: 1 });
    assert.equal(g.refusal(), "circuit_open");
    assert.equal(m.calls, calls);
    now += 10_001;
    healthy = true;
    const r = await runAssistantTurn(input(), guardCalls(d(), USER, m).call, { models, maxAttempts: 1 });
    assert.equal(r.outcome.status, "accepted");
    assert.equal(breaker.isOpen(), false);
  });
  it("une sortie rejetee par la validation ne declenche pas le disjoncteur ; 401/402 si", async () => {
    const breaker = new CircuitBreaker({ window: 4, failureThreshold: 2, cooldownMs: 1000 });
    const quota = new QuotaTracker(DEFAULT_QUOTA);
    const d = { quota, gate: new Semaphore(2, 0), breaker, now: () => 5 };
    const bad = fakeModel(() => okCall("n'importe quoi"));
    for (let i = 0; i < 4; i++) await runAssistantTurn(input(), guardCalls(d, USER, bad).call, { models, maxAttempts: 1 });
    assert.equal(breaker.isOpen(), false);
    const noCredit = fakeModel(() => fail("http", 402));
    for (let i = 0; i < 2; i++) await runAssistantTurn(input(), guardCalls(d, USER, noCredit).call, { models, maxAttempts: 1 });
    assert.equal(breaker.isOpen(), true);
  });
});

describe("limitation de debit", () => {
  it("fenetre fixe par cle, delai de reprise, table bornee", () => {
    const l = new RateLimiter({ limit: 2, windowMs: 60_000, maxKeys: 3 });
    assert.equal(l.hit("a", 0).ok, true);
    assert.equal(l.hit("a", 1000).ok, true);
    const r = l.hit("a", 2000);
    assert.equal(r.ok, false);
    assert.equal(r.ok ? 0 : r.retryAfterSeconds, 58);
    assert.equal(l.hit("b", 2000).ok, true);
    assert.equal(l.hit("a", 61_000).ok, true);
    for (const k of ["c", "d", "e", "f"]) l.hit(k, 62_000);
    assert.ok(l.size() <= 3);
  });
});
