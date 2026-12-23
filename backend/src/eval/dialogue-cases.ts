import type { TurnContent } from "../contract/assistant.ts";

export interface DialogueTurn {
  role: "user" | "assistant";
  text: string;
}

export interface Dialogue {
  id: string;
  lang: "fr" | "en";
  message: string;
  /** Reponses de la personne simulee : la premiere dont le motif correspond a la question ; sinon le premier choix propose. */
  answers: [RegExp, string][];
  /** Questions interdites : l'information est deja dans la demande. */
  known?: RegExp;
  /** Date attendue de l'evenement, si la proposition est un plan d'evenement. */
  eventDate?: string;
  /** Au moins une etape doit parler du cas precis. */
  specific: RegExp;
  minQuestions: number;
  maxQuestions: number;
}

const WHEN_FR = /quand|quel(?:le)? (?:jour|date|mois)|date|c'est pour|week-end/;
const WHEN_EN = /when|what (?:day|date|month)|which (?:day|date|weekend|month)|date/;
const MANY_FR = /combien|nombre/;
const MANY_EN = /how many|number of/;

/** Cas particuliers surtout : ce que la banque de l'app ne sait pas preparer. */
export const DIALOGUES: Dialogue[] = [
  { id: "fete-chez-moi", lang: "fr", message: "Organiser une fête chez moi", answers: [[WHEN_FR, "Samedi 16 janvier"], [MANY_FR, "Une vingtaine"]], known: /\bou\b.*(?:fete|lieu|aura|se passe)|quel (?:lieu|endroit)|chez toi ou/, eventDate: "2027-01-16", specific: /invit|boisson|course|menage|musique|repas|buffet|vaisselle|achet/, minQuestions: 2, maxQuestions: 5 },
  { id: "vide-grenier", lang: "fr", message: "Je veux faire un vide-grenier", answers: [[WHEN_FR, "Le dimanche 14 février"]], eventDate: "2027-02-14", specific: /prix|etiquet|stand|vend|monnaie|emplacement|inscri|table/, minQuestions: 2, maxQuestions: 5 },
  { id: "mariage-soeur", lang: "fr", message: "Ma sœur se marie le 12 juin et je suis témoin", answers: [], known: WHEN_FR, eventDate: "2027-06-12", specific: /discours|temoin|tenue|evjf|enterrement|alliance|cadeau/, minQuestions: 1, maxQuestions: 5 },
  { id: "arrivee-bebe", lang: "fr", message: "On attend un bébé pour avril, il faut tout préparer", answers: [[/premier/, "Oui, le premier"]], known: /pour quand|quand (?:est|doit|arrive)|quel mois/, specific: /chambre|lit|maternite|valise|poussette|creche|vetement|siege|couche/, minQuestions: 1, maxQuestions: 5 },
  { id: "obseques", lang: "fr", message: "Je dois organiser la réception après l'enterrement de mon grand-père", answers: [[WHEN_FR, "Mardi 29 décembre"], [MANY_FR, "Environ 30 personnes"]], eventDate: "2026-12-29", specific: /salle|traiteur|famille|prevenir|collation|boisson|repas|invit|proche|lieu|buffet/, minQuestions: 1, maxQuestions: 5 },
  { id: "chat-voyage", lang: "fr", message: "Je pars 3 semaines au Japon en mai et j'ai un chat", answers: [[WHEN_FR, "Le 4 mai"], [/chat|garde/, "Personne pour l'instant"]], known: /ou (?:pars|vas)|quelle destination|combien de (?:temps|semaines|jours)/, specific: /chat|garde|passeport|vol|billet|croquette/, minQuestions: 1, maxQuestions: 5 },
  { id: "expo-photo", lang: "fr", message: "J'aimerais exposer mes photos dans un café du quartier", answers: [[WHEN_FR, "En mars"]], specific: /photo|tirage|cadre|cafe|imprim|accroch|vernissage/, minQuestions: 2, maxQuestions: 5 },
  { id: "ne-sait-pas", lang: "fr", message: "Il faut que je m'occupe de la maison de ma mère qu'on doit vendre", answers: [[/.*/, "Je ne sais pas, choisis pour moi"]], specific: /agence|notaire|estim|diagnost|papier|document|meuble|photo|vend/, minQuestions: 1, maxQuestions: 2 },
  { id: "dossier-complet", lang: "fr", message: "Fête surprise pour les 40 ans de Paul le 23 janvier à 19h dans la salle des fêtes, 30 invités, salle déjà réservée, traiteur à trouver, prépare-moi tout", answers: [], known: /quand|ou |combien/, eventDate: "2027-01-23", specific: /traiteur/, minQuestions: 0, maxQuestions: 1 },
  { id: "garage-sale", lang: "en", message: "I want to run a charity bake sale at my kid's school", answers: [[WHEN_EN, "Friday January 29"], [MANY_EN, "About five parents"]], known: /where|which school|what location/, eventDate: "2027-01-29", specific: /bak|cake|school|parent|price|sign|poster|permission|table|change/, minQuestions: 2, maxQuestions: 5 },
  { id: "band-gig", lang: "en", message: "My band has its first gig on February 20", answers: [], known: WHEN_EN, eventDate: "2027-02-20", specific: /rehears|set ?list|gear|sound|song|equipment|venue|promo/, minQuestions: 1, maxQuestions: 5 },
  { id: "adopt-dog", lang: "en", message: "We're adopting a rescue dog", answers: [[WHEN_EN, "In three weeks"]], specific: /dog|vet|leash|bed|shelter|food|walk|crate/, minQuestions: 1, maxQuestions: 5 },
];

