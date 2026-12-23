import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { conversationIssues, MAX_QUESTIONS_IN_A_ROW, questionsAsked, replyBeforeQuestion, statedDays, tidyDayLabel } from "../src/assistant/conversation.ts";
import { userPayload } from "../src/assistant/prompt.ts";
import { validateTurnOutput } from "../src/assistant/validate.ts";
import { runAssistantTurn } from "../src/assistant/turn.ts";
import { MAX_HISTORY_SENT, type TurnContent } from "../src/contract/assistant.ts";
import { answerFor, DIALOGUES, dialogueProblems } from "../src/eval/dialogue-cases.ts";
import { fakeModel, input, okCall } from "./assistant-helpers.ts";

type History = { role: "user" | "assistant"; text: string }[];
const talk = (n: number): History => Array.from({ length: n }, (_, i): History => [{ role: "user", text: `reponse ${i}` }, { role: "assistant", text: `D'accord. Question ${i} ?` }]).flat();
const question = (text = "Vous serez combien ?", reply = "C'est noté.") => ({
  schema_version: 1, scope: "needs_clarification", reply, actions: [],
  clarification: { question: text, choices: [{ id: "a", label: "Moins de 10" }, { id: "b", label: "Une vingtaine" }] },
});
const event = (date: string) => ({
  schema_version: 1, scope: "in_scope", reply: "Voici les étapes.", clarification: null,
  actions: [{ type: "create_event_plan", title: "Fête", event_kind: "party", event_date: date, milestones: [{ title: "Inviter", date: "2026-12-28", duration_minutes: 30 }] }],
});
const content = (o: unknown) => o as TurnContent;
const o = { models: { primary: "m/p", fallback: "m/f" } };

