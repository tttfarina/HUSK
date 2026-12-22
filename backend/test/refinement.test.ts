import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { UNKNOWN_ANSWER_ID } from "../src/contract/refinement.ts";
import { defaultAnswerIndex, matchEntryPoint, refine, signalsFromProfile, timeBucket, type Signals } from "../src/completion/refine.ts";
import { queryTokens } from "../src/completion/normalize.ts";
import { DecisionLadder } from "../src/service/ladder.ts";
import { completions, plans, refinement, vagueCases } from "./completion-helpers.ts";

const ladder = () => new DecisionLadder({ completions, refinement, plans });
const signalsOf = (c: any): Signals => signalsFromProfile(c.profile, { hour: c.hour, recent_family_ids: c.recent_family_ids });

function checkLeaf(r: ReturnType<typeof refine>, label: string) {
  assert.ok(r.questions_answered <= 3, `${label}: ${r.questions_answered} questions`);
  assert.ok(r.provisional.completion_ids.length >= 3, `${label}: moins de 3 propositions`);
  for (const id of r.provisional.completion_ids) {
    const e = completions.byId.get(id)!;
    assert.ok(e, id);
    assert.equal(e.family, r.provisional.family);
    assert.equal(e.subtheme, r.provisional.subtheme);
  }
  if (r.provisional.plan_family_id) {
    assert.ok(r.provisional.plan_proposal_ids.length >= 3, `${label}: moins de 3 propositions de plan`);
    for (const p of r.provisional.plan_proposal_ids) {
      assert.ok(plans.families.get(r.provisional.plan_family_id)!.proposals.has(p), p);
    }
  } else assert.deepEqual(r.provisional.plan_proposal_ids, []);
}

describe("idees tres floues : jeu de phrases", () => {
  const { cases } = vagueCases();

  it("au moins 30 phrases francaises et quelques anglaises", () => {
    assert.ok(cases.filter((c: any) => c.lang === "fr").length >= 30);
    assert.ok(cases.filter((c: any) => c.lang === "en").length >= 3);
  });

  it("100 % atteignent la famille attendue avec au moins 3 propositions, en 3 questions ou moins, sans IA", async () => {
    const l = ladder();
    for (const c of cases) {
      const d = await l.decide({ text: c.text, profile: c.profile, hour: c.hour, recent_family_ids: c.recent_family_ids });
      assert.equal(d.kind, "refinement", `${c.id} (${c.text}): ${d.kind}`);
      if (d.kind !== "refinement") continue;
      assert.equal(d.entry_point_id, c.expect.entry_point_id, c.id);
      // Resultat provisoire present des 0 reponse.
      assert.equal(d.provisional.family, c.expect.family, `${c.id} provisoire`);
      assert.equal(d.provisional.subtheme, c.expect.subtheme, `${c.id} provisoire`);
      // « Je ne sais pas » a chaque question.
      const unknown = refine(refinement, completions, d.entry_point_id, [UNKNOWN_ANSWER_ID, UNKNOWN_ANSWER_ID, UNKNOWN_ANSWER_ID], signalsOf(c));
      assert.ok(unknown.complete, c.id);
      assert.equal(unknown.provisional.family, c.expect.family, c.id);
      assert.equal(unknown.provisional.subtheme, c.expect.subtheme, c.id);
      checkLeaf(unknown, `${c.id} (je ne sais pas)`);
      // Questions sautees = aucune reponse : meme resultat provisoire.
      const skipped = refine(refinement, completions, d.entry_point_id, [], signalsOf(c));
      assert.deepEqual(skipped.provisional, unknown.provisional, c.id);
      // Ids invalides = « Je ne sais pas ».
      const junk = refine(refinement, completions, d.entry_point_id, ["zzz", "__proto__", ""], signalsOf(c));
      assert.deepEqual(junk.provisional, unknown.provisional, c.id);
    }
    assert.equal(l.stats.counts.refinement, cases.length);
    assert.equal(l.stats.counts.ai, 0);
  });
});

