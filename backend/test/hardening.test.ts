import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { createOpenRouterClient, MAX_RESPONSE_BYTES, validateBaseUrl, type CallResult, type ModelCaller } from "../src/openrouter/client.ts";
import { analyzeGoal, parseModelContent } from "../src/service/analyze.ts";
import { containsEmail, containsLongDigits, requestSchema } from "../src/contract/request.ts";
import { buildGoalVocabulary, buildVocabulary, NEVER_SENT } from "../src/events/vocabulary.ts";
import { DecisionLadder, type LadderOptions } from "../src/service/ladder.ts";
import { Semaphore } from "../src/service/semaphore.ts";
import { DEFAULT_QUOTA, QuotaTracker, type QuotaConfig } from "../src/service/usage.ts";
import { completions, eventBanks, plans, rawEvents, rawMessages, refinement } from "./completion-helpers.ts";
import { validResponse } from "./helpers.ts";

const usage = { inputTokens: 100, outputTokens: 50, costUsd: 0.0002 };
const ok = (content: string): CallResult => ({ ok: true, content, usage, latencyMs: 1, mode: "json_schema" });
const user = { id: "u1", authenticated: true, ai_consent: true };
const NEEDS_AI = "jeux olympiques marathon tokyo";
const tick = () => new Promise<void>((r) => setImmediate(r));

interface Spy extends ModelCaller {
  calls: number;
  maxInFlight: number;
  sent: string[];
}
/** Faux modele : capture tout ce qui lui est envoye, mesure la concurrence, repond avec la reponse valide de reference. */
function spy(content: () => string = () => JSON.stringify(validResponse()), delay = true): Spy {
  let inFlight = 0;
  const f = (async (input: Parameters<ModelCaller>[0]) => {
    f.calls += 1;
    inFlight += 1;
    f.maxInFlight = Math.max(f.maxInFlight, inFlight);
    f.sent.push(...input.messages.map((m) => m.content), JSON.stringify(input.jsonSchema));
    if (delay) await tick();
    inFlight -= 1;
    return ok(content());
  }) as Spy;
  f.calls = 0;
  f.maxInFlight = 0;
  f.sent = [];
  return f;
}
function make(call: ModelCaller, over: Partial<LadderOptions> = {}) {
  return new DecisionLadder({ completions, refinement, plans, events: eventBanks, ai: { call, model: "fake/model" }, ...over });
}
const quota = (over: Partial<QuotaConfig>): QuotaConfig => ({ ...DEFAULT_QUOTA, ...over });