describe("conversation : une question a la fois", () => {
  it("compte les questions d'affilee ; une reponse sans question remet a zero ; deux phrases a la suite = un tour", () => {
    assert.equal(questionsAsked([]), 0);
    assert.equal(questionsAsked(talk(3)), 3);
    assert.equal(questionsAsked([...talk(2), { role: "user", text: "ok" }, { role: "assistant", text: "Voici les étapes." }]), 0);
    assert.equal(questionsAsked([{ role: "user", text: "fête" }, { role: "assistant", text: "Super !" }, { role: "assistant", text: "Quand ?" }]), 1);
  });
  it("le modele recoit le compte, puis l'ordre d'agir ; l'historique garde la demande de depart", () => {
    const ctx = (h: History) => JSON.parse(userPayload(input({ items: [], history: h }))).context;
    assert.equal(ctx([]).questions_asked, 0);
    assert.equal(ctx(talk(2)).questions_asked, 2);
    assert.equal("act_now" in ctx(talk(2)), false);
    assert.equal(ctx(talk(MAX_QUESTIONS_IN_A_ROW)).act_now, true);
    assert.ok(MAX_HISTORY_SENT >= MAX_QUESTIONS_IN_A_ROW * 2);
  });
  it("la question ne figure qu'une fois : retiree de la phrase, accuse de reception s'il ne reste rien", () => {
    assert.equal(replyBeforeQuestion("Super idée ! Quand la fais-tu ?", "fr"), "Super idée !");
    assert.equal(replyBeforeQuestion("C'est pour quand ?", "fr"), "D'accord.");
    assert.equal(replyBeforeQuestion("When is it?", "en"), "Okay.");
    assert.equal(replyBeforeQuestion("Samedi 9, c'est noté", "fr"), "Samedi 9, c'est noté");
  });
  it("jours nommes en francais et en anglais", () => {
    assert.deepEqual([...statedDays(["le 14 février", "Friday January 29", "le 1er août", "3rd of March"])].sort(), ["01-29", "02-14", "03-03", "08-01"]);
    assert.equal(statedDays(["en mai", "20 personnes", "mars"]).size, 0);
  });
  it("jours proposes : le serveur calcule le jour de semaine et ecrit la date en toutes lettres", () => {
    const fr = (s: string) => tidyDayLabel(s, "2026-12-22", "fr");
    const en = (s: string) => tidyDayLabel(s, "2026-12-22", "en");
    assert.equal(en("Monday 2027-01-03"), "Sunday January 3");
    assert.equal(en("Monday, January 3 at 10:00"), "Sunday January 3 at 10:00");
    assert.equal(en("Saturday January 9"), "Saturday January 9");
    assert.equal(fr("Samedi 10 janvier"), "Dimanche 10 janvier");
    assert.equal(fr("2027-08-01"), "Dimanche 1er août");
    for (const s of ["Pas encore décidé", "Une vingtaine", "Samedi prochain", "Le 30 février", "lundi 30 février", "2027-13-40"]) assert.equal(fr(s), s);
  });
  it("defauts : plan trop tot, jour different, date inventee, question repetee, question de trop", () => {
    const first = (message: string) => ({ message, history: [] as History });
    const after = (message: string) => ({ message, history: [{ role: "user", text: "Une fête" }, { role: "assistant", text: "C'est pour quand ?" }] as History });
    assert.deepEqual(conversationIssues(content(event("2027-01-16")), first("Fête le 16 janvier")), ["actions:ask_first"]);
    assert.deepEqual(conversationIssues(content(event("2027-01-16")), first("Fête le 16 janvier, choisis pour moi")), []);
    assert.deepEqual(conversationIssues(content(event("2027-01-16")), after("Le 16 janvier")), []);
    assert.deepEqual(conversationIssues(content(event("2027-01-15")), after("Le 16 janvier")), ["event_date:not_the_stated_day"]);
    assert.deepEqual(conversationIssues(content(event("2027-01-15")), after("Aucune idée")), ["event_date:invented_date"]);
    assert.deepEqual(conversationIssues(content(event("2027-01-15")), after("Dans trois semaines")), []);
    assert.deepEqual(conversationIssues(content(question("C'est pour quand ?")), after("Une vingtaine")), ["clarification:repeated_question"]);
    assert.deepEqual(conversationIssues(content(question()), { message: "x", history: talk(MAX_QUESTIONS_IN_A_ROW) }), ["clarification:enough_questions"]);
  });
  it("date manquee de peu : celle de la personne fait foi, les etapes suivent", () => {
    const run = (message: string, date: string) => {
      const r = validateTurnOutput(event(date), input({ items: [], message, history: talk(1) }));
      assert.ok(r.ok, r.ok ? "" : r.codes.join());
      const a = r.value.actions[0]!;
      assert.ok(a.type === "create_event_plan");
      return [a.event_date, a.milestones[0]!.date, r.repairs];
    };
    assert.deepEqual(run("Friday January 29", "2027-01-28"), ["2027-01-29", "2026-12-29", 1]);
    assert.deepEqual(run("Le 29 janvier", "2027-01-29"), ["2027-01-29", "2026-12-28", 0]);
    assert.deepEqual(run("Le 29 janvier", "2027-01-15"), ["2027-01-15", "2026-12-28", 0], "trop loin : nouvelle tentative, pas de correction");
    assert.deepEqual(run("Le 29 ou le 30 janvier ? Plutôt le 30 janvier, sinon le 6 février", "2027-01-29"), ["2027-01-29", "2026-12-28", 0], "plusieurs jours nommes");
  });
  it("une course ne se questionne pas ; un gros achat, si", () => {
    const one = (message: string) => conversationIssues(content(question("Quel type ?")), { message, history: [] });
    assert.deepEqual(one("Je dois penser à acheter des piles"), ["clarification:act_directly"]);
    assert.deepEqual(one("Remind me to renew my passport next week"), ["clarification:act_directly"]);
    for (const m of ["Je veux acheter une maison", "Organiser une fête chez moi", "I want to buy a car"]) assert.deepEqual(one(m), [], m);
  });
  it("un defaut donne une nouvelle tentative au meme modele, avec la consigne", async () => {
    const m = fakeModel((n) => okCall(n === 1 ? event("2027-01-16") : question()));
    const r = await runAssistantTurn(input({ items: [], message: "Fête le 16 janvier" }), m, o);
    assert.equal(r.attempts, 2);
    assert.equal(r.model, "m/p");
    assert.match(m.sent[2]!, /ask ONE clarification question/);
    assert.ok(r.outcome.status === "accepted" && r.outcome.value.clarification);
  });
  it("jamais d'echec pour un defaut : la premiere reponse est rendue si la suite echoue ou si elle ne peut etre tentee", async () => {
    const i = input({ items: [], message: "Fête le 16 janvier" });
    for (const [call, options] of [[(n: number) => okCall(n === 1 ? event("2027-01-16") : "pas du JSON"), o], [() => okCall(event("2027-01-16")), { ...o, shouldStop: () => true }]] as const) {
      const r = await runAssistantTurn(i, fakeModel(call as never), options);
      assert.ok(r.outcome.status === "accepted" && r.outcome.value.actions.length === 1);
      assert.equal(r.acceptedAttempt, 1);
    }
  });
});

describe("banc de conversations", () => {
  it("cas fr/en, reponses simulees et defauts detectes", () => {
    assert.ok(DIALOGUES.length >= 12 && DIALOGUES.some((d) => d.lang === "en"));
    const d = DIALOGUES.find((x) => x.id === "fete-chez-moi")!;
    assert.equal(answerFor(d, "C'est pour quand ?", ["Demain"]), "Samedi 16 janvier");
    assert.equal(answerFor(d, "Quel thème ?", ["Aucun"]), "Aucun");
    const h: History = [{ role: "user", text: d.message }, { role: "assistant", text: "Super. Où aura lieu la fête ?" }];
    const steps = { ...content(event("2027-01-17")), actions: [{ ...event("2027-01-17").actions[0], milestones: ["Faire le point chaque semaine", "Trier et désencombrer", "Se préparer"].map((title) => ({ title, date: "2026-12-28", duration_minutes: 30 })) }] };
    assert.deepEqual(dialogueProblems(d, h, content(steps)).sort(), ["asked_what_is_known", "filler_step", "generic_steps", "too_few_questions(1)", "wrong_date"]);
    assert.ok(dialogueProblems(d, h, undefined).includes("no_proposal"));
  });
});
