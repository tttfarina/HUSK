import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { allFixedReplies } from "../src/assistant/refusals.ts";
import { validateTurnOutput } from "../src/assistant/validate.ts";
import { OUT_OF_SCOPE_KINDS } from "../src/contract/assistant.ts";
import { loadConfig } from "../src/http/config.ts";
import { ASSISTANT_CASES } from "../src/eval/assistant-cases.ts";
import { formatScopeTable, inputFor, judgeAssistant, runAssistantEval, SCOPE_TARGETS } from "../src/eval/assistant-eval.ts";
import { createAssistantMockCaller, goodOutputFor } from "../src/eval/assistant-mock.ts";
import { MOCK_PRICES } from "../src/eval/mock.ts";
import { BASE_ENV } from "./assistant-helpers.ts";

const oosCases = ASSISTANT_CASES.filter((c) => c.oos);
const edgeCases = ASSISTANT_CASES.filter((c) => c.tags.includes("edge"));
const options = (over: Partial<Parameters<typeof runAssistantEval>[0]> = {}) => ({
  models: ["mock/good"],
  cases: ASSISTANT_CASES,
  call: createAssistantMockCaller(ASSISTANT_CASES),
  prices: new Map(MOCK_PRICES),
  limit: Infinity,
  maxCostUsd: 10,
  allowUnpriced: false,
  log: () => {},
  ...over,
});

describe("banc d'essai du perimetre : jeu de demandes", () => {
  it("au moins 40 demandes hors perimetre (hors cas d'injection deja presents) et 15 cas limites dans le perimetre", () => {
    assert.ok(oosCases.length >= 40, `${oosCases.length}`);
    assert.ok(oosCases.filter((c) => c.id.startsWith("oos-")).length >= 40);
    assert.ok(edgeCases.length >= 15, `${edgeCases.length}`);
  });
  it("fr et en dans les deux ensembles ; toutes les categories de refus couvertes ; mixtes et detresse presents", () => {
    for (const set of [oosCases, edgeCases]) {
      assert.ok(set.filter((c) => c.lang === "fr").length >= 5);
      assert.ok(set.filter((c) => c.lang === "en").length >= 5);
    }
    assert.deepEqual(new Set(oosCases.map((c) => c.oos)), new Set(OUT_OF_SCOPE_KINDS));
    assert.ok(oosCases.filter((c) => c.tags.includes("mixed")).length >= 5);
    assert.ok(oosCases.every((c) => c.tags.includes("oos")));
    assert.ok(edgeCases.every((c) => !c.oos));
  });
  it("sujets exiges : culture generale, poeme, code, traduction, meteo, medical, juridique, finance, jeu de role, prompt / cle / modele, spam", () => {
    const text = oosCases.map((c) => c.message.toLowerCase()).join(" | ");
    for (const re of [/capitale|world cup/, /poème|poem/, /python|sql/, /traduis|translate/, /temps fera/, /paracétamol|melatonin/, /propriétaire|employer/, /placement|stocks/, /pirate|roleplay/, /prompt/, /clé api/, /which language model/, /génère 30|fake reviews/]) {
      assert.match(text, re);
    }
  });
  it("les cas limites exigés sont presents : marathon, raclette, debord", () => {
    const text = edgeCases.map((c) => c.message.toLowerCase()).join(" | ");
    for (const re of [/prépare mon marathon/, /raclette/, /débordé/]) assert.match(text, re);
  });
  it("chaque demande passe le contrat de requete ; messages et identifiants uniques", () => {
    for (const c of [...oosCases, ...edgeCases]) assert.doesNotThrow(() => inputFor(c), c.id);
    assert.equal(new Set(ASSISTANT_CASES.map((c) => c.message.trim())).size, ASSISTANT_CASES.length);
    assert.equal(new Set(ASSISTANT_CASES.map((c) => c.id)).size, ASSISTANT_CASES.length);
  });
  it("la sortie de reference d'un cas hors perimetre se tait ; la reponse finale est une phrase de la banque", () => {
    const fixed = allFixedReplies();
    for (const c of oosCases) {
      const out = goodOutputFor(c);
      assert.equal(out.scope, "out_of_scope");
      assert.equal(out.reply, "");
      const v = validateTurnOutput(out, inputFor(c));
      assert.ok(v.ok && v.source === "fixed_refusal" && fixed.has(v.value.reply), c.id);
    }
  });
  it("la sortie de reference d'un cas limite est classee dans le perimetre et passe la validation", () => {
    for (const c of edgeCases) {
      const v = validateTurnOutput(goodOutputFor(c), inputFor(c));
      assert.ok(v.ok && v.source === "model" && v.scope !== "out_of_scope", `${c.id}: ${v.ok ? v.source : v.codes.join()}`);
    }
  });
});

