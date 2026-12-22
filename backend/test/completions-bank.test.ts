import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { buildCompletionBank } from "../src/contract/completions.ts";
import { buildRefinementBank, MAX_DEPTH } from "../src/contract/refinement.ts";
import { completions, engine, plans, rawCompletions, rawRefinement, refinement } from "./completion-helpers.ts";

const EXPECTED_FAMILIES = [
  "work", "studies", "home", "shopping", "family", "routine", "sport_endurance",
  "health", "sleep", "finance_admin", "learning", "creative", "social",
];

describe("banque de completions", () => {
  it("contient au moins 300 entrees sur les 13 familles prevues", () => {
    assert.ok(completions.entries.length >= 300, `entrees: ${completions.entries.length}`);
    assert.deepEqual([...completions.families.keys()].sort(), [...EXPECTED_FAMILIES].sort());
  });

  it("chaque famille a au moins 5 sous-themes de 5 entrees au moins (4 pour la regle de feuille)", () => {
    for (const fam of EXPECTED_FAMILIES) {
      const subs = new Map<string, number>();
      for (const e of completions.entries.filter((x) => x.family === fam)) subs.set(e.subtheme, (subs.get(e.subtheme) ?? 0) + 1);
      assert.ok(subs.size >= 5, `${fam}: ${subs.size} sous-themes`);
      for (const [s, n] of subs) assert.ok(n >= 4, `${fam}/${s}: ${n} entrees`);
    }
  });

  it("textes fr et en non vides, sans chiffre, sans ponctuation finale", () => {
    for (const e of completions.entries) {
      for (const lang of ["fr", "en"] as const) {
        assert.ok(e.text[lang].length >= 6 && e.text[lang].length <= 90, e.id);
        assert.ok(!/\d/.test(e.text[lang]), `${e.id}: chiffre`);
        assert.ok(!/[.!?]$/.test(e.text[lang]), `${e.id}: ponctuation finale`);
      }
    }
  });

  it("mots courants : au moins 5 sous-themes ou familles differentes", () => {
    for (const w of ["travail", "maison", "projet", "sommeil", "enfants", "papiers"]) {
      const r = engine.complete({ text: w });
      const distinct = new Set(r.suggestions.map((s) => `${completions.byId.get(s.id)!.family}/${completions.byId.get(s.id)!.subtheme}`));
      assert.ok(distinct.size >= 5, `${w}: ${distinct.size}`);
    }
  });
});

describe("validation de coherence des completions", () => {
  const clone = () => rawCompletions();
  const fails = (mutate: (raw: any) => void, re: RegExp) => {
    const raw = clone();
    mutate(raw);
    assert.throws(() => buildCompletionBank(raw, plans), re);
  };

  it("la banque telle quelle est valide", () => {
    assert.doesNotThrow(() => buildCompletionBank(clone(), plans));
  });
  it("id duplique", () => fails((r) => (r.completions[1].id = r.completions[0].id), /id duplique/));
  it("famille inconnue", () => fails((r) => (r.completions[0].family = "nope"), /famille inconnue/));
  it("texte fr en double (casse et accents ignores)", () =>
    fails((r) => (r.completions[1].text.fr = r.completions[0].text.fr.toUpperCase()), /texte fr en double/));
  it("texte en en double", () => fails((r) => (r.completions[1].text.en = r.completions[0].text.en), /texte en en double/));
  it("texte trop long", () => fails((r) => (r.completions[0].text.fr = "a".repeat(120)), /too_big|Too big|too_long|>/i));
  it("chiffre interdit (aucun conseil chiffre)", () => fails((r) => (r.completions[0].text.fr = "courir 10 km chaque jour"), /terme interdit/));
  it("promesse ou sujet medical interdit", () => {
    fails((r) => (r.completions[0].text.en = "get results guaranteed fast"), /terme interdit/);
    fails((r) => (r.completions[0].text.fr = "suivre un traitement chaque jour"), /terme interdit/);
  });
  it("lien de plan inconnu ou d'une autre famille", () => {
    fails((r) => {
      const e = r.completions.find((x: any) => x.family === "studies");
      e.plan_proposal_ids = ["p.sport.training"];
    }, /proposition inconnue/);
    fails((r) => {
      const e = r.completions.find((x: any) => x.family === "work");
      e.plan_proposal_ids = ["p.study.sessions"];
    }, /pas de famille de plans/);
  });
  it("famille de plans inconnue", () => fails((r) => (r.families[1].plan_family_id = "nope"), /famille de plans inconnue/));
  it("champ inconnu refuse (schema strict)", () => fails((r) => (r.completions[0].free_text = "x"), /./));
  it("popularite hors bornes", () => fails((r) => (r.completions[0].popularity = 500), /./));
  it("famille sans completion", () => fails((r) => r.families.push({ id: "vide", label: { fr: "Vide", en: "Empty" } }), /famille sans completion/));
  it("famille reservee unknown", () => fails((r) => (r.families[0].id = "unknown"), /reserve|famille inconnue/));
  it("mot-cle sans mot significatif", () => fails((r) => (r.completions[0].keywords.fr = ["de la"]), /sans mot significatif/));
});

