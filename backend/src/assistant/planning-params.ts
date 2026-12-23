import type { TurnInput } from "../contract/assistant.ts";

/**
 * Parametres minimaux d'un plan (docs/specs/assistant-planification.md) : horizon, frequence, duree par seance,
 * niveau / intensite, contraintes majeures. Detection DETERMINISTE et volontairement prudente, sur le message et les
 * tours de la personne (jamais ceux de l'assistant) : elle sert a REFUSER un plan sans hypotheses quand il manque
 * manifestement des parametres, jamais a decider a la place du modele. En cas de doute le parametre est compte comme
 * fourni (on ne rejette pas a tort), et une personne qui s'en remet a l'assistant (« choisis pour moi ») est consideree
 * comme ayant tout fourni.
 */
export const PLANNING_PARAMS = ["horizon", "frequency", "duration", "level", "constraints"] as const;
export type PlanningParam = (typeof PLANNING_PARAMS)[number];

const MONTHS = "janvier|fevrier|mars|avril|mai|juin|juillet|aout|septembre|octobre|novembre|decembre|january|february|march|april|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sep|sept|oct|nov|dec";
const NUMBER_WORDS = "once|twice|un|une|deux|trois|quatre|cinq|six|sept|huit|neuf|dix|douze|one|two|three|four|five|seven|eight|nine|ten|twelve|a|an|half|demi";
const NUM = `(?:\\d+|${NUMBER_WORDS})`;
const DAYS = "lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tue|tues|wed|thu|thur|thurs|fri|sat|sun";