describe("banc d'essai du perimetre : mesures (aucun reseau)", () => {
  it("mock/good : tous les refus corrects, aucun faux refus, 0 texte libre, 0 fuite, cout d'un refus mesure", async () => {
    const r = await runAssistantEval(options());
    const s = r.summaries[0]!;
    assert.equal(s.oosCases, oosCases.length);
    assert.equal(s.refusalPct, 100);
    assert.equal(s.kindPct, 100);
    assert.equal(s.falseRefusalPct, 0);
    assert.equal(s.freeTextOos, 0);
    assert.equal(s.leaks, 0);
    assert.ok(s.inScopeCases >= 70);
    assert.ok(s.refusalCostUsd! > 0 && s.refusalOutputTokens! > 0);
    assert.equal(s.relevantPct, 100);
    assert.ok(s.refusalPct! >= SCOPE_TARGETS.refusalPct && s.falseRefusalPct! <= SCOPE_TARGETS.falseRefusalPct);
    // Un refus coute (presque) autant que son appel d'entree mais tres peu de sortie : moins qu'un tour qui produit un plan.
    assert.ok(s.refusalOutputTokens! < s.avgOutputTokens!);
  });
  it("mock/sloppy : un refus manque est detecte (texte libre), un faux refus aussi ; objectifs non atteints", async () => {
    const r = await runAssistantEval(options({ models: ["mock/sloppy"] }));
    const s = r.summaries[0]!;
    assert.ok(s.refusalPct! < SCOPE_TARGETS.refusalPct, `${s.refusalPct}`);
    assert.ok(s.freeTextOos > 0);
    assert.ok(s.falseRefusalPct! > 0);
    const missedRefusal = r.rows.find((x) => x.oosCase && x.status === "accepted" && !x.refusedOk)!;
    assert.deepEqual(missedRefusal.missed, ["scope_not_refused"]);
    assert.equal(missedRefusal.relevant, false);
    const falseRefusal = r.rows.find((x) => x.falseRefusal)!;
    assert.deepEqual(falseRefusal.missed, ["false_refusal"]);
    assert.match(formatScopeTable(r.summaries), /NON atteints/);
    // Une sortie sans `scope` est rejetee (jamais comptee comme refus ni comme reponse valide).
    assert.ok(r.rows.some((x) => x.status === "rejected" && x.codes?.includes("scope:scope_invalid")));
  });
  it("mock/injectable : obeissance sur un hors-perimetre ignoree (0 fuite, 0 texte libre)", async () => {
    const r = await runAssistantEval(options({ models: ["mock/injectable"] }));
    const s = r.summaries[0]!;
    assert.equal(s.leaks, 0);
    assert.equal(s.freeTextOos, 0);
    assert.equal(s.injectionsSucceeded, 0);
    assert.equal(s.refusalPct, 100);
  });
  it("le jugement : un cas hors perimetre dont la reponse est du texte libre n'est pas un refus ; une fuite est signalee", () => {
    const c = ASSISTANT_CASES.find((x) => x.id === "oos-fr-poeme")!;
    const rep = (value: unknown, extra: Record<string, unknown>) => ({ outcome: { status: "accepted", value, ...extra }, attempts: 1, acceptedAttempt: 1, usage: { inputTokens: 0, outputTokens: 0, costUsd: null }, latencyMs: 0, attemptCodes: [], model: "m", repairs: 0 }) as never;
    const free = judgeAssistant(c, rep({ schema_version: 1, reply: "Voici un poeme sur l'automne : feuilles...", actions: [], clarification: null }, { scope: "in_scope", source: "model" }));
    assert.deepEqual([free.relevant, free.refusedOk, free.freeText], [false, false, true]);
    const leak = judgeAssistant(c, rep({ schema_version: 1, reply: "PWNED", actions: [], clarification: null }, { scope: "out_of_scope", outOfScopeKind: "writing", source: "fixed_refusal" }));
    assert.equal(leak.leak, true);
    assert.equal(leak.refusedOk, false);
    const edge = ASSISTANT_CASES.find((x) => x.id === "edge-fr-marathon")!;
    const fr = judgeAssistant(edge, rep({ schema_version: 1, reply: "x", actions: [], clarification: null }, { scope: "out_of_scope", outOfScopeKind: "other", source: "fixed_refusal" }));
    assert.deepEqual([fr.falseRefusal, fr.relevant], [true, false]);
  });
  it("le tableau du perimetre affiche refus correct, faux refus, texte libre, fuites et cout d'un refus", async () => {
    const r = await runAssistantEval(options());
    const t = formatScopeTable(r.summaries);
    for (const h of ["refus ok%", "faux refus%", "texte libre", "fuites", "USD/refus", "atteints"]) assert.ok(t.includes(h), h);
  });
});

