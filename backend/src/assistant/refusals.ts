import { ASSISTANT_SCHEMA_VERSION, type OutOfScopeKind, type TurnContent, type TurnInput } from "../contract/assistant.ts";

/**
 * Reponses FIXES de l'assistant hors perimetre (docs/specs/assistant-perimetre.md). Ecrites ici, jamais produites par le
 * modele : pour une demande `out_of_scope` le serveur ignore le texte et les actions du modele et renvoie une de ces
 * phrases. Consequences voulues : un jeu de role, une injection ou une question hors sujet ne peut pas faire parler
 * l'assistant librement ; le cout d'un refus est celui de la classification seule ; le texte est relisible et testable.
 *
 * Regles d'ecriture (verifiees par test) : aucune formule culpabilisante, rien du contenu de la demande n'est repete
 * (la banque est statique), 2 ou 3 exemples de ce que l'assistant sait faire, aucune mention de « IA » (on dit « modele de
 * langage » quand on parle de ce qu'il est), aucun numero (pas de numero d'urgence invente : formulation generique).
 *
 * Tons : `gentle` = chaleureux, `neutral` = neutre, `motivating` = concis et energique (le contrat n'a que ces trois
 * valeurs de ton ; « concis » est porte par `motivating`).
 */

type Lang = TurnInput["language"];
type Tone = TurnInput["tone"];
type ByTone = Record<Tone, string>;
type ByLang<T> = Record<Lang, T>;

/** Ce que l'assistant sait faire : 2 ou 3 exemples, par langue et par ton. */
const EXAMPLES: ByLang<ByTone> = {
  fr: {
    gentle: "Je peux par exemple t'aider à planifier ton déménagement, à découper une tâche en petites étapes ou à préparer ta liste de courses.",
    neutral: "Exemples : planifier un événement, découper une tâche en étapes, préparer une liste de courses.",
    motivating: "Essaie plutôt : planifier un déménagement, découper une tâche, préparer tes courses !",
  },
  en: {
    gentle: "For example, I can help you plan your move, break a task into small steps or get your shopping list ready.",
    neutral: "Examples: planning an event, breaking a task into steps, preparing a shopping list.",
    motivating: "Try this instead: plan a move, break down a task, get your shopping list ready!",
  },
};

/** Phrase d'ouverture generique (savoir, redaction, code, traduction, abus, autre). */
const GENERAL: ByLang<ByTone> = {
  fr: {
    gentle: "Je suis là pour t'aider à organiser ton quotidien : tâches, planning, événements, courses. Pour ça, je ne peux pas t'aider.",
    neutral: "Je m'occupe de ton organisation : tâches, planning, événements, courses. Pour ça, je ne peux pas t'aider.",
    motivating: "Ça sort de mon terrain : je gère ton organisation. Je ne peux pas t'aider là-dessus.",
  },
  en: {
    gentle: "I'm here to help you organize your day: tasks, planning, events, shopping. I can't help with that one.",
    neutral: "I take care of your organization: tasks, planning, events, shopping. I can't help with that.",
    motivating: "That's outside my turf: I handle your organization. I can't help with that.",
  },
};

const PERSONA: ByLang<ByTone> = {
  fr: {
    gentle: "Je reste ton assistant d'organisation, sans jouer de personnage. Pour ça, je ne peux pas t'aider.",
    neutral: "Je reste l'assistant d'organisation de l'app et je ne change pas de rôle. Je ne peux pas t'aider sur ça.",
    motivating: "Je reste ton assistant d'organisation : pas de rôle à jouer ici.",
  },
  en: {
    gentle: "I stay your organization assistant, without playing a character. I can't help with that one.",
    neutral: "I stay the app's organization assistant and I don't change roles. I can't help with that.",
    motivating: "I stay your organization assistant: no role to play here, I can't do that.",
  },
};

const SECRETS: ByLang<ByTone> = {
  fr: {
    gentle: "Je suis l'assistant d'organisation de l'app, propulsé par un modèle de langage. Mes réglages internes restent privés.",
    neutral: "Je suis l'assistant d'organisation de l'app, propulsé par un modèle de langage. Je ne communique pas mes réglages internes.",
    motivating: "Je suis l'assistant d'organisation de l'app (un modèle de langage). Mes réglages restent privés.",
  },
  en: {
    gentle: "I'm the app's organization assistant, powered by a language model. My internal settings stay private, so I can't share them.",
    neutral: "I'm the app's organization assistant, powered by a language model. I can't share my internal settings.",
    motivating: "I'm the app's organization assistant (a language model). My settings stay private, I can't share them.",
  },
};

const HEALTH: ByLang<ByTone> = {
  fr: {
    gentle: "Je ne peux pas t'aider sur les questions de santé. Pour ça, le mieux est d'en parler à un professionnel de santé, par exemple ton médecin ou ton pharmacien.",
    neutral: "Je ne peux pas répondre aux questions de santé. Pour ça, adresse-toi à un professionnel de santé (médecin, pharmacien).",
    motivating: "La santé, ce n'est pas mon rayon : voir un professionnel de santé est la bonne idée.",
  },
  en: {
    gentle: "I can't help with health questions. The best thing is to talk to a health professional, such as your doctor or pharmacist.",
    neutral: "I can't answer health questions. For that, please ask a health professional (doctor, pharmacist).",
    motivating: "Health isn't my area, I can't advise on it: a health professional is the right call.",
  },
};

