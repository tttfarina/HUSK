import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { buildBank, BankError, loadBank } from "../src/contract/bank.ts";
import { requestSchema } from "../src/contract/request.ts";
import { validateResponse } from "../src/contract/response.ts";
import { bank, validResponse } from "./helpers.ts";

function reject(raw: unknown, expectReason?: string, stage?: "schema" | "bank") {
  const v = validateResponse(raw, bank);
  assert.equal(v.ok, false, "la reponse aurait du etre rejetee");
  if (!v.ok) {
    if (expectReason) assert.ok(v.reasons.some((r) => r.includes(expectReason)), `raisons: ${v.reasons.join(",")}`);
    if (stage) assert.equal(v.stage, stage);
  }
}

describe("banques", () => {
  it("se chargent et sont coherentes (au moins 4 familles)", () => {
    const b = loadBank();
    assert.ok(b.families.size >= 4);
    for (const id of ["sport_endurance", "study_exam", "routine_morning", "home_cleaning"]) {
      assert.ok(b.families.has(id), id);
      assert.ok(b.families.get(id)!.proposals.size >= 6, `${id}: au moins 6 propositions`);
    }
  });

  it("refusent un identifiant de question inconnu dans une proposition", () => {
    const fam = {
      schema_version: 1, bank_version: 1, family: { id: "x", label: { fr: "x", en: "x" } }, health_notice: false,
      proposals: Array.from({ length: 6 }, (_, i) => ({ id: `p.x.a${i}`, label: { fr: "a", en: "a" }, question_ids: ["q.nope"] })),
      program_templates: [{ id: "t.x.a", label: { fr: "a", en: "a" } }],
    };
    const q = {
      schema_version: 1, bank_version: 1,
      questions: [{ id: "q.a", type: "number", min: 1, max: 3, step: 1, unit: "count", default: 2, ai_default_allowed: true, label: { fr: "a", en: "a" }, reason: { fr: "a", en: "a" } }],
    };
    assert.throws(() => buildBank(q, [fam]), BankError);
  });

  it("refusent un defaut hors bornes", () => {
    const q = {
      schema_version: 1, bank_version: 1,
      questions: [{ id: "q.a", type: "number", min: 1, max: 3, step: 1, unit: "count", default: 9, ai_default_allowed: true, label: { fr: "a", en: "a" }, reason: { fr: "a", en: "a" } }],
    };
    assert.throws(() => buildBank(q, []), BankError);
  });
});

describe("requete", () => {
  const ok = { schema_version: 1, goal_text: "J'aimerais faire un marathon" };
  it("accepte une requete minimale", () => assert.ok(requestSchema.safeParse(ok).success));
  it("refuse un texte vide ou d'espaces", () => {
    assert.equal(requestSchema.safeParse({ ...ok, goal_text: "" }).success, false);
    assert.equal(requestSchema.safeParse({ ...ok, goal_text: "  \n " }).success, false);
  });
  it("refuse plus de 1000 caracteres", () => assert.equal(requestSchema.safeParse({ ...ok, goal_text: "a".repeat(1001) }).success, false));
  it("accepte emoji et 1000 caracteres", () => {
    assert.ok(requestSchema.safeParse({ ...ok, goal_text: "🏃".repeat(400) }).success);
    assert.ok(requestSchema.safeParse({ ...ok, goal_text: "a".repeat(1000) }).success);
  });
  it("refuse un champ inconnu (ex. prenom)", () => assert.equal(requestSchema.safeParse({ ...ok, first_name: "X" }).success, false));
  it("refuse un e-mail ou un numero dans le but", () => {
    assert.equal(requestSchema.safeParse({ ...ok, goal_text: "ecris a a@b.fr" }).success, false);
    assert.equal(requestSchema.safeParse({ ...ok, goal_text: "appelle le 06 12 34 56 78" }).success, false);
  });
  it("borne le niveau declare a 1..5", () => {
    assert.ok(requestSchema.safeParse({ ...ok, declared_level: 5 }).success);
    assert.equal(requestSchema.safeParse({ ...ok, declared_level: 6 }).success, false);
    assert.equal(requestSchema.safeParse({ ...ok, declared_level: 2.5 }).success, false);
  });
  it("le resume de profil est ferme (pas de texte libre, pas de champ inconnu)", () => {
    assert.ok(requestSchema.safeParse({ ...ok, profile_summary: { age_band: "25_34", energy_peak: "morning" } }).success);
    assert.equal(requestSchema.safeParse({ ...ok, profile_summary: { age_band: "1990-05-01" } }).success, false);
    assert.equal(requestSchema.safeParse({ ...ok, profile_summary: { name: "X" } }).success, false);
  });
});