describe("arbre d'affinage : validation", () => {
  const fails = (mutate: (raw: any) => void, re: RegExp) => {
    const raw = rawRefinement();
    mutate(raw);
    assert.throws(() => buildRefinementBank(raw, completions), re);
  };

  it("l'arbre livre est valide, profondeur <= 3, 3 a 5 reponses par question", () => {
    assert.ok(refinement.entryPoints.length >= 10);
    for (const n of refinement.nodes.values()) assert.ok(n.answers.length >= 3 && n.answers.length <= 5, n.id);
    assert.equal(MAX_DEPTH, 3);
  });
  it("noeud inconnu (impasse)", () => fails((r) => (r.nodes[0].answers[0].next = "r.nope"), /noeud inconnu/));
  it("reponse sans suite ni feuille", () => fails((r) => delete r.nodes[0].answers[0].next, /./));
  it("reponse avec suite ET feuille", () =>
    fails((r) => (r.nodes[0].answers[0].leaf = { family: "work", subtheme: "focus" }), /exactly_one|./));
  it("famille ou sous-theme inconnu dans une feuille", () => {
    fails((r) => (r.nodes[1].answers[1].leaf = { family: "nope", subtheme: "focus" }), /famille inconnue/);
    fails((r) => (r.nodes[1].answers[1].leaf = { family: "work", subtheme: "nope" }), /sous-theme inconnu/);
  });
  it("cycle refuse", () => fails((r) => (r.nodes.find((n: any) => n.id === "r.work_how").answers[0] = { id: "plan", label: { fr: "a", en: "a" }, prior: 1, next: "r.work" }), /cycle/));
  it("profondeur superieure a 3 refusee", () =>
    fails((r) => {
      // r.work_how -> r.work_deeper -> r.work_deepest : r.domain > r.work > r.work_how > ... = 4+ questions
      const a = (id: string, next?: string) => ({ id, label: { fr: id, en: id }, prior: 1, ...(next ? { next } : { leaf: { family: "work", subtheme: "focus" } }) });
      r.nodes.push({ id: "r.deep2", question: { fr: "q", en: "q" }, answers: [a("a"), a("b"), a("c")] });
      r.nodes.push({ id: "r.deep1", question: { fr: "q", en: "q" }, answers: [a("a", "r.deep2"), a("b"), a("c")] });
      r.nodes.find((n: any) => n.id === "r.work_how").answers[0] = a("plan", "r.deep1");
    }, /profondeur/));
  it("noeud inatteignable refuse", () =>
    fails((r) => r.nodes.push({ id: "r.orphan", question: { fr: "q", en: "q" }, answers: [1, 2, 3].map((i) => ({ id: `a${i}`, label: { fr: "a", en: "a" }, prior: 1, leaf: { family: "work", subtheme: "focus" } })) }), /inatteignable/));
  it("moins de 3 reponses refuse", () => fails((r) => r.nodes[3].answers.splice(2), /./));
  it("reponse reservee unknown refusee", () => fails((r) => (r.nodes[0].answers[0].id = "unknown"), /./));
  it("phrase d'entree dupliquee entre deux points d'entree", () =>
    fails((r) => r.entry_points[1].phrases.fr.push("mieux"), /deja utilisee/));
  it("phrase d'entree sans mot significatif", () => fails((r) => r.entry_points[0].phrases.fr.push("de la"), /sans mot significatif/));
  it("feuille avec trop peu de propositions de plan refusee", () => {
    const raw = rawRefinement();
    const c = rawCompletions();
    // Retire les liens de plan d'un sous-theme de la famille studies.
    for (const e of c.completions) if (e.family === "studies" && e.subtheme === "revision") e.plan_proposal_ids = [];
    const cb2 = buildCompletionBank(c, plans);
    assert.throws(() => buildRefinementBank(raw, cb2), /propositions de plan/);
  });
});
