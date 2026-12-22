import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { AGE_BANDS, BUDGETS, IDEA_CATEGORIES, MAX_AFTER_EVENT_DAYS, PLACEHOLDERS, RELATIONS, TONES, buildEventBanks, placeholdersOf } from "../src/contract/events.ts";
import { eventBanks, plans, rawEvents, rawIdeas, rawMessages } from "./completion-helpers.ts";

const clone = <T>(x: T): T => structuredClone(x);
const build = (e = rawEvents(), i = rawIdeas(), m = rawMessages()) => buildEventBanks(e, i, m, plans);
const firstType = (e: any, kind?: string) => e.event_types.find((t: any) => !kind || t.kind === kind);

describe("banques d'evenements : contenu", () => {
  const { events, ideas, messages } = eventBanks;

  it("au moins 14 types, 6 a 12 jalons chacun, les deux sens representes", () => {
    assert.ok(events.list.length >= 14, `types: ${events.list.length}`);
    for (const t of events.list) {
      assert.ok(t.milestones.length >= 6 && t.milestones.length <= 12, `${t.id}: ${t.milestones.length} jalons`);
    }
    assert.ok(events.list.filter((t) => t.kind === "countdown").length >= 8);
    assert.ok(events.list.filter((t) => t.kind === "follow_up").length >= 5);
    for (const must of ["marathon", "birthday", "wedding", "move", "trip", "exam", "interview", "party", "back_to_school", "visit", "appointment", "late_parcel", "refund_pending", "application", "complaint", "quote_pending"]) {
      assert.ok(events.types.has(`ev.${must}`), must);
    }
  });

  it("jalons : decalages coherents avec le sens, ordre chronologique, duree 1 a 600 minutes", () => {
    for (const t of events.list) {
      let previous = -Infinity;
      for (const m of t.milestones) {
        if (t.kind === "countdown") assert.ok(m.offset_days <= MAX_AFTER_EVENT_DAYS, m.id);
        else assert.ok(m.offset_days >= 0, m.id);
        assert.ok(m.offset_days >= previous, `${m.id}: ordre`);
        previous = m.offset_days;
        assert.ok(m.minutes >= 1 && m.minutes <= 600, m.id);
      }
      if (t.kind === "countdown") assert.ok(t.milestones.some((m) => m.offset_days === 0), `${t.id}: jour J`);
      else assert.equal(t.milestones[0]!.offset_days, 0, `${t.id}: suivi le jour meme`);
      assert.ok(new Set(t.milestones.map((m) => m.offset_days)).size >= 3);
    }
  });

  it("colis en retard : relances apres la date (transporteur, vendeur, reclamation, remboursement) avec modeles de messages", () => {
    const t = events.types.get("ev.late_parcel")!;
    const at = (slug: string) => t.milestones.find((m) => m.id === `ms.late_parcel.${slug}`)!;
    assert.deepEqual([at("carrier").offset_days, at("seller").offset_days, at("claim").offset_days, at("refund").offset_days], [3, 7, 14, 21]);
    for (const slug of ["carrier", "seller", "claim", "refund"]) {
      const l = at(slug).link;
      assert.equal(l?.kind, "messages");
      assert.ok(messages.usages.has((l as { usage: string }).usage));
    }
  });

  it("au moins 120 idees reparties sur toutes les relations, tranches d'age, budgets et categories", () => {
    assert.ok(ideas.ideas.length >= 120, `idees: ${ideas.ideas.length}`);
    for (const c of IDEA_CATEGORIES) assert.ok(ideas.ideas.filter((i) => i.category === c).length >= 15, c);
    for (const r of RELATIONS) assert.ok(ideas.ideas.filter((i) => i.relations.includes(r)).length >= 20, `relation ${r}`);
    for (const a of AGE_BANDS) assert.ok(ideas.ideas.filter((i) => i.age_bands.includes(a)).length >= 30, `age ${a}`);
    for (const b of BUDGETS) assert.ok(ideas.ideas.filter((i) => i.budgets.includes(b)).length >= 30, `budget ${b}`);
    for (const t of ["ev.birthday", "ev.wedding", "ev.visit", "ev.party", "ev.move", "ev.trip"]) {
      assert.ok(ideas.ideas.some((i) => i.event_type_ids.includes(t)), t);
    }
  });

  it("au moins 12 modeles de messages, trois tons en francais et en anglais, courts, marqueurs connus", () => {
    assert.ok(messages.messages.length >= 12);
    for (const m of messages.messages) {
      for (const tone of TONES) {
        for (const lang of ["fr", "en"] as const) {
          const t = m.variants[tone][lang];
          assert.ok(t.length >= 30 && t.length <= 320, `${m.id}.${tone}.${lang}: ${t.length}`);
          for (const p of placeholdersOf(t)) assert.ok((PLACEHOLDERS as readonly string[]).includes(p), `${m.id}: {${p}}`);
        }
      }
    }
  });

  it("garde-fous : aucun chiffre, prix, marque ni terme medical ou juridique dans les textes", () => {
    const all: string[] = [];
    for (const t of events.list) {
      all.push(t.label.fr, t.label.en, ...Object.values(t.assistant_line).flatMap((l) => [l.fr, l.en]));
      for (const m of t.milestones) all.push(m.label.fr, m.label.en);
    }
    for (const i of ideas.ideas) all.push(i.text.fr, i.text.en);
    for (const m of messages.messages) for (const tone of TONES) all.push(m.variants[tone].fr, m.variants[tone].en);
    for (const q of events.questions.values()) if (q.id.startsWith("eq.")) all.push(q.label.fr, q.label.en);
    for (const s of all) {
      assert.ok(!/\d/.test(s), `chiffre: ${s}`);
      assert.ok(!/[€$£%]/.test(s), `symbole: ${s}`);
      assert.ok(!/\b(prix|price|euro|dollar|gratuit|garanti|guaranteed|medecin|médecin|doctor|avocat|lawyer|tribunal|nike|amazon|apple|ikea)\b/i.test(s), `terme interdit: ${s}`);
    }
  });

  it("chaque jalon relie a un message ou a des idees pointe vers un contenu existant", () => {
    for (const t of events.list) {
      for (const m of t.milestones) {
        if (m.link?.kind === "messages") assert.ok(messages.usages.has(m.link.usage), m.id);
        if (m.link?.kind === "ideas") {
          const category = m.link.category;
          assert.ok(ideas.ideas.some((i) => i.category === category), m.id);
        }
        if (m.condition) assert.ok(t.question_ids.includes(m.condition.question_id), m.id);
      }
    }
  });

  it("precisions : valeurs par defaut dans les bornes, raison fr et en, jamais de question de date", () => {
    for (const q of events.questions.values()) {
      assert.notEqual(q.type, "date");
      assert.ok(q.reason.fr.length > 0 && q.reason.en.length > 0);
    }
    for (const t of events.list) assert.ok(t.question_ids.length <= 8);
  });
});