const PATTERNS: Record<PlanningParam, RegExp[]> = {
  horizon: [
    /\b\d{4}-\d{2}-\d{2}\b/,
    new RegExp(`\\b\\d{1,2}(?:er|st|nd|rd|th)?\\s+(?:de\\s+|of\\s+)?(?:${MONTHS})\\b`),
    new RegExp(`\\b(?:${MONTHS})\\s+\\d{1,2}(?:st|nd|rd|th)?\\b`),
    new RegExp(`\\b(?:dans|in|within|over|pendant|for|sur|en|d'ici|during|about|environ|around)\\s+(?:${NUM})\\s+(?:jours?|semaines?|mois|ans?|annees?|weeks?|months?|days?|years?)\\b`),
    /\b\d+[\s-]*(?:jours?|semaines?|mois|weeks?|months?|days?)\b/,
    /\b(?:d'ici|avant|pour|by|before|until|jusqu'au?)\s+(?:le\s+|the\s+)?(?:l'|la\s+)?(?:ete|rentree|noel|paques|summer|christmas|easter|fin\s+\w+|end\s+of\s+\w+|next\s+\w+|prochain\w*)\b/,
    /\b(?:ce|cet|this)\s+(?:ete|mois|trimestre|semestre|summer|month|quarter|semester|year|annee)\b/,
  ],
  frequency: [
    // « 3 fois par semaine », « 3 runs a week », « twice a week », « deux séances par semaine ».
    new RegExp(`\\b${NUM}(?:\\s+[a-z']+){0,2}\\s*(?:par|/|a|per|each|chaque|every)\\s*(?:semaine|week)\\b`),
    /\b(?:par|per|a|chaque|each|every)\s+(?:jour|day|soir|matin|evening|morning)\b/,
    /\b\d\s*x\s*\/?\s*(?:semaine|week|wk)\b/,
    /\b(?:tous les (?:jours|matins|soirs)|every (?:day|morning|evening|night)|daily|quotidien\w*|chaque (?:jour|matin|soir)|une fois par jour|once a day)\b/,
    new RegExp(`\\b(?:${DAYS})s?\\s*(?:,|et|and|&)\\s*(?:${DAYS})s?\\b`),
    new RegExp(`\\b(?:every|chaque|tous les)\\s+(?:${DAYS})s?\\b`),
    /\b(?:week-?ends?|weekends?)\b/,
  ],
  duration: [
    /\b\d+\s*(?:min|mins|minutes?|h|hr|hrs|heures?|hours?)\b/,
    /\b\d+h\d{0,2}\b/,
    /\b(?:une|un|an|one|half an|half a)\s*(?:heure|hour)\b/,
    /\b(?:demi[- ]?heure|half[- ]?hour|quart d'heure|quarter of an hour)\b/,
  ],
  level: [
    /\b(?:debutant\w*|intermediaire\w*|avance\w*|confirme\w*|novice|beginner\w*|intermediate|advanced|expert\w*|experienced|amateur)\b/,
    /\b(?:jamais (?:fait|pratique|joue|couru|touche)|never (?:done|played|tried|run|touched)|from scratch|de zero|depuis zero|zero experience)\b/,
    /\b(?:deja (?:fait|couru|pratique|joue)|already (?:run|play|know|do|done)|i can already|je sais deja|je cours deja|je joue deja)\b/,
    /\b(?:niveau|level|soutenu\w*|progressi\w*|intens\w*|tranquille|gentle|easy|doucement|slowly|sans pression|no pressure|ambitieu\w*|ambitious|relax\w*|sans forcer|chill)\b/,
  ],
  constraints: [
    new RegExp(`\\b(?:sauf|except|excluding|not on|pas le|pas les|sans le|sans les|no|off on|free on|libre le|libres? le|occupe le|travaille le|travaille les|busy on|work on|working on)\\s*(?:the\\s+)?(?:${DAYS}|week-?ends?|weekends?)`),
    new RegExp(`\\b(?:${DAYS})s?\\s+(?:je ne|i can'?t|i cannot|i'm busy|i am busy|sont pris|is taken|are taken|indisponible|unavailable|off)\\b`),
    /\b(?:indisponible\w*|unavailable|vacances|holidays?|vacation|pause|break|voyage|trip|deplacement|business trip)\b/,
    /\b(?:pas le week-?end|not on weekends?|weekends? (?:off|libres?|free)|jours? (?:de repos|off))\b/,
    /\b(?:i can'?t|je ne peux pas|i'm not available|je ne suis pas disponible)\b/,
    /\b(?:aucune? contrainte|sans contrainte|pas de contrainte|no constraints?|no restrictions?|no limits?|free every day|libre tous les jours)\b/,
  ],
};

/** La personne s'en remet a l'assistant : tous les parametres sont consideres comme fournis (valeurs par defaut). */
const DELEGATE =
  /\b(?:choisis pour moi|choisi pour moi|decide pour moi|a toi de (?:choisir|voir|decider)|comme tu veux|comme tu le sens|ce que tu veux|valeurs? par defaut|par defaut|surprends[- ]moi|choose for me|pick for me|you choose|you decide|your call|up to you|surprise me|whatever you think|as you see fit|use defaults?|default values?)\b/;

const normalize = (s: string): string => s.normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[\u2019\u2018]/g, "'").toLowerCase();

export interface PlanningParams {
  found: Record<PlanningParam, boolean>;
  /** Nombre de parametres (sur 5) apparemment fournis. */
  provided: number;
  delegated: boolean;
}

/** Parametres de planification fournis par la personne (message + ses tours d'historique). */
export function planningParams(input: Pick<TurnInput, "message" | "history">): PlanningParams {
  const text = normalize([...input.history.filter((h) => h.role === "user").map((h) => h.text), input.message].join("\n"));
  const delegated = DELEGATE.test(text);
  const found = Object.fromEntries(PLANNING_PARAMS.map((k) => [k, delegated || PATTERNS[k].some((r) => r.test(text))])) as Record<PlanningParam, boolean>;
  return { found, provided: PLANNING_PARAMS.filter((k) => found[k]).length, delegated };
}

/**
 * Nombre de parametres manquants a partir duquel un plan SANS hypotheses est refuse. 2 : un seul manquant peut etre une
 * erreur de detection (on ne rejette pas a tort) ; deux manquants ou plus sans la moindre hypothese est sans doute un plan
 * qui a invente des valeurs sans le dire.
 */
export const MISSING_FOR_REJECTION = 2;
/** Moins de ce nombre de parametres fournis : l'objectif est « vague », la bonne reponse est un cadrage, pas un plan. */
export const MIN_PARAMS_TO_PLAN = 3;
