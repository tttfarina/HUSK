import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { repairModelOutput } from "../src/assistant/repair.ts";
import { fixHints } from "../src/assistant/prompt.ts";
import { validateTurnOutput } from "../src/assistant/validate.ts";
import { goodOutput, input } from "./assistant-helpers.ts";

const task = (over: Record<string, unknown> = {}) => ({ type: "create_task", title: "Refaire mon CV", duration_minutes: 120, ...over });
const sub = (parent_ref: string) => ({ type: "create_subtasks", parent_ref, subtasks: [{ title: "a", duration_minutes: 10 }] });
const run = (actions: unknown[], i = input()) => validateTurnOutput(goodOutput({ actions }), i);

describe("reparation deterministe des references", () => {
  it("parent_ref numerique ou jamais declare, une seule tache creee avant : relie a cette tache", () => {
    for (const bad of ["1", "g1", "Refaire mon CV"]) {
      const r = run([task(), sub(bad)]);
      assert.equal(r.ok, true, bad);
      if (r.ok) {
        assert.equal(r.repairs, 1);
        const [t, s] = r.value.actions;
        assert.equal((s as { parent_ref: string }).parent_ref, t!.id);
      }
    }
  });
  it("titre exact (accents et casse ignores) d'une tache creee parmi plusieurs : remplace par son id", () => {
    const r = run([task({ id: "x1", title: "Ecrire le rapport" }), task({ id: "x2", title: "Préparer l'exposé" }), sub("preparer l'expose")]);
    assert.equal(r.ok, true);
    if (r.ok) assert.equal((r.value.actions[2] as { parent_ref: string }).parent_ref, "x2");
  });
  it("ambigu (plusieurs taches, aucun titre ne correspond) : pas de reparation, rejet", () => {
    const r = run([task({ id: "x1" }), task({ id: "x2", title: "Autre" }), sub("zzz")]);
    assert.equal(r.ok, false);
    if (!r.ok) assert.ok(r.codes.includes("actions.2:parent_unknown"));
  });
  it("reference du contexte mal ecrite (casse) ou titre exact d'un element : remplacee par la reference", () => {
    const i = input();
    const t = i.items.find((x) => !x.done && x.date)!;
    const a = run([sub(t.ref.toUpperCase())], i);
    assert.equal(a.ok, true);
    if (a.ok) assert.equal((a.value.actions[0] as { parent_ref: string }).parent_ref, t.ref);
    const b = run([sub(t.title)], i);
    assert.equal(b.ok, true);
    if (b.ok) assert.equal(b.repairs, 1);
  });
  it("ref inventee de schedule : jamais reparee ; ref en casse differente : reparee", () => {
    const i = input();
    const ref = i.items.find((x) => !x.done)!.ref;
    const bad = run([{ type: "schedule", ref: "t99", date: "2026-12-30", duration_minutes: 15 }], i);
    assert.equal(bad.ok, false);
    if (!bad.ok) assert.ok(bad.codes.includes("actions.0:ref_unknown"));
    const r = run([{ type: "schedule", ref: ref.toUpperCase(), date: "2027-02-01", duration_minutes: 15 }], i);
    assert.equal(r.ok, true);
    if (r.ok) assert.equal(r.repairs, 1);
  });
  it("un element termine n'est jamais choisi ; l'entree n'est pas modifiee ; aucun contenu invente", () => {
    const i = { ...input(), items: [{ ref: "d1", kind: "task" as const, title: "Fini", done: true }] };
    const raw = goodOutput({ actions: [sub("Fini")] });
    const before = JSON.stringify(raw);
    const r = repairModelOutput(raw, i);
    assert.equal(r.repairs, 0);
    assert.equal(JSON.stringify(raw), before);
    const raw2 = goodOutput({ actions: [task(), sub("1")] });
    const fixed = repairModelOutput(raw2, input()).value as { actions: Record<string, unknown>[] };
    assert.equal(fixed.actions[0]!.title, "Refaire mon CV");
    assert.deepEqual(fixed.actions[1]!.subtasks, [{ title: "a", duration_minutes: 10 }]);
    assert.equal(repairModelOutput("pas un objet", input()).repairs, 0);
  });
});

describe("consignes de correction v3", () => {
  it("time_conflict : creneaux occupes (references, jamais de titres)", () => {
    const i = input();
    const h = fixHints(["actions.0:time_conflict"], i).join(" ");
    assert.match(h, /Busy slots: \d{4}-\d\d-\d\d \d\d:\d\d-\d\d:\d\d \(\w+\)/);
    for (const it of i.items) assert.ok(!h.includes(it.title));
  });
  it("ref_unknown : refs valides et alternative create_task ; parent_unknown : id a reutiliser", () => {
    const i = input();
    assert.match(fixHints(["actions.0:ref_unknown"], i)[0]!, /exactly one of: .*create_task/);
    assert.match(fixHints(["actions.1:parent_unknown"], i)[0]!, /reuse it/);
  });
});

describe("reparation : schedule d'une tache creee dans le meme tour", () => {
  it("ref = id declare ou unique tache creee : l'heure est reportee sur la tache, schedule retire", () => {
    for (const ref of ["g1", "zzz"]) {
      const r = run([task({ id: ref === "g1" ? "g1" : undefined, date: "2026-12-26" }), { type: "schedule", ref, date: "2026-12-26", start_time: "19:00", duration_minutes: 30 }]);
      assert.equal(r.ok, true, ref);
      if (r.ok) {
        assert.equal(r.value.actions.length, 1);
        const t = r.value.actions[0] as { start_time?: string; duration_minutes: number };
        assert.equal(t.start_time, "19:00");
        assert.equal(t.duration_minutes, 120);
        assert.equal(r.repairs, 1);
      }
    }
  });
  it("date differente de celle de la tache, ou aucune tache creee : pas de reparation", () => {
    const a = run([task({ date: "2026-12-26" }), { type: "schedule", ref: "zzz", date: "2026-12-30", duration_minutes: 30 }]);
    assert.equal(a.ok, false);
    const b = run([{ type: "schedule", ref: "t6", date: "2026-12-30", duration_minutes: 30 }]);
    assert.equal(b.ok, false);
  });
});

describe("reparation : doublon d'un element existant", () => {
  it("create_task au titre exact d'un element + sous-taches : on decoupe l'element existant", () => {
    const i = input();
    const t = i.items.find((x) => !x.done)!;
    const r = run([task({ id: "q1", title: t.title, date: "2026-12-23", start_time: "10:00" }), sub("q1")], i);
    assert.equal(r.ok, true);
    if (r.ok) {
      assert.equal(r.value.actions.length, 1);
      assert.equal((r.value.actions[0] as { parent_ref: string }).parent_ref, t.ref);
      assert.equal(r.repairs, 1);
    }
  });
  it("titre different : la tache creee est conservee", () => {
    const r = run([task({ id: "q1", title: "Totalement autre" }), sub("q1")]);
    assert.equal(r.ok, true);
    if (r.ok) assert.equal(r.value.actions.length, 2);
  });
});

describe("consignes v3 supplementaires", () => {
  it("time_past : heure courante et demain ; ref_unknown sans element : create_task ou question", () => {
    const i = { ...input(), local_time: "15:30" };
    assert.match(fixHints(["actions.0.start_time:time_past"], i)[0]!, /it is 15:30 on 2026-12-22.*tomorrow \(2026-12-23\)/);
    assert.match(fixHints(["actions.0:ref_unknown"], { ...i, items: [] })[0]!, /no item to move.*create_task/);
  });
});
