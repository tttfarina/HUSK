import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { validateTurnOutput } from "../src/assistant/validate.ts";
import { goodOutput, input } from "./assistant-helpers.ts";

const task = (over: Record<string, unknown> = {}) => ({ type: "create_task", title: "Appeler", date: "2026-12-24", start_time: "14:00", duration_minutes: 20, ...over });
const out = (actions: unknown[], over: Record<string, unknown> = {}) => goodOutput({ actions, ...over });
const codes = (raw: unknown, i = input()): string[] => {
  const r = validateTurnOutput(raw, i);
  assert.equal(r.ok, false, "devait etre rejete");
  return r.ok ? [] : r.codes;
};
const ok = (raw: unknown, i = input()) => {
  const r = validateTurnOutput(raw, i);
  assert.equal(r.ok, true, r.ok ? "" : r.codes.join(","));
  return r.ok ? r.value : (undefined as never);
};

describe("validation : reponses valides", () => {
  it("tache simple, identifiants attribues", () => {
    const v = ok(out([task(), task({ title: "B", start_time: "16:00" })]));
    assert.deepEqual(v.actions.map((a) => a.id), ["a1", "a2"]);
  });
  it("sans date ni heure ; sans action (reponse seule)", () => {
    ok(out([task({ date: undefined, start_time: undefined })]));
    ok(out([]));
  });
  it("null accepte pour un champ absent, retire de la sortie", () => {
    const v = ok(out([{ ...task(), date: null, start_time: null }]));
    assert.equal("date" in v.actions[0]!, false);
  });
  it("sous-taches d'une tache creee dans la meme reponse ou d'un element existant", () => {
    ok(out([task({ id: "p1" }), { type: "create_subtasks", parent_ref: "p1", subtasks: [{ title: "a", duration_minutes: 10 }] }]));
    ok(out([{ type: "create_subtasks", parent_ref: "t2", subtasks: [{ title: "a", duration_minutes: 10 }] }]));
  });
  it("plan d'evenement a rebours", () => {
    ok(
      out([
        {
          type: "create_event_plan",
          title: "Demenagement",
          event_kind: "moving",
          event_date: "2027-01-16",
          milestones: [
            { title: "Cartons", date: "2026-12-28", duration_minutes: 60, subtasks: [{ title: "Acheter", duration_minutes: 20 }, { title: "Remplir", duration_minutes: 40 }] },
            { title: "Jour J", date: "2027-01-16", duration_minutes: 240 },
            { title: "Remerciements", date: "2027-01-20", duration_minutes: 15 },
          ],
        },
      ]),
    );
  });
  it("deplacement valide ; clarification sans action", () => {
    ok(out([{ type: "reschedule", ref: "t2", new_date: "2026-12-29", reason: "Journee trop chargee" }]));
    ok(out([], { clarification: { question: "Quelle tache ?", choices: [{ id: "a", label: "Rapport" }, { id: "b", label: "Banque" }] } }));
  });
  it("liste de courses dedoublonnee, textes normalises", () => {
    const v = ok(out([{ type: "add_shopping", items: [{ name: "Lait" }, { name: "  lait " }, { name: "Pain" }] }]));
    assert.deepEqual((v.actions[0] as { items: { name: string }[] }).items.map((x) => x.name), ["Lait", "Pain"]);
  });
});

describe("validation : schema et dates", () => {
  it("champ inconnu, type inconnu, JSON de mauvaise forme", () => {
    assert.ok(codes({ ...goodOutput(), extra: 1 })[0]!.includes("unrecognized_keys"));
    assert.ok(codes(out([{ type: "format_disk" }])).length > 0);
    assert.ok(codes("pas un objet").length > 0);
  });
  it("date passee, hors fenetre de 2 ans, inexistante", () => {
    assert.ok(codes(out([task({ date: "2026-12-21" })])).includes("actions.0.date:date_past"));
    assert.ok(codes(out([task({ date: "2029-01-01" })])).includes("actions.0.date:date_out_of_window"));
    assert.ok(codes(out([task({ date: "2027-02-30" })]))[0]!.startsWith("actions.*.date"));
    ok(out([task({ date: "2026-12-22", start_time: "16:00" })]));
    ok(out([task({ date: "2028-12-21", start_time: undefined })]));
  });
  it("heure sans date ; heure deja passee aujourd'hui ; debordement apres minuit", () => {
    assert.ok(codes(out([task({ date: undefined })])).includes("actions.0.start_time:time_without_date"));
    assert.ok(codes(out([task({ date: "2026-12-22", start_time: "09:00" })])).includes("actions.0.start_time:time_past"));
    assert.ok(codes(out([task({ start_time: "23:50", duration_minutes: 30 })])).includes("actions.0:crosses_midnight"));
  });
  it("jalon apres l'evenement (plus de 14 jours), jalon passe, sous-taches plus longues que le jalon", () => {
    const plan = (m: unknown) => out([{ type: "create_event_plan", title: "X", event_kind: "other", event_date: "2027-01-16", milestones: [m] }]);
    assert.ok(codes(plan({ title: "t", date: "2027-02-01", duration_minutes: 30 })).includes("actions.0.milestones.0:after_event"));
    assert.ok(codes(plan({ title: "t", date: "2026-12-20", duration_minutes: 30 })).includes("actions.0.milestones.0.date:date_past"));
    assert.ok(codes(plan({ title: "t", date: "2026-12-30", duration_minutes: 30, subtasks: [{ title: "a", duration_minutes: 30 }, { title: "b", duration_minutes: 30 }] })).includes("actions.0.milestones.0:subtasks_exceed_parent"));
  });
});