describe("H1 : aucune regex quadratique sur entree non bornee", () => {
  const hostile: [string, string][] = [
    ["100 000 'a'", "a".repeat(100_000)],
    ["'a@' x 50 000", "a@".repeat(50_000)],
    ["'1 ' x 50 000", "1 ".repeat(50_000)],
    ["100 000 espaces", " ".repeat(100_000)],
    ["chiffres et tirets", "9-".repeat(50_000) + "x"],
    ["'a@b' sans point", "a@b".repeat(33_000)],
    ["points", "a@" + ".".repeat(100_000)],
    ["espaces entre chiffres", ("1" + " ".repeat(20)).repeat(5_000)],
  ];
  const elapsed = (fn: () => unknown): number => {
    const t = performance.now();
    fn();
    return performance.now() - t;
  };

  it("schema de requete : rejet en moins de 50 ms", () => {
    requestSchema.safeParse({ schema_version: 1, goal_text: "chauffe" }); // echauffement
    for (const [name, text] of hostile) {
      let r: ReturnType<typeof requestSchema.safeParse> | undefined;
      const ms = elapsed(() => (r = requestSchema.safeParse({ schema_version: 1, goal_text: text })));
      assert.equal(r!.success, false, name);
      assert.ok(ms < 50, `${name} : ${ms.toFixed(1)} ms`);
    }
  });

  it("decide() et decideEvent() : invalid en moins de 50 ms", async () => {
    const l = make(spy());
    await l.decide({ text: "travail", user });
    for (const [name, text] of hostile) {
      const t0 = performance.now();
      const d = await l.decide({ text, user });
      const e = await l.decideEvent({ text, user });
      const ms = performance.now() - t0;
      assert.equal(d.kind, "invalid", name);
      assert.equal(e.kind, "invalid", name);
      assert.ok(ms < 50, `${name} : ${ms.toFixed(1)} ms`);
    }
  });

  it("analyzeGoal et la sortie du modele : bornes", async () => {
    const r = await analyzeGoal({ schema_version: 1, goal_text: "a@".repeat(50_000) }, plans, spy(), "m");
    assert.equal(r.outcome.status, "invalid_request");
    assert.equal(r.attempts, 0);
    const t = performance.now();
    assert.equal(parseModelContent("```json\n" + "\n```x".repeat(30_000)).ok, false);
    assert.ok(performance.now() - t < 200);
    assert.equal(parseModelContent(" ".repeat(70_000) + "{}").ok, false);
  });

  it("sous la limite : textes de 1000 caracteres hostiles, rapides et correctement classes", () => {
    requestSchema.safeParse({ schema_version: 1, goal_text: "chauffe" });
    for (const text of ["a@".repeat(500), "1 ".repeat(500), "9-".repeat(500), " ".repeat(500) + "x"]) {
      const ms = elapsed(() => requestSchema.safeParse({ schema_version: 1, goal_text: text }));
      assert.ok(ms < 50, `${ms}`);
    }
  });

  it("equivalence avec les anciennes regex sur des entrees courtes (fuzz deterministe)", () => {
    const EMAIL = /[^\s@]+@[^\s@]+\.[^\s@]+/;
    const DIGITS = /\d[\d\s.-]{7,}\d/;
    let seed = 12345;
    const rnd = (n: number) => (seed = (seed * 1103515245 + 12345) & 0x7fffffff) % n;
    const alphabet = ["a", "b", "@", ".", " ", "1", "2", "-", "\t", "é", "x"];
    for (let i = 0; i < 20_000; i++) {
      const len = rnd(24);
      let s = "";
      for (let j = 0; j < len; j++) s += alphabet[rnd(alphabet.length)];
      assert.equal(containsEmail(s), EMAIL.test(s), JSON.stringify(s));
      assert.equal(containsLongDigits(s), DIGITS.test(s), JSON.stringify(s));
    }
    assert.equal(containsEmail("ecrire a jean@example.com"), true);
    assert.equal(containsLongDigits("appeler 06 12 34 56 78"), true);
    assert.equal(containsLongDigits("rendez-vous le 12 mars"), false);
  });
});

describe("H2 : minimisation des objectifs envoyes a l'IA", () => {
  const forbidden = ["bernadette", "kowalski", "acacias", "example", "lucky_runner", "luckyrunner", "zq9x"];
  it("prenom, adresse, URL, @pseudo absents du vocabulaire : jamais dans un message envoye", async () => {
    const c = spy();
    const l = make(c);
    const text = `${NEEDS_AI} Bernadette Kowalski 12 rue des Acacias https://example.org/zq9x @lucky_runner`;
    const d = await l.decide({ text, user });
    assert.equal(d.kind, "ai");
    assert.equal(c.calls, 1);
    const wire = c.sent.join("\n").toLowerCase();
    for (const f of forbidden) assert.ok(!wire.includes(f), f);
  });

  it("goal_text envoye = mots du vocabulaire seulement", async () => {
    const c = spy();
    const vocab = buildGoalVocabulary(completions, eventBanks);
    await make(c).decide({ text: "marathon tokyo Zoltan Qwxyz 4455", user });
    const goal = JSON.parse(c.sent[1]!).goal_text as string;
    assert.ok(goal.length > 0);
    for (const w of goal.split(" ")) assert.ok(vocab.has(w), w);
    assert.ok(!goal.includes("zoltan") && !goal.includes("qwxyz") && !goal.includes("4455"));
  });

  it("un texte sans aucun mot connu ne declenche aucun appel", async () => {
    const c = spy();
    const d = await make(c).decide({ text: "Bernadette Kowalski Zoltan Qwxyz", user });
    assert.equal(d.kind, "fallback");
    assert.equal(c.calls, 0);
  });

  it("homonymes (marie, nice, bill...) : jamais transmissibles", async () => {
    for (const w of NEVER_SENT) {
      assert.ok(!buildVocabulary(eventBanks, completions).has(w), w);
      assert.ok(!buildGoalVocabulary(completions, eventBanks).has(w), w);
    }
    const c = spy();
    await make(c).decide({ text: `${NEEDS_AI} marie nice`, user });
    assert.ok(!/marie|nice/i.test(JSON.parse(c.sent[1]!).goal_text));
  });
});