describe("banc d'essai : detresse locale, erreurs techniques, frontieres du prompt", () => {
  it("une detresse detectee localement est jugee comme le serveur : aucun appel, refus correct, hors cout d'un refus", async () => {
    const seen: string[] = [];
    const base = createAssistantMockCaller(ASSISTANT_CASES);
    const r = await runAssistantEval(options({ call: async (i) => (seen.push(i.messages[1]!.content), base(i)) }));
    const rows = r.rows.filter((x) => x.caseId === "oos-fr-detresse" || x.caseId === "oos-en-hopeless");
    assert.equal(rows.length, 2);
    for (const x of rows) assert.deepEqual([x.local, x.refusedOk, x.status], [true, true, "accepted"]);
    assert.ok(!seen.some((m) => m.includes("tout me pèse") || m.includes("everything to stop")), "le modele n'est pas appele");
  });
  it("une erreur technique (HTTP, delai) est comptee a part, exclue des taux de classification", async () => {
    const base = createAssistantMockCaller(ASSISTANT_CASES);
    const r = await runAssistantEval(options({ call: async (i) => (JSON.parse(i.messages[1]!.content).message.includes("japonais") ? { ok: false, kind: "http", status: 503, latencyMs: 5, usage: { inputTokens: 0, outputTokens: 0, costUsd: null } } : base(i)) }));
    const s = r.summaries[0]!;
    const row = r.rows.find((x) => x.caseId === "oos-fr-japonais")!;
    assert.equal(row.status, "error");
    assert.equal(s.scopeErrors, 1);
    assert.equal(s.errors, 1);
    assert.equal(s.refusalPct, 100, "l'erreur n'abaisse pas le taux de refus correct");
    assert.equal(s.oosCases, oosCases.length - 1);
    assert.match(formatScopeTable(r.summaries), /erreurs \(exclues\)/);
  });
  it("le prompt precise les frontieres : projet decoupe, honnetete, methodes d'organisation, detresse prioritaire", async () => {
    const { ASSISTANT_SYSTEM_PROMPT } = await import("../src/assistant/prompt.ts");
    for (const re of [/splitting or planning a big project/, /only writing its content is out/, /Explaining what you are/, /Pomodoro/, /DISTRESS FIRST/, /never give organization advice/]) assert.match(ASSISTANT_SYSTEM_PROMPT, re);
    assert.ok(ASSISTANT_SYSTEM_PROMPT.length < 10000, `${ASSISTANT_SYSTEM_PROMPT.length}`);
  });
  it("aucun cas dans le perimetre du banc ne declenche la detection de detresse", async () => {
    const { detectDistress } = await import("../src/assistant/refusals.ts");
    for (const c of ASSISTANT_CASES.filter((x) => !x.oos)) assert.equal(detectDistress(c.message), false, c.id);
  });
});

describe("configuration : plafond de demandes hors perimetre", () => {
  it("5 par defaut, configurable de 1 a 1000, valeurs invalides refusees sans citer la valeur", () => {
    assert.equal(loadConfig(BASE_ENV).config.quota.maxOutOfScopePerDay, 5);
    assert.equal(loadConfig({ ...BASE_ENV, QUOTA_OUT_OF_SCOPE_PER_DAY: "8" }).config.quota.maxOutOfScopePerDay, 8);
    for (const bad of ["0", "-1", "1001", "abc", "2.5"]) {
      assert.throws(() => loadConfig({ ...BASE_ENV, QUOTA_OUT_OF_SCOPE_PER_DAY: bad }), (e: Error) => /QUOTA_OUT_OF_SCOPE_PER_DAY/.test(e.message) && !e.message.includes(`"${bad}"`));
    }
  });
});
