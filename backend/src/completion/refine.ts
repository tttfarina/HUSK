import type { CompletionBank } from "../contract/completions.ts";
import type { ProfileSummary } from "../contract/request.ts";
import { UNKNOWN_ANSWER_ID, type Affinity, type RefEntryPoint, type RefNode, type RefinementBank } from "../contract/refinement.ts";
import { editDistance } from "./normalize.ts";

/** Constantes de l'affinage (entiers uniquement, comme le moteur de completion). */
export const REFINE_CONSTANTS = {
  /** Points par champ d'affinite qui correspond au profil ou au contexte (milliemes). */
  SIGNAL_POINTS: 1000,
  /** Bonus si la reponse mene a une famille choisie recemment (millieme). */
  RECENT_FAMILY_POINTS: 500,
  /** Priorite par defaut : `prior` (0..99) x PRIOR_FACTOR, toujours inferieure a un signal. */
  PRIOR_FACTOR: 10,
  /** Mots en trop toleres autour d'une phrase d'entree vague. */
  MAX_EXTRA_TOKENS: 3,
  /** Un mot de plus de 4 lettres tolere une faute (distance 1) pour reconnaitre une phrase d'entree. */
  FUZZY_MIN_LEN: 5,
  MAX_RESULTS: 5,
  MAX_PLAN_PROPOSALS: 6,
} as const;

export interface Signals {
  situation?: ProfileSummary["situation"] | undefined;
  difficulties?: ProfileSummary["difficulties"] | undefined;
  energy_peak?: ProfileSummary["energy_peak"] | undefined;
  children_count?: ProfileSummary["children_count"] | undefined;
  /** Heure locale 0..23 (fournie par l'app). */
  hour?: number | undefined;
  /** Familles de completions choisies recemment. */
  recent_family_ids?: string[] | undefined;
}

export type TimeBucket = "morning" | "afternoon" | "evening" | "night";

/** matin 05-10, apres-midi 11-17, soir 18-22, nuit 23-04. Heure invalide : pas de tranche. */
export function timeBucket(hour: number | undefined): TimeBucket | undefined {
  if (hour === undefined || !Number.isInteger(hour) || hour < 0 || hour > 23) return undefined;
  if (hour >= 5 && hour <= 10) return "morning";
  if (hour >= 11 && hour <= 17) return "afternoon";
  if (hour >= 18 && hour <= 22) return "evening";
  return "night";
}

export interface EntryMatch {
  entry: RefEntryPoint;
  /** Nombre de mots de la phrase reconnue. */
  size: number;
  /** Mots de la requete qui ne font pas partie de la phrase. */
  extra: number;
}

/**
 * Cherche le point d'entree vague qui correspond a la requete : tous les mots d'une de ses phrases doivent
 * etre dans la requete (egalite, ou une faute pour les mots de 5 lettres et plus), avec au plus 3 mots en plus.
 * La phrase la plus longue gagne, puis le moins de mots en trop, puis l'ordre du fichier.
 */
export function matchEntryPoint(bank: RefinementBank, queryTokensList: string[]): EntryMatch | null {
  const C = REFINE_CONSTANTS;
  if (queryTokensList.length === 0) return null;
  let best: EntryMatch | null = null;
  for (const entry of bank.entryPoints) {
    for (const phrase of entry.phraseTokens) {
      const ok = phrase.every((p) =>
        queryTokensList.some((q) => q === p || (p.length >= C.FUZZY_MIN_LEN && q.length >= C.FUZZY_MIN_LEN && editDistance(q, p, 1) <= 1)),
      );
      if (!ok) continue;
      const extra = queryTokensList.length - phrase.length;
      if (extra > C.MAX_EXTRA_TOKENS) continue;
      const cand: EntryMatch = { entry, size: phrase.length, extra };
      if (!best || cand.size > best.size || (cand.size === best.size && cand.extra < best.extra)) best = cand;
    }
  }
  return best;
}

function affinityPoints(a: Affinity | undefined, s: Signals): number {
  if (!a) return 0;
  const P = REFINE_CONSTANTS.SIGNAL_POINTS;
  let pts = 0;
  if (a.situation && s.situation?.some((x) => a.situation!.includes(x))) pts += P;
  if (a.difficulties && s.difficulties?.some((x) => a.difficulties!.includes(x))) pts += P;
  if (a.energy_peak && s.energy_peak !== undefined && a.energy_peak.includes(s.energy_peak)) pts += P;
  const b = timeBucket(s.hour);
  if (a.time_bucket && b !== undefined && a.time_bucket.includes(b)) pts += P;
  if (a.has_children && s.children_count !== undefined && s.children_count !== "0") pts += P;
  return pts;
}

/** Index (dans `node.answers`) de la reponse par defaut. Egalites : la premiere. */
export function defaultAnswerIndex(bank: RefinementBank, node: RefNode, s: Signals): number {
  const C = REFINE_CONSTANTS;
  const recent = new Set(s.recent_family_ids ?? []);
  let best = -1;
  let bestScore = -1;
  node.answers.forEach((a, i) => {
    let score = affinityPoints(a.affinity, s) + a.prior * C.PRIOR_FACTOR;
    const fams = bank.reachable.get(`${node.id}/${a.id}`);
    if (fams && [...fams].some((f) => recent.has(f))) score += C.RECENT_FAMILY_POINTS;
    if (score > bestScore) {
      bestScore = score;
      best = i;
    }
  });
  return best;
}