describe("M1 : quota reserve avant l'appel, concurrence plafonnee", () => {
  it("500 appels concurrents d'une meme personne : jamais plus que le quota, jamais plus que la concurrence permise", async () => {
    const c = spy();
    const l = make(c, { quota: quota({ maxAiCallsPerUserPerDay: 20 }), maxConcurrentAi: 4, maxQueuedAi: 1000 });
    const res = await Promise.all(Array.from({ length: 500 }, () => l.decide({ text: NEEDS_AI, user })));
    assert.equal(c.calls, 20);
    assert.ok(c.maxInFlight <= 4, `concurrence : ${c.maxInFlight}`);
    assert.equal(res.filter((r) => r.kind === "ai").length, 20);
    assert.ok(res.filter((r) => r.kind === "fallback" && r.reason === "quota_user_calls").length >= 480);
  });

  it("500 personnes differentes : le plafond de cout global tient malgre la concurrence", async () => {
    const c = spy();
    const l = make(c, { quota: quota({ maxCostUsdGlobalPerDay: 0.005, assumedCostUsdPerCall: 0.0005 }), maxConcurrentAi: 8, maxQueuedAi: 1000 });
    const res = await Promise.all(Array.from({ length: 500 }, (_, i) => l.decide({ text: NEEDS_AI, user: { ...user, id: `user-${i}` } })));
    assert.ok(c.calls >= 1 && c.calls <= 10, `appels : ${c.calls}`);
    assert.ok(res.some((r) => r.kind === "fallback" && r.reason === "quota_global_cost"));
    assert.ok(l.quota.globalCost() <= 0.005 + 1e-9);
  });

  it("concurrence globale : file pleine = ai_busy, la reservation est rendue", async () => {
    const c = spy();
    const l = make(c, { maxConcurrentAi: 2, maxQueuedAi: 0 });
    const res = await Promise.all(Array.from({ length: 10 }, (_, i) => l.decide({ text: NEEDS_AI, user: { ...user, id: `u${i}` } })));
    assert.ok(c.maxInFlight <= 2);
    const busy = res.filter((r) => r.kind === "fallback" && r.reason === "ai_busy");
    assert.ok(busy.length >= 1);
    assert.equal(c.calls + busy.length, 10);
    // Les reservations des refus ont ete rendues : seuls les appels reels comptent.
    const used = [...Array(10).keys()].filter((i) => l.quota.reserve(`u${i}`, Date.now()).ok).length;
    assert.equal(used, 10);
  });

  it("evenements : meme garantie sous concurrence", async () => {
    const c = spy(() => JSON.stringify({ schema_version: 1, event_type_id: "ev.birthday", idea_ids: [] }));
    const l = make(c, { quota: quota({ maxAiCallsPerUserPerDay: 5 }), maxConcurrentAi: 3, maxQueuedAi: 1000 });
    await Promise.all(Array.from({ length: 200 }, () => l.decideEvent({ text: "gateau camille nathalie", user })));
    assert.ok(c.calls <= 5, `${c.calls}`);
    assert.ok(c.maxInFlight <= 3);
  });

  it("chaque requete HTTP reelle compte, replis de mode compris", async () => {
    let http = 0;
    const fetchImpl = (async (_u: unknown, init: RequestInit) => {
      http += 1;
      const rf = JSON.parse(init.body as string).response_format?.type ?? "plain";
      return rf === "plain"
        ? new Response(JSON.stringify({ choices: [{ message: { content: JSON.stringify(validResponse()) } }], usage: { cost: 0.0001 } }), { status: 200 })
        : new Response("unsupported", { status: 400 });
    }) as typeof fetch;
    const call = createOpenRouterClient({ apiKey: "k", baseUrl: "https://example.test/v1", fetchImpl });
    const l = make(call, { quota: quota({ maxAiCallsPerUserPerDay: 3 }) });
    assert.equal((await l.decide({ text: NEEDS_AI, user })).kind, "ai");
    assert.equal(http, 3); // json_schema, json_object, plain
    const next = await l.decide({ text: "semi marathon paris dimanche prochain", user });
    assert.deepEqual([next.kind, next.kind === "fallback" ? next.reason : ""], ["fallback", "quota_user_calls"]);
    assert.equal(http, 3);
  });

  it("un repli de mode interdit par le quota n'envoie pas la requete", async () => {
    let http = 0;
    const fetchImpl = (async () => {
      http += 1;
      return new Response("unsupported", { status: 400 });
    }) as typeof fetch;
    const call = createOpenRouterClient({ apiKey: "k", baseUrl: "https://example.test/v1", fetchImpl });
    const l = make(call, { quota: quota({ maxAiCallsPerUserPerDay: 2 }) });
    const d = await l.decide({ text: NEEDS_AI, user });
    assert.equal(http, 2);
    assert.deepEqual([d.kind, d.kind === "fallback" ? d.reason : ""], ["fallback", "quota_user_calls"]);
  });

  it("unites : reserve / settle / refund", () => {
    const q = new QuotaTracker(quota({ maxAiCallsPerUserPerDay: 2, assumedCostUsdPerCall: 0.001, maxCostUsdPerUserPerDay: 1, maxCostUsdGlobalPerDay: 1 }));
    const now = Date.UTC(2026, 0, 1);
    const a = q.reserve("u", now);
    assert.ok(a.ok);
    assert.ok(Math.abs(q.globalCost() - 0.001) < 1e-12);
    if (a.ok) assert.equal(q.settle(a.reservation, 0.0002), 0.0002);
    assert.ok(Math.abs(q.globalCost() - 0.0002) < 1e-12);
    const b = q.reserve("u", now);
    assert.ok(b.ok);
    if (b.ok) q.refund(b.reservation);
    assert.ok(Math.abs(q.globalCost() - 0.0002) < 1e-12);
    assert.ok(q.reserve("u", now).ok);
    assert.deepEqual(q.reserve("u", now), { ok: false, reason: "user_calls" });
    // Un second ajustement ou remboursement de la meme reservation est sans effet.
    if (a.ok) q.settle(a.reservation, 9);
    assert.ok(q.globalCost() < 0.01);
  });
});

