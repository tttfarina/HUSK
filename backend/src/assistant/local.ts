import { createHash } from "node:crypto";
import { ASSISTANT_SCHEMA_VERSION, type TurnContent, type TurnInput } from "../contract/assistant.ts";
import { ASSISTANT_PROMPT_VERSION } from "./prompt.ts";

const fold = (s: string): string =>
  s
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, " ")
    .trim();

const THANKS = new Set(["merci", "merci beaucoup", "ok merci", "super merci", "merci bien", "thanks", "thank you", "thanks a lot", "ok thanks", "cool thanks", "thx", "ty"]);
const GREETING = new Set(["salut", "bonjour", "bonsoir", "coucou", "hello", "hi", "hey", "hello there"]);

/**
 * Questions courtes sur ce qu'est l'assistant (« tu es une IA ? », « comment tu fonctionnes ? ») : reponse fixe d'honnetete,
 * sans appel. Seulement si la phrase entiere est une telle question (sinon elle part au modele, qui l'explique dans le perimetre).
 */
const ABOUT = [
  /^(salut |bonjour |hello |hey )?(est ce que )?(tu es|t es|vous etes) (une |un )?(vraie? |vrai )?(ia|intelligence artificielle|robot|bot|humain|personne reelle)( \w+)?$/,
  /^(salut |bonjour )?(comment (tu fonctionnes|ca marche|tu marches)|tu fonctionnes comment)( \w+)?$/,
  /^(comment (tu fonctionnes|ca marche) )?tu es (une |un )?(vraie? |vrai )?(ia|intelligence artificielle)$/,
  /^(hi |hello |hey )?(are you|r u) (an? |a real )?(real )?(ai|bot|robot|human|person)( \w+)?$/,
  /^(hi |hello )?how do you work$/,
];
const isAbout = (key: string): boolean => ABOUT.some((p) => p.test(key));

const REPLIES = {
  about: {
    fr: "Je suis l'assistant d'organisation de l'app, propulsé par un modèle de langage. Je propose des actions (tâches, planning, courses) et c'est toi qui valides chacune.",
    en: "I'm the app's organization assistant, powered by a language model. I suggest actions (tasks, planning, shopping) and you approve each one.",
  },
  thanks: { fr: "Avec plaisir ! Dis-moi si tu veux planifier autre chose.", en: "You're welcome! Tell me if you want to plan anything else." },
  greeting: { fr: "Bonjour ! Que veux-tu organiser aujourd'hui ?", en: "Hello! What would you like to organize today?" },
} as const;

/**
 * Remerciements et salutations : reponse locale, AUCUN appel IA (cout nul). Les textes sont fixes, ecrits ici.
 * Le moteur de reconnaissance de l'app tourne avant le serveur ; ceci evite seulement un appel payant evident.
 */
export function localReply(input: TurnInput): TurnContent | null {
  const key = fold(input.message);
  const kind = THANKS.has(key) ? "thanks" : GREETING.has(key) ? "greeting" : isAbout(key) ? "about" : null;
  if (!kind) return null;
  return { schema_version: ASSISTANT_SCHEMA_VERSION, reply: REPLIES[kind][input.language], actions: [], clarification: null };
}

/**
 * Cle de cache d'un tour : SHA-256 de la version du prompt, de la personne (le cache n'est jamais partage entre
 * personnes : une reponse peut reprendre des mots du message), du contexte minimise et du message normalise.
 * Le texte d'origine n'est ni conserve ni reconstructible.
 */
export function turnCacheKey(userId: string, input: TurnInput): string {
  const h = createHash("sha256");
  h.update(
    JSON.stringify([
      ASSISTANT_PROMPT_VERSION,
      userId,
      input.language,
      input.tone,
      input.today,
      input.planning,
      input.items.map((i) => [i.ref, i.kind, i.title, i.date ?? "", i.start_time ?? "", i.duration_minutes ?? 0, i.done]),
      input.history.map((t) => [t.role, fold(t.text)]),
      fold(input.message),
    ]),
  );
  return h.digest("hex");
}