export interface LeafResult {
  family: string;
  subtheme: string;
  /** 3 a 5 completions du sous-theme, les plus populaires d'abord. */
  completion_ids: string[];
  /** Propositions de la banque de plans, dans l'ordre d'apparition (vide si la famille n'a pas de plans). */
  plan_proposal_ids: string[];
  plan_family_id: string | null;
}

export function resolveLeaf(cb: CompletionBank, family: string, subtheme: string): LeafResult {
  const C = REFINE_CONSTANTS;
  const entries = cb.entries
    .filter((e) => e.family === family && e.subtheme === subtheme)
    .sort((a, b) => b.popularity - a.popularity || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
  const top = entries.slice(0, C.MAX_RESULTS);
  const plans: string[] = [];
  for (const e of top) for (const p of e.plan_proposal_ids) if (!plans.includes(p)) plans.push(p);
  return {
    family,
    subtheme,
    completion_ids: top.map((e) => e.id),
    plan_proposal_ids: plans.slice(0, C.MAX_PLAN_PROPOSALS),
    plan_family_id: cb.families.get(family)?.planFamilyId ?? null,
  };
}

export interface RefineStep {
  node_id: string;
  /** Reponse effectivement suivie ; `defaulted` si la personne a repondu « Je ne sais pas », saute ou envoye un id invalide. */
  answer_id: string;
  defaulted: boolean;
}

export interface RefineResult {
  entry_point_id: string;
  steps: RefineStep[];
  /** Nombre de questions auxquelles la personne a repondu (<= 3). */
  questions_answered: number;
  /** Prochaine question a poser, ou null si le resultat est precis. */
  next_question: { node_id: string; answer_ids: string[] } | null;
  /** Resultat provisoire (toujours present, des 0 reponse), affine a chaque reponse. */
  provisional: LeafResult;
  complete: boolean;
}

/**
 * Suit l'arbre depuis un point d'entree. `answers` : ids de reponses dans l'ordre, ou UNKNOWN_ANSWER_ID
 * (« Je ne sais pas » ou question sautee). Tout id inconnu est traite comme « Je ne sais pas ».
 * Toujours un resultat provisoire precis : sans reponse restante, on descend par les reponses par defaut.
 */
export function refine(rb: RefinementBank, cb: CompletionBank, entryPointId: string, answers: string[], signals: Signals = {}): RefineResult {
  const entry = rb.entryPoints.find((e) => e.id === entryPointId);
  if (!entry) throw new Error("unknown entry point");
  const steps: RefineStep[] = [];
  let node: RefNode | undefined = rb.nodes.get(entry.node)!;
  let leaf: { family: string; subtheme: string } | undefined;

  const take = (n: RefNode, requested: string | undefined): { next?: string; leaf?: { family: string; subtheme: string }; step: RefineStep } => {
    let idx = requested === undefined ? -1 : n.answers.findIndex((a) => a.id === requested);
    const defaulted = idx < 0;
    if (defaulted) idx = defaultAnswerIndex(rb, n, signals);
    const a = n.answers[idx]!;
    return { ...(a.next !== undefined ? { next: a.next } : {}), ...(a.leaf ? { leaf: a.leaf } : {}), step: { node_id: n.id, answer_id: a.id, defaulted } };
  };

  for (const given of answers) {
    if (!node) break;
    const r = take(node, given === UNKNOWN_ANSWER_ID ? undefined : given);
    steps.push(r.step);
    if (r.leaf) {
      leaf = r.leaf;
      node = undefined;
    } else node = rb.nodes.get(r.next!);
  }
  const questionsAnswered = steps.length;
  const nextQuestion = node ? { node_id: node.id, answer_ids: node.answers.map((a) => a.id) } : null;
  // Resultat provisoire : on complete par les reponses par defaut jusqu'a une feuille.
  let cursor: RefNode | undefined = node;
  while (!leaf && cursor) {
    const r = take(cursor, undefined);
    if (r.leaf) leaf = r.leaf;
    else cursor = rb.nodes.get(r.next!);
  }
  return {
    entry_point_id: entry.id,
    steps,
    questions_answered: questionsAnswered,
    next_question: nextQuestion,
    provisional: resolveLeaf(cb, leaf!.family, leaf!.subtheme),
    complete: nextQuestion === null,
  };
}

/** Convertit un profil anonymise en signaux (sans heure ni familles recentes, fournies par l'app). */
export function signalsFromProfile(p: ProfileSummary | undefined, extra: Pick<Signals, "hour" | "recent_family_ids"> = {}): Signals {
  return {
    situation: p?.situation,
    difficulties: p?.difficulties,
    energy_peak: p?.energy_peak,
    children_count: p?.children_count,
    ...extra,
  };
}