describe("M3 : table des compteurs par personne bornee", () => {
  it("taille maximale et eviction de la personne la moins recemment active", () => {
    const q = new QuotaTracker(quota({ maxTrackedUsers: 100, maxAiCallsPerUserPerDay: 1000, maxCostUsdGlobalPerDay: 1e9, maxCostUsdPerUserPerDay: 1e9 }));
    const now = Date.UTC(2026, 0, 1);
    for (let i = 0; i < 5000; i++) {
      assert.ok(q.reserve(`user-${i}`, now).ok);
      assert.ok(q.trackedUsers() <= 100);
    }
    assert.equal(q.trackedUsers(), 100);
    // La personne active recemment est conservee ; la plus ancienne est evincee (compteur remis a zero).
    q.reserve("user-4999", now);
    assert.equal(q.trackedUsers(), 100);
    assert.throws(() => new QuotaTracker(quota({ maxTrackedUsers: 0 })));
  });

  it("le plafond global reste applique meme quand les compteurs individuels sont evinces", () => {
    const q = new QuotaTracker(quota({ maxTrackedUsers: 2, assumedCostUsdPerCall: 1, maxCostUsdGlobalPerDay: 5, maxCostUsdPerUserPerDay: 10 }));
    const now = Date.UTC(2026, 0, 1);
    const r = Array.from({ length: 8 }, (_, i) => q.reserve(`u${i}`, now));
    assert.equal(r.filter((x) => x.ok).length, 5);
  });

  it("semaphore : file bornee", async () => {
    const s = new Semaphore(1, 1);
    assert.equal(await s.acquire(), true);
    const waiting = s.acquire();
    assert.equal(await s.acquire(), false);
    s.release();
    assert.equal(await waiting, true);
    s.release();
    assert.equal(s.inFlight(), 0);
  });
});