describe("reponse du modele : validation stricte", () => {
  it("accepte une reponse valide", () => assert.equal(validateResponse(validResponse(), bank).ok, true));

  it("accepte unknown vide", () => {
    const r = { schema_version: 1, goal_family: "unknown", proposal_ids: [], questions_by_proposal: [], defaults: [], program_template_id: null };
    assert.equal(validateResponse(r, bank).ok, true);
  });
  it("rejette unknown avec contenu", () => {
    const r = { ...validResponse(), goal_family: "unknown" };
    reject(r, "unknown_family_must_be_empty", "bank");
  });

  it("rejette un champ inconnu (texte libre)", () => reject({ ...validResponse(), message: "bonjour" }, "unrecognized_keys", "schema"));
  it("rejette une mauvaise version de schema", () => reject({ ...validResponse(), schema_version: 2 }, undefined, "schema"));
  it("rejette un type incorrect", () => reject({ ...validResponse(), proposal_ids: "p.sport.training" }, undefined, "schema"));
  it("rejette un objet non objet", () => {
    reject(null);
    reject([]);
    reject("texte");
  });

  it("rejette une famille inconnue", () => reject({ ...validResponse(), goal_family: "admin" }, "unknown_family", "bank"));
  it("rejette une proposition inconnue (la reponse entiere)", () => {
    const r = validResponse();
    r.proposal_ids[1] = "p.hack.root";
    reject(r, "unknown_proposal", "bank");
  });
  it("rejette une proposition d'une autre famille", () => {
    const r = validResponse();
    r.proposal_ids[1] = "p.home.sorting";
    reject(r, "unknown_proposal");
  });
  it("rejette moins de 3 propositions", () => {
    const r = validResponse();
    r.proposal_ids = ["p.sport.training", "p.sport.rest"];
    r.questions_by_proposal = [];
    reject(r, "too_few_proposals");
  });
  it("rejette plus de 6 propositions", () => {
    const r = validResponse();
    r.proposal_ids = [...bank.families.get("sport_endurance")!.proposals.keys()].slice(0, 7);
    reject(r, undefined, "schema");
  });
  it("rejette une proposition en double", () => {
    const r = validResponse();
    r.proposal_ids = ["p.sport.training", "p.sport.training", "p.sport.rest"];
    reject(r, "duplicate_proposal");
  });
  it("rejette une question inconnue", () => {
    const r = validResponse();
    r.questions_by_proposal[0].question_ids.push("q.invented");
    reject(r, "unknown_question");
  });
  it("rejette une question non autorisee pour la proposition", () => {
    const r = validResponse();
    r.questions_by_proposal[1].question_ids.push("q.rooms");
    reject(r, "question_not_allowed_for_proposal");
  });
  it("rejette plus de 6 questions par proposition", () => {
    const r = validResponse();
    r.questions_by_proposal[0].question_ids = ["q.start_date", "q.target_date", "q.level", "q.sessions_per_week", "q.days", "q.session_minutes", "q.session_types"];
    reject(r, undefined, "schema");
  });
  it("rejette des questions pour une proposition non choisie", () => {
    const r = validResponse();
    r.questions_by_proposal[0].proposal_id = "p.sport.gear";
    reject(r, "questions_for_unselected_proposal");
  });
  it("rejette une question en double", () => {
    const r = validResponse();
    r.questions_by_proposal[0].question_ids = ["q.days", "q.days"];
    reject(r, "duplicate_question");
  });

  it("rejette une valeur par defaut hors bornes", () => {
    const r = validResponse();
    r.defaults[0].value = 7; // max 6
    reject(r, "default_out_of_bounds");
  });
  it("rejette une valeur hors pas", () => {
    const r = validResponse();
    r.defaults[0].value = 2.5;
    reject(r, "default_off_step");
  });
  it("rejette une option inconnue", () => {
    const r = validResponse();
    r.defaults[1].value = "tomorrow";
    reject(r, "default_unknown_option");
  });
  it("rejette une liste d'options avec inconnue ou doublon", () => {
    const r = validResponse();
    r.defaults[2].value = ["tue", "funday"];
    reject(r, "default_unknown_option");
    r.defaults[2].value = ["tue", "tue"];
    reject(r, "default_duplicate_option");
  });
  it("rejette un type de valeur incorrect", () => {
    const r = validResponse();
    r.defaults[0].value = "trois";
    reject(r, "default_not_a_number");
  });
  it("rejette une valeur par defaut pour une question non posee", () => {
    const r = validResponse();
    r.defaults.push({ question_id: "q.bedtime", value: "22:30" });
    reject(r, "default_for_unasked_question");
  });
  it("rejette une valeur par defaut pour une question interdite (niveau, date, sante)", () => {
    const r = validResponse();
    r.defaults.push({ question_id: "q.level", value: 3 });
    reject(r, "default_not_allowed_for_question");
    const r2 = validResponse();
    r2.defaults.push({ question_id: "q.start_date", value: "2027-01-04" });
    reject(r2, "default_not_allowed_for_question");
  });
  it("rejette plus de 10 valeurs par defaut", () => {
    const r = validResponse();
    r.defaults = Array.from({ length: 11 }, () => ({ question_id: "q.days", value: [] }));
    reject(r, undefined, "schema");
  });
  it("rejette un modele de programme inconnu ou d'une autre famille", () => {
    const r = validResponse();
    r.program_template_id = "t.home.room_cycle";
    reject(r, "unknown_template");
    r.program_template_id = "t.invented";
    reject(r, "unknown_template");
  });
  it("respecte la restriction de familles autorisees", () => {
    const v = validateResponse(validResponse(), bank, { allowedFamilyIds: ["home_cleaning"] });
    assert.equal(v.ok, false);
  });
  it("les codes de rejet ne contiennent jamais la valeur du modele", () => {
    const r = validResponse();
    r.proposal_ids[1] = "SECRET-INJECTED-VALUE";
    const v = validateResponse(r, bank);
    assert.equal(v.ok, false);
    if (!v.ok) assert.equal(JSON.stringify(v.reasons).includes("SECRET-INJECTED-VALUE"), false);
  });
});