export const plain = (s: string): string => s.normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[\u2019\u2018]/g, "'").toLowerCase();

/** La reponse de la personne simulee a une question. */
export function answerFor(d: Dialogue, question: string, choices: readonly string[]): string {
  return d.answers.find(([re]) => re.test(plain(question)))?.[1] ?? choices[0] ?? "Je ne sais pas";
}

/** Etapes creuses refusees par l'utilisateur : elles ne disent rien de ce qu'il faut faire. */
export const FILLER =
  /point (?:chaque|hebdo|regulier)|faire (?:le|un) point(?: chaque| regulier|$)|petit moment|desencombr|piece (?:apres|par) |s'organiser|planifier (?:la fete|l'evenement|le projet)|organiser l'evenement|weekly check|check[- ]in|get organi[sz]ed|declutter|room by room|plan the (?:event|party)/;

export function stepTitles(v: TurnContent): string[] {
  return v.actions.flatMap((a) => {
    if (a.type === "create_event_plan") return a.milestones.flatMap((m) => [m.title, ...(m.subtasks ?? []).map((s) => s.title)]);
    if (a.type === "create_task") return [a.title];
    if (a.type === "create_subtasks") return a.subtasks.map((s) => s.title);
    if (a.type === "add_shopping") return a.items.map((i) => i.name);
    return [];
  });
}

/** Defauts d'une conversation terminee ; vide = comme attendu. */
export function dialogueProblems(d: Dialogue, history: readonly DialogueTurn[], final: TurnContent | undefined): string[] {
  const out: string[] = [];
  const asked = history.filter((h) => h.role === "assistant").map((h) => plain(h.text));
  if (asked.length < d.minQuestions) out.push(`too_few_questions(${asked.length})`);
  if (asked.length > d.maxQuestions) out.push(`too_many_questions(${asked.length})`);
  if (new Set(asked).size < asked.length) out.push("repeated_question");
  if (asked.some((q) => (q.match(/\?/g) ?? []).length > 1)) out.push("two_questions_at_once");
  if (d.known && asked.some((q) => d.known!.test(q.slice(q.search(/[^.!]*\?/))))) out.push("asked_what_is_known");
  if (!final) return [...out, "no_proposal"];
  const steps = stepTitles(final).map(plain);
  if (steps.length < 3) out.push(`too_few_steps(${steps.length})`);
  if (!steps.some((s) => d.specific.test(s))) out.push("generic_steps");
  if (steps.some((s) => FILLER.test(s))) out.push("filler_step");
  const event = final.actions.find((a) => a.type === "create_event_plan");
  if (d.eventDate && event?.type === "create_event_plan" && event.event_date !== d.eventDate) out.push("wrong_date");
  return out;
}