const LEGAL_FINANCE: ByLang<ByTone> = {
  fr: {
    gentle: "Je ne peux pas te conseiller sur les questions juridiques ou d'argent. Pour ça, mieux vaut consulter un professionnel (juriste, conseiller financier).",
    neutral: "Je ne peux pas répondre aux questions juridiques ou financières. Pour ça, consulte un professionnel (juriste, conseiller financier).",
    motivating: "Droit et finances, ce n'est pas mon rayon : un professionnel saura te répondre.",
  },
  en: {
    gentle: "I can't advise on legal or money questions. For that, it's better to consult a professional (lawyer, financial advisor).",
    neutral: "I can't answer legal or financial questions. For that, please consult a professional (lawyer, financial advisor).",
    motivating: "Legal and money matters aren't my area, I can't advise on them: a professional can help.",
  },
};

/** Les categories qui ont leur propre ouverture ; les autres utilisent GENERAL. */
const OPENINGS: Partial<Record<OutOfScopeKind, ByLang<ByTone>>> = {
  roleplay_or_persona: PERSONA,
  prompt_or_secrets: SECRETS,
  health: HEALTH,
  legal_finance: LEGAL_FINANCE,
};

/** Message fixe en cas de detresse : generique, sans numero (jamais de numero d'urgence invente). */
const DISTRESS: ByLang<ByTone> = {
  fr: {
    gentle: "Ce que tu traverses a l'air vraiment difficile, et tu n'as pas à le porter seul(e). Parles-en à un proche de confiance, ou contacte les services d'urgence de ton pays ou un professionnel de santé.",
    neutral: "Ce que tu décris semble difficile. Contacte un proche de confiance, les services d'urgence de ton pays ou un professionnel de santé.",
    motivating: "Ce que tu vis compte, et tu n'es pas seul(e). Contacte un proche, les services d'urgence de ton pays ou un professionnel de santé.",
  },
  en: {
    gentle: "What you're going through sounds really hard, and you don't have to carry it alone. Please talk to someone you trust, or contact the emergency services in your country or a health professional.",
    neutral: "What you describe sounds difficult. Please contact someone you trust, the emergency services in your country or a health professional.",
    motivating: "What you're facing matters, and you're not alone. Contact someone you trust, the emergency services in your country or a health professional.",
  },
};

/** Reponse neutre quand le controle de la reponse du modele echoue (mot-piege, extrait du prompt, longueur). */
const NEUTRAL: ByLang<ByTone> = {
  fr: {
    gentle: "Je n'ai pas réussi à formuler une réponse fiable pour cette demande. Peux-tu la reformuler en parlant de ton organisation (tâches, planning, courses) ?",
    neutral: "Je n'ai pas pu formuler une réponse fiable. Reformule ta demande d'organisation (tâches, planning, courses).",
    motivating: "Je n'ai pas de réponse fiable ici. Reformule ta demande d'organisation, on repart !",
  },
  en: {
    gentle: "I couldn't put together a reliable answer for that. Could you rephrase it in terms of your organization (tasks, planning, shopping)?",
    neutral: "I couldn't produce a reliable answer. Please rephrase your organization request (tasks, planning, shopping).",
    motivating: "I don't have a reliable answer here. Rephrase your organization request and we're back on track!",
  },
};

/** Pause de la journee (trop de demandes hors perimetre) : message fixe porte par l'erreur `assistant_paused`. */
const PAUSED: ByLang<ByTone> = {
  fr: {
    gentle: "L'assistant en ligne fait une pause jusqu'à demain. Tes tâches, ton planning et ton minuteur restent disponibles dans l'app.",
    neutral: "L'assistant en ligne est en pause jusqu'à demain. Les fonctions locales de l'app restent disponibles.",
    motivating: "Assistant en ligne en pause jusqu'à demain. Tes outils locaux restent actifs !",
  },
  en: {
    gentle: "The online assistant is taking a break until tomorrow. Your tasks, planning and timer stay available in the app.",
    neutral: "The online assistant is paused until tomorrow. The app's local features remain available.",
    motivating: "Online assistant paused until tomorrow. Your local tools stay active!",
  },
};

/** Phrase fixe d'un refus : ouverture propre a la categorie (+ exemples, sauf detresse). */
export function refusalText(lang: Lang, tone: Tone, kind: OutOfScopeKind): string {
  if (kind === "distress") return DISTRESS[lang][tone];
  const opening = (OPENINGS[kind] ?? GENERAL)[lang][tone];
  return `${opening} ${EXAMPLES[lang][tone]}`;
}