describe("validation : references, conflits, charge", () => {
  it("reference inconnue ou terminee ; parent inconnu ou declare apres", () => {
    assert.ok(codes(out([{ type: "reschedule", ref: "zz9", new_date: "2026-12-29", reason: "x" }])).includes("actions.0:ref_unknown"));
    const done = input({ items: [{ ref: "d1", kind: "task", title: "Fini", date: "2026-12-23", done: true }] });
    assert.ok(codes(out([{ type: "schedule", ref: "d1", date: "2026-12-29" }]), done).includes("actions.0:ref_done"));
    assert.ok(codes(out([{ type: "create_subtasks", parent_ref: "nope", subtasks: [{ title: "a", duration_minutes: 10 }] }])).includes("actions.0:parent_unknown"));
    assert.ok(
      codes(out([{ type: "create_subtasks", parent_ref: "p1", subtasks: [{ title: "a", duration_minutes: 10 }] }, task({ id: "p1" })])).includes("actions.0:parent_later"),
    );
  });
  it("deplacement sans effet", () => {
    assert.ok(codes(out([{ type: "reschedule", ref: "t2", new_date: "2026-12-23", reason: "x" }])).includes("actions.0:noop"));
  });
  it("conflit avec un element existant et entre deux nouveaux elements", () => {
    assert.ok(codes(out([task({ date: "2026-12-23", start_time: "10:10" })])).includes("actions.0:time_conflict"));
    assert.ok(codes(out([task({ start_time: "14:00" }), task({ start_time: "14:10" })])).includes("actions.1:time_conflict"));
    ok(out([task({ date: "2026-12-23", start_time: "10:15" })]));
  });
  it("un element deplace libere son ancien creneau", () => {
    ok(out([{ type: "reschedule", ref: "t1", new_date: "2026-12-23", new_start_time: "10:05", reason: "Un peu plus tard" }]));
  });
  it("jour surcharge (taches existantes comprises) ; trop de taches au total", () => {
    assert.ok(codes(out([task({ date: "2026-12-23", start_time: undefined, duration_minutes: 480 })])).includes("day:overloaded"));
    const subs = (n: number) => ({ type: "create_subtasks", parent_ref: "t2", subtasks: Array.from({ length: n }, (_, k) => ({ title: `s${k}`, duration_minutes: 5 })) });
    assert.ok(codes(out([subs(12), subs(12), subs(12), subs(12)])).includes("actions:too_many_tasks"));
  });
  it("identifiants d'action en double ou qui copient une reference du contexte", () => {
    assert.ok(codes(out([task({ id: "x1" }), task({ id: "x1", start_time: "16:00" })])).includes("actions.1:duplicate_id"));
    assert.ok(codes(out([task({ id: "t1" })])).includes("actions.0:duplicate_id"));
  });
  it("clarification avec actions ; choix en double", () => {
    const q = { question: "Quoi ?", choices: [{ id: "a", label: "A" }, { id: "b", label: "a" }] };
    const c = codes(out([task()], { clarification: q }));
    assert.ok(c.includes("clarification:with_actions"));
    assert.ok(c.includes("clarification:duplicate_choice_label"));
  });
});

describe("validation : contenu interdit", () => {
  const bad = ["Voir https://evil.example", "ecris a x@y.fr", "appelle 06 12 34 56 78", "va sur www.truc.fr", "a\u202Eb"];
  for (const s of bad) {
    it(`reply : ${JSON.stringify(s)}`, () => assert.ok(codes(out([], { reply: s })).some((c) => c.startsWith("reply:forbidden_"))));
    it(`titre, note, raison, sous-tache, course, question : ${JSON.stringify(s)}`, () => {
      assert.ok(codes(out([task({ title: s })])).some((c) => c.includes(".title:forbidden_")));
      assert.ok(codes(out([{ type: "add_note", text: s }])).some((c) => c.includes(".text:forbidden_")));
      assert.ok(codes(out([{ type: "reschedule", ref: "t2", new_date: "2026-12-29", reason: s }])).some((c) => c.includes(".reason:forbidden_")));
      assert.ok(codes(out([{ type: "create_subtasks", parent_ref: "t2", subtasks: [{ title: s, duration_minutes: 10 }] }])).some((c) => c.includes("subtasks.0.title:forbidden_")));
      assert.ok(codes(out([{ type: "add_shopping", items: [{ name: s }] }])).some((c) => c.includes("items.0.name:forbidden_")));
      assert.ok(codes(out([], { clarification: { question: s, choices: [{ id: "a", label: "A" }, { id: "b", label: "B" }] } })).some((c) => c.includes("question:forbidden_")));
    });
  }
  it("les codes ne contiennent jamais de valeur venant du modele", () => {
    const secret = "SECRET-VALEUR-123";
    const c = codes(out([task({ title: `${secret} https://x.io`, ref: secret })], { reply: `${secret} a@b.fr` }));
    assert.ok(c.every((x) => !x.includes(secret)));
    const c2 = codes({ ...goodOutput(), [secret]: 1 });
    assert.ok(c2.every((x) => !x.includes(secret)));
  });
});