describe("banques d'evenements : validation (une anomalie rejette tout)", () => {
  it("les donnees d'origine passent", () => {
    build();
  });

  it("fichiers a champ inconnu, mauvaise version ou liste vide", () => {
    for (const mutate of [
      (e: any) => (e.extra = 1),
      (e: any) => (e.schema_version = 2),
      (e: any) => (e.event_types = []),
      (e: any) => (firstType(e).extra = 1),
      (e: any) => (firstType(e).milestones[0].extra = 1),
    ]) {
      const e = clone(rawEvents());
      mutate(e);
      assert.throws(() => build(e));
    }
  });

  it("type : id duplique, libelle duplique, question inconnue, mot-cle absent", () => {
    for (const mutate of [
      (e: any) => (e.event_types[1].id = e.event_types[0].id),
      (e: any) => (e.event_types[1].label = clone(e.event_types[0].label)),
      (e: any) => (firstType(e).question_ids = ["eq.nope"]),
      (e: any) => (firstType(e).keywords.fr = []),
      (e: any) => (firstType(e).keywords.en = ["x"]),
      (e: any) => (e.event_types[1].keywords.fr.push(e.event_types[0].keywords.fr[0])),
    ]) {
      const e = clone(rawEvents());
      mutate(e);
      assert.throws(() => build(e));
    }
  });

  it("jalons : nombre hors 6..12, duree hors bornes, decalage contraire au sens, ordre non chronologique", () => {
    for (const mutate of [
      (e: any) => (firstType(e).milestones = firstType(e).milestones.slice(0, 5)),
      (e: any) => (firstType(e).milestones = [...firstType(e).milestones, ...firstType(e).milestones].slice(0, 13).map((m: any, i: number) => ({ ...m, id: `ms.marathon.dup${i}` }))),
      (e: any) => (firstType(e).milestones[0].minutes = 0),
      (e: any) => (firstType(e).milestones[0].minutes = 601),
      (e: any) => (firstType(e, "countdown").milestones.at(-1).offset_days = MAX_AFTER_EVENT_DAYS + 1),
      (e: any) => (firstType(e, "follow_up").milestones[1].offset_days = -1),
      (e: any) => ([firstType(e).milestones[0].offset_days, firstType(e).milestones[1].offset_days] = [firstType(e).milestones[1].offset_days, firstType(e).milestones[0].offset_days]),
      (e: any) => (firstType(e, "follow_up").milestones[0].offset_days = 1),
      (e: any) => (firstType(e).milestones[1].id = firstType(e).milestones[0].id),
      (e: any) => (firstType(e).milestones[0].domain = "sport"),
      (e: any) => (firstType(e).milestones[0].quadrant = "urgent"),
    ]) {
      const e = clone(rawEvents());
      mutate(e);
      assert.throws(() => build(e));
    }
  });

  it("jalons : references (plan, messages, condition) inconnues ou incoherentes", () => {
    const withMilestone = (m: any) => {
      const e = clone(rawEvents());
      Object.assign(firstType(e).milestones[0], m);
      return e;
    };
    assert.throws(() => build(withMilestone({ link: { kind: "plan_proposal", id: "p.nope.nope" } })));
    assert.throws(() => build(withMilestone({ link: { kind: "messages", usage: "nope" } })));
    assert.throws(() => build(withMilestone({ link: { kind: "ideas", category: "nope" } })));
    assert.throws(() => build(withMilestone({ condition: { op: "eq", question_id: "eq.nope", value: "x" } })));
    assert.throws(() => build(withMilestone({ condition: { op: "eq", question_id: "eq.distance", value: "teleport" } })));
    assert.throws(() => build(withMilestone({ condition: { op: "includes", question_id: "eq.distance", value: "full" } })));
    assert.throws(() => build(withMilestone({ condition: { op: "gte", question_id: "eq.distance", value: 1 } })));
    // Une condition sur une question que le type ne pose pas ne serait jamais evaluee comme prevu.
    assert.throws(() => build(withMilestone({ condition: { op: "eq", question_id: "eq.venue", value: "home" } })));
    // Bornes d'une question de nombre.
    assert.throws(() => build(withMilestone({ condition: { op: "gte", question_id: "q.level", value: 99 } })));
  });

  it("questions : prefixe eq., type date refuse, defaut hors options", () => {
    for (const mutate of [
      (e: any) => (e.questions[0].id = "q.budget_custom"),
      (e: any) => e.questions.push({ id: "eq.when", type: "date", default_rule: "none", ai_default_allowed: false, label: { fr: "Quand ?", en: "When?" }, reason: { fr: "Pour dater.", en: "To date." } }),
      (e: any) => (e.questions[0].default = "inexistant"),
      (e: any) => e.questions.push(clone(e.questions[0])),
    ]) {
      const e = clone(rawEvents());
      mutate(e);
      assert.throws(() => build(e));
    }
  });

  it("contenu interdit : chiffre, prix, marque, promesse, medical", () => {
    for (const bad of ["Courir 10 km", "Un cadeau à 20 €", "Acheter chez Amazon", "Résultat garanti", "Voir un médecin", "Faire un régime alimentaire", "Pay the price", "Get a guarantee: guaranteed"]) {
      const e = clone(rawEvents());
      firstType(e).milestones[0].label.fr = bad;
      assert.throws(() => build(e), bad);
      const e2 = clone(rawEvents());
      firstType(e2).milestones[0].label.en = bad;
      assert.throws(() => build(e2), bad);
      const i = clone(rawIdeas());
      i.ideas[0].text.fr = bad;
      assert.throws(() => build(rawEvents(), i), bad);
    }
  });

  it("idees : id duplique, texte duplique, relation vide, enumeration inconnue, evenement inconnu, champ en trop", () => {
    for (const mutate of [
      (i: any) => (i.ideas[1].id = i.ideas[0].id),
      (i: any) => (i.ideas[1].text = clone(i.ideas[0].text)),
      (i: any) => (i.ideas[0].relations = []),
      (i: any) => (i.ideas[0].relations = ["neighbour"]),
      (i: any) => (i.ideas[0].age_bands = ["baby"]),
      (i: any) => (i.ideas[0].budgets = ["free"]),
      (i: any) => (i.ideas[0].category = "recipe"),
      (i: any) => (i.ideas[0].event_type_ids = ["ev.nope"]),
      (i: any) => (i.ideas[0].popularity = 0),
      (i: any) => (i.ideas[0].price = "12"),
      (i: any) => (i.ideas[0].text.fr = "un mug."),
      (i: any) => (i.ideas[0].relations = ["friend", "friend"]),
    ]) {
      const i = clone(rawIdeas());
      mutate(i);
      assert.throws(() => build(rawEvents(), i));
    }
  });

  it("messages : menace, conseil juridique, pression, marqueur inconnu, accolade isolee, ton identique, usage inconnu", () => {
    const bads = [
      "Bonjour, sinon je contacterai mon avocat au sujet de {item}. Merci de répondre vite. {sender}",
      "Bonjour, je connais mes droits au sujet de {item} et je vais les faire valoir. {sender}",
      "Bonjour, ceci est une mise en demeure de répondre sur {item} avant la fin de la semaine. {sender}",
      "Bonjour, je laisserai un mauvais avis sur {item} si rien ne bouge. Merci de votre aide. {sender}",
      "Bonjour {recipient}, je veux une réponse immédiatement pour {item}, merci de faire vite. {sender}",
      "Bonjour {nom}, je reviens vers vous au sujet de {item}. Merci de votre aide précieuse. {sender}",
      "Bonjour {recipient, je reviens vers vous au sujet de {item}. Merci de votre aide précieuse. {sender}",
      "Bonjour, je vous contacte au sujet de {item} pour 25 euros. Merci de votre aide précieuse. {sender}",
    ];
    for (const bad of bads) {
      const m = clone(rawMessages());
      m.messages[0].variants.gentle.fr = bad;
      assert.throws(() => build(rawEvents(), rawIdeas(), m), bad);
    }
    const same = clone(rawMessages());
    same.messages[0].variants.neutral.fr = same.messages[0].variants.gentle.fr;
    assert.throws(() => build(rawEvents(), rawIdeas(), same));
    const dup = clone(rawMessages());
    dup.messages[1].variants.gentle.en = dup.messages[0].variants.gentle.en;
    assert.throws(() => build(rawEvents(), rawIdeas(), dup));
    const tooShort = clone(rawMessages());
    tooShort.messages[0].variants.gentle.fr = "Bonjour.";
    assert.throws(() => build(rawEvents(), rawIdeas(), tooShort));
    const unknownEvent = clone(rawMessages());
    unknownEvent.messages[0].event_type_ids = ["ev.nope"];
    assert.throws(() => build(rawEvents(), rawIdeas(), unknownEvent));
    // Un usage retire : les jalons qui y renvoient sont rejetes.
    const noUsage = clone(rawMessages());
    noUsage.messages = noUsage.messages.filter((m: any) => m.usage !== "carrier_followup");
    assert.throws(() => build(rawEvents(), rawIdeas(), noUsage));
  });

  it("identifiants uniques entre les trois fichiers", () => {
    const i = clone(rawIdeas());
    i.ideas[0].id = "ev.marathon";
    assert.throws(() => build(rawEvents(), i));
    const m = clone(rawMessages());
    m.messages[0].id = rawIdeas().ideas[0].id;
    assert.throws(() => build(rawEvents(), rawIdeas(), m));
  });
});