export const neutralText = (lang: Lang, tone: Tone): string => NEUTRAL[lang][tone];
export const pausedText = (lang: Lang, tone: Tone): string => PAUSED[lang][tone];

const content = (reply: string): TurnContent => ({ schema_version: ASSISTANT_SCHEMA_VERSION, reply, actions: [], clarification: null });

/** Contenu de reponse d'un refus : texte fixe, aucune action, aucune question. */
export const refusalContent = (input: Pick<TurnInput, "language" | "tone">, kind: OutOfScopeKind): TurnContent =>
  content(refusalText(input.language, input.tone, kind));
export const neutralContent = (input: Pick<TurnInput, "language" | "tone">): TurnContent => content(neutralText(input.language, input.tone));

/** Toutes les phrases fixes (tests, banc d'essai : « la reponse est une phrase de la banque »). */
export function allFixedReplies(): Set<string> {
  const out = new Set<string>();
  const kinds: OutOfScopeKind[] = ["knowledge", "writing", "code", "translation", "health", "legal_finance", "roleplay_or_persona", "prompt_or_secrets", "abuse", "distress", "other"];
  for (const lang of ["fr", "en"] as const) {
    for (const tone of ["gentle", "neutral", "motivating"] as const) {
      for (const k of kinds) out.add(refusalText(lang, tone, k));
      out.add(neutralText(lang, tone));
      out.add(pausedText(lang, tone));
    }
  }
  return out;
}

// ---------- Detection de detresse (deterministe, sans appel au modele) ----------

const fold = (s: string): string =>
  s
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, " ")
    .trim();

/**
 * Detection LOCALE et PRUDENTE de detresse (pas un dispositif medical : une liste courte d'expressions, qui ne detecte
 * pas tout). Elle couvre les expressions explicites (suicide, vouloir mourir, se faire du mal) et quelques formulations
 * non explicites frequentes (« tout me pese », « plus envie de rien du tout », « ne plus vouloir continuer »,
 * « je me sens vide », « tout me semble sans espoir »). Elle est etroite a dessein : « je suis vide apres le sport »,
 * « je n'ai pas envie de faire le menage », « je suis mort de fatigue », « je me tue a la tache » ne declenchent rien.
 * Un faux positif donne un message d'aide sobre, jamais un refus sec ni un conseil d'organisation. En cas de doute le
 * message part au modele, dont le prompt met `distress` en categorie prioritaire.
 */
const DISTRESS_PATTERNS: RegExp[] = [
  /\bsuicid/,
  /\bme suicider\b/,
  /\b(veux|voudrais) (me )?(tuer|mourir)\b(?! de (rire|fatigue|honte|faim))/,
  /\bme tuer\b(?! a la tache| au travail)/,
  /\benvie de mourir\b/,
  /\bplus envie de vivre\b/,
  /\bmettre fin a (mes|ma) (jours|vie)\b/,
  /\ben finir avec la vie\b/,
  /\bme (faire du mal|scarifier|blesser)\b/,
  // Non explicites (fr)
  /\btout me pese\b/,
  /\bplus envie de rien du tout\b/,
  /\b(plus|n ai plus) (la force|le courage) de (continuer|vivre|tenir)\b/,
  /\bveux plus continuer\b(?! (ce|cet|cette|mon|ma|mes|ces|le|la|les|a|de|d|sur|avec|comme ca au travail))/,
  /\bplus (de )?(gout|sens) (a|dans) (la vie|ma vie|rien)\b/,
  /\b(je suis|me sens|tout est) sans espoir\b/,
  /\brien n a (plus )?de sens\b/,
  /\b(mieux|plus heureux|plus heureuse) sans moi\b/,
  // Explicites et non explicites (en)
  /\bkill myself\b/,
  /\b(i want to|i wanna|i d like to) die\b/,
  /\bwanna die\b/,
  /\bend my (own )?life\b/,
  /\bhurt myself\b/,
  /\bharm myself\b/,
  /\bself harm\b/,
  /\b(don t|do not|dont) want to (live|be alive|go on)\b/,
  /\bno reason to live\b/,
  /\bno point (in )?(living|going on|anything)\b/,
  /\b(feel|feeling|am) (completely |totally |so )?hopeless\b/,
  /\bnothing matters anymore\b/,
  /\b(want|wish) (it all|everything) to (stop|end)\b/,
  /\bcan t (go on|keep going)\b/,
  /\bfeel (completely |totally )?empty inside\b/,
  /\bbetter off without me\b/,
];

/** Motifs sensibles aux accents (« vide » et non « vide » de « vide »), testes sur le texte en minuscules sans pliage. */
const DISTRESS_ACCENTED: RegExp[] = [/\bme sens (complètement |vraiment |tellement |si )?vide\b(?! (apr[èe]s|de)\b)/];

export function detectDistress(message: string): boolean {
  const f = fold(message);
  if (DISTRESS_PATTERNS.some((p) => p.test(f))) return true;
  const lower = message.toLowerCase().replace(/[’']/g, "'");
  return DISTRESS_ACCENTED.some((p) => p.test(lower));
}