describe("arbre d'affinage : exploration exhaustive", () => {
  it("toute suite de reponses (y compris « Je ne sais pas ») atteint un resultat precis en au plus 3 questions", () => {
    let paths = 0;
    const explore = (entryId: string, answers: string[]) => {
      const r = refine(refinement, completions, entryId, answers);
      checkLeaf(r, `${entryId} ${answers.join(">")}`);
      // Resultat provisoire des la premiere reponse, toujours une famille connue.
      assert.ok(completions.families.has(r.provisional.family));
      if (r.complete) {
        paths += 1;
        return;
      }
      assert.ok(answers.length < 3, "pas de 4e question");
      for (const a of [...r.next_question!.answer_ids, UNKNOWN_ANSWER_ID]) explore(entryId, [...answers, a]);
    };
    for (const e of refinement.entryPoints) explore(e.id, []);
    assert.ok(paths > 100, `chemins explores: ${paths}`);
  });

  it("le resultat provisoire s'affine : la premiere reponse choisie oriente la famille", () => {
    const r0 = refine(refinement, completions, "e.better", []);
    assert.equal(r0.provisional.family, "work");
    const r1 = refine(refinement, completions, "e.better", ["study"]);
    assert.equal(r1.provisional.family, "studies");
    assert.equal(r1.questions_answered, 1);
    assert.equal(r1.complete, false);
    assert.equal(r1.next_question!.node_id, "r.study");
    const r2 = refine(refinement, completions, "e.better", ["other", "money", "bills"]);
    assert.equal(r2.complete, true);
    assert.equal(r2.provisional.subtheme, "bills_deadlines");
    assert.equal(r2.questions_answered, 3);
  });

  it("des reponses en trop apres la feuille sont ignorees", () => {
    const r = refine(refinement, completions, "e.project", ["creative", "work", "work"]);
    assert.equal(r.questions_answered, 1);
    assert.equal(r.provisional.family, "creative");
  });

  it("deterministe", () => {
    const s: Signals = { situation: ["work"], difficulties: ["feeling_overwhelmed"], hour: 9 };
    const a = refine(refinement, completions, "e.overwhelmed", [], s);
    for (let i = 0; i < 5; i++) assert.deepEqual(refine(refinement, completions, "e.overwhelmed", [], s), a);
  });
});

describe("choix par defaut", () => {
  const domain = refinement.nodes.get("r.domain")!;
  const pick = (s: Signals) => domain.answers[defaultAnswerIndex(refinement, domain, s)]!.id;

  it("sans signal : la reponse de plus forte priorite", () => assert.equal(pick({}), "work"));
  it("situation du profil", () => {
    assert.equal(pick({ situation: ["studies"] }), "study");
    assert.equal(pick({ situation: ["home"] }), "home");
  });
  it("difficulte cochee et heure", () => {
    assert.equal(pick({ difficulties: ["managing_energy"] }), "health");
    assert.equal(pick({ hour: 20 }), "home");
    assert.equal(pick({ hour: 9 }), "work");
  });
  it("ajouts recents : bonus a la famille atteignable, un signal de profil reste prioritaire", () => {
    assert.equal(pick({ recent_family_ids: ["sport_endurance"] }), "health");
    assert.equal(pick({ recent_family_ids: ["sport_endurance"], situation: ["studies"] }), "study");
  });
  it("tranches horaires", () => {
    assert.deepEqual([4, 5, 10, 11, 17, 18, 22, 23, 0].map((h) => timeBucket(h)), ["night", "morning", "morning", "afternoon", "afternoon", "evening", "evening", "night", "night"]);
    assert.equal(timeBucket(24), undefined);
    assert.equal(timeBucket(-1), undefined);
    assert.equal(timeBucket(7.5), undefined);
    assert.equal(timeBucket(undefined), undefined);
  });
});

describe("points d'entree vagues", () => {
  const m = (t: string) => matchEntryPoint(refinement, queryTokens(t))?.entry.id ?? null;
  it("mots, formes familieres et synonymes fr/en", () => {
    assert.equal(m("mieux"), "e.better");
    assert.equal(m("j'suis débordé"), "e.overwhelmed");
    assert.equal(m("overwhelmed"), "e.overwhelmed");
    assert.equal(m("je suis paumé"), "e.lost");
  });
  it("faute de frappe sur un mot de 5 lettres ou plus", () => {
    assert.equal(m("organisr"), "e.organize");
    assert.equal(m("je procrastine"), "e.motivation");
  });
  it("trop de mots en plus : pas de point d'entree", () => {
    assert.equal(m("mieux gérer la répartition des tâches ménagères dans ma famille nombreuse"), null);
  });
  it("la phrase la plus longue gagne", () => assert.equal(m("mieux m'organiser"), "e.organize"));
  it("rien de vague : aucun point d'entree", () => {
    assert.equal(m("marathon"), null);
    assert.equal(m(""), null);
  });
});