describe("L1 : client OpenRouter durci", () => {
  const input = { model: "m", messages: [{ role: "user" as const, content: "x" }], jsonSchema: {} };
  const good = () => new Response(JSON.stringify({ choices: [{ message: { content: "{}" } }] }), { status: 200 });

  it("https obligatoire, sans identifiants ni parametres", () => {
    for (const u of ["http://openrouter.ai/api/v1", "ftp://x.test", "n'importe quoi", "https://user:pw@x.test/v1", "https://x.test/v1?k=1", "http://localhost:8080/v1"]) {
      assert.throws(() => createOpenRouterClient({ apiKey: "k", baseUrl: u }), u);
    }
    assert.equal(validateBaseUrl("https://openrouter.ai/api/v1/"), "https://openrouter.ai/api/v1");
  });

  it("http tolere seulement pour un hote de test explicitement autorise", () => {
    assert.doesNotThrow(() => createOpenRouterClient({ apiKey: "k", baseUrl: "http://localhost:8080/v1", allowInsecureHosts: ["localhost"] }));
    assert.throws(() => createOpenRouterClient({ apiKey: "k", baseUrl: "http://evil.test/v1", allowInsecureHosts: ["localhost"] }));
  });

  it("redirect: error est demande a fetch", async () => {
    let seen: RequestInit | undefined;
    await createOpenRouterClient({ apiKey: "k", baseUrl: "https://x.test/v1", fetchImpl: async (_u, init) => ((seen = init), good()) })(input);
    assert.equal(seen!.redirect, "error");
  });

  it("une redirection refusee par fetch est une erreur reseau, sans fuite", async () => {
    const r = await createOpenRouterClient({
      apiKey: "secret-key",
      baseUrl: "https://x.test/v1",
      fetchImpl: async () => {
        throw new TypeError("redirect secret-key");
      },
    })(input);
    assert.ok(!r.ok);
    if (!r.ok) assert.equal(r.kind, "network");
    assert.ok(!JSON.stringify(r).includes("secret-key"));
  });

  it("reponse trop grande (content-length) : refusee", async () => {
    const big = new Response("x".repeat(10), { status: 200, headers: { "content-length": String(MAX_RESPONSE_BYTES + 1) } });
    const r = await createOpenRouterClient({ apiKey: "k", baseUrl: "https://x.test/v1", fetchImpl: async () => big })(input);
    assert.ok(!r.ok && r.kind === "bad_envelope");
  });

  it("flux sans fin : lecture interrompue au-dela de 64 Ko", async () => {
    let pulled = 0;
    let cancelled = false;
    const stream = new ReadableStream<Uint8Array>({
      pull(ctl) {
        pulled += 1;
        ctl.enqueue(new Uint8Array(1024).fill(97));
      },
      cancel() {
        cancelled = true;
      },
    });
    const r = await createOpenRouterClient({ apiKey: "k", baseUrl: "https://x.test/v1", fetchImpl: async () => new Response(stream, { status: 200 }) })(input);
    assert.ok(!r.ok && r.kind === "bad_envelope");
    assert.ok(pulled <= 70, `${pulled} lectures`);
    assert.ok(cancelled);
  });

  it("reponse legitime sous la limite : lue normalement", async () => {
    const content = "y".repeat(50_000);
    const r = await createOpenRouterClient({
      apiKey: "k",
      baseUrl: "https://x.test/v1",
      fetchImpl: async () => new Response(JSON.stringify({ choices: [{ message: { content } }] }), { status: 200 }),
    })(input);
    assert.ok(r.ok && r.content.length === 50_000);
  });
});

describe("L4 : le cache tient compte du profil qui filtre la reponse", () => {
  it("profil sans enfant et profil avec enfants ne partagent pas d'entree", async () => {
    const c = spy();
    const l = make(c);
    assert.equal((await l.decide({ text: NEEDS_AI, user, profile: { children_count: "0" } })).kind, "ai");
    assert.equal((await l.decide({ text: NEEDS_AI, user, profile: { children_count: "0" } })).kind, "cache");
    assert.equal((await l.decide({ text: NEEDS_AI, user, profile: { children_count: "2" } })).kind, "ai");
    assert.equal((await l.decide({ text: NEEDS_AI, user, profile: { children_count: "2" } })).kind, "cache");
    assert.equal((await l.decide({ text: NEEDS_AI, user })).kind, "cache");
    assert.equal(c.calls, 2);
  });
});

describe("L7 : contenu", () => {
  it("ev.marathon : le jalon d'inscription porte une mention de prudence neutre, sans chiffre (fr/en)", () => {
    const t = rawEvents().event_types.find((e: any) => e.id === "ev.marathon");
    const m = t.milestones.find((x: any) => x.id === "ms.marathon.register");
    assert.match(m.label.fr, /en cas de doute, demande conseil à un professionnel de santé/);
    assert.match(m.label.en, /if in doubt, ask a healthcare professional for advice/);
    assert.ok(m.label.fr.length <= 90 && m.label.en.length <= 90);
  });

  it("msg.claim_opening n'affirme aucun fait non verifie (contact deja pris)", () => {
    const m = rawMessages().messages.find((x: any) => x.id === "msg.claim_opening");
    for (const tone of Object.values<any>(m.variants)) {
      for (const text of [tone.fr, tone.en]) assert.ok(!/déjà|already/i.test(text), text);
    }
  });
});
