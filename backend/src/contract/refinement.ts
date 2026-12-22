import { readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { z } from "zod";
import { tokenize } from "../completion/normalize.ts";
import { BankError, ID_PATTERN, SCHEMA_VERSION } from "./bank.ts";
import type { CompletionBank } from "./completions.ts";

/** Nombre maximal de questions posees avant un resultat precis. */
export const MAX_DEPTH = 3;
/** Un resultat d'affinage doit proposer au moins ce nombre de completions (et de propositions de plan quand la famille en a). */
export const MIN_LEAF_RESULTS = 3;
export const UNKNOWN_ANSWER_ID = "unknown";

const id = z.string().regex(ID_PATTERN).max(64);
const shortId = z.string().regex(/^[a-z][a-z0-9_]*$/).max(40);
const label = z.strictObject({ fr: z.string().min(1).max(100), en: z.string().min(1).max(100) });
const phrase = z.string().min(2).max(60);

// Enumerations alignees sur profileSummarySchema (request.ts).
export const affinitySchema = z.strictObject({
  situation: z.array(z.enum(["studies", "work", "job_seeking", "home", "retired", "other"])).min(1).max(6).optional(),
  difficulties: z
    .array(z.enum(["starting_tasks", "time_perception", "feeling_overwhelmed", "keeping_routine", "remembering_everything", "managing_energy"]))
    .min(1)
    .max(6)
    .optional(),
  energy_peak: z.array(z.enum(["morning", "afternoon", "evening", "variable"])).min(1).max(4).optional(),
  time_bucket: z.array(z.enum(["morning", "afternoon", "evening", "night"])).min(1).max(4).optional(),
  has_children: z.literal(true).optional(),
});
export type Affinity = z.infer<typeof affinitySchema>;

const answerSchema = z
  .strictObject({
    id: shortId.refine((v) => v !== UNKNOWN_ANSWER_ID, "reserved_id"),
    label,
    /** Priorite par defaut, 0..99 : sert a departager quand aucun signal de profil ne parle. */
    prior: z.number().int().min(0).max(99),
    affinity: affinitySchema.optional(),
    /** Question suivante... */
    next: id.optional(),
    /** ...ou resultat final (famille + sous-theme de la banque de completions). */
    leaf: z.strictObject({ family: shortId, subtheme: shortId }).optional(),
  })
  .refine((a) => (a.next === undefined) !== (a.leaf === undefined), "exactly_one_of_next_or_leaf");

export const refinementFileSchema = z.strictObject({
  schema_version: z.literal(SCHEMA_VERSION),
  bank_version: z.number().int().min(1),
  unknown_label: label,
  entry_points: z
    .array(
      z.strictObject({
        id,
        /** Mots, formes familieres et synonymes qui declenchent cet affinage (fr et en). */
        phrases: z.strictObject({ fr: z.array(phrase).min(1).max(40), en: z.array(phrase).min(1).max(40) }),
        node: id,
      }),
    )
    .min(1),
  nodes: z
    .array(
      z.strictObject({
        id,
        question: label,
        /** 3 a 5 reponses, plus « Je ne sais pas » ajoute par l'app (libelle `unknown_label`). */
        answers: z.array(answerSchema).min(3).max(5),
      }),
    )
    .min(1),
});

export interface RefNode {
  id: string;
  question: { fr: string; en: string };
  answers: z.infer<typeof answerSchema>[];
}
export interface RefEntryPoint {
  id: string;
  /** Phrases deja normalisees en mots significatifs (fr et en reunis). */
  phraseTokens: string[][];
  node: string;
}
export interface RefinementBank {
  version: number;
  unknownLabel: { fr: string; en: string };
  entryPoints: RefEntryPoint[];
  nodes: Map<string, RefNode>;
  /** Familles atteignables depuis chaque reponse (cle `${nodeId}/${answerId}`). */
  reachable: Map<string, Set<string>>;
}

export function buildRefinementBank(raw: unknown, cb: CompletionBank): RefinementBank {
  const f = refinementFileSchema.parse(raw);
  const nodes = new Map<string, RefNode>();
  for (const n of f.nodes) {
    if (nodes.has(n.id)) throw new BankError(`noeud duplique: ${n.id}`);
    if (new Set(n.answers.map((a) => a.id)).size !== n.answers.length) throw new BankError(`${n.id}: reponses dupliquees`);
    nodes.set(n.id, n);
  }

  // Feuilles : famille et sous-theme existent, assez de resultats, plans suffisants.
  const subthemeEntries = new Map<string, typeof cb.entries>();
  for (const e of cb.entries) {
    const k = `${e.family}/${e.subtheme}`;
    subthemeEntries.set(k, [...(subthemeEntries.get(k) ?? []), e]);
  }
  for (const n of nodes.values()) {
    for (const a of n.answers) {
      if (a.next !== undefined && !nodes.has(a.next)) throw new BankError(`${n.id}/${a.id}: noeud inconnu ${a.next}`);
      if (a.leaf) {
        const fam = cb.families.get(a.leaf.family);
        if (!fam) throw new BankError(`${n.id}/${a.id}: famille inconnue ${a.leaf.family}`);
        const es = subthemeEntries.get(`${a.leaf.family}/${a.leaf.subtheme}`);
        if (!es) throw new BankError(`${n.id}/${a.id}: sous-theme inconnu ${a.leaf.subtheme}`);
        if (es.length < MIN_LEAF_RESULTS) throw new BankError(`${n.id}/${a.id}: moins de ${MIN_LEAF_RESULTS} completions`);
        if (fam.planFamilyId) {
          const plans = new Set(es.flatMap((e) => e.plan_proposal_ids));
          if (plans.size < MIN_LEAF_RESULTS) throw new BankError(`${n.id}/${a.id}: moins de ${MIN_LEAF_RESULTS} propositions de plan`);
        }
      }
    }
  }

  // Cycles, profondeur maximale, familles atteignables.
  const depth = new Map<string, number>();
  const reachable = new Map<string, Set<string>>();
  const visiting = new Set<string>();
  const visit = (nid: string): { depth: number; families: Set<string> } => {
    if (visiting.has(nid)) throw new BankError(`cycle dans l'arbre d'affinage: ${nid}`);
    const known = depth.get(nid);
    if (known !== undefined) {
      const fams = new Set<string>();
      for (const a of nodes.get(nid)!.answers) for (const x of reachable.get(`${nid}/${a.id}`)!) fams.add(x);
      return { depth: known, families: fams };
    }
    visiting.add(nid);
    let d = 1;
    const all = new Set<string>();
    for (const a of nodes.get(nid)!.answers) {
      const fams = new Set<string>();
      if (a.leaf) fams.add(a.leaf.family);
      else {
        const sub = visit(a.next!);
        d = Math.max(d, 1 + sub.depth);
        for (const x of sub.families) fams.add(x);
      }
      reachable.set(`${nid}/${a.id}`, fams);
      for (const x of fams) all.add(x);
    }
    visiting.delete(nid);
    depth.set(nid, d);
    return { depth: d, families: all };
  };

  const seenEntry = new Set<string>();
  const seenPhrase = new Map<string, string>();
  const entryPoints: RefEntryPoint[] = [];
  const reachedNodes = new Set<string>();
  const markReached = (nid: string): void => {
    if (reachedNodes.has(nid)) return;
    reachedNodes.add(nid);
    for (const a of nodes.get(nid)!.answers) if (a.next) markReached(a.next);
  };
  for (const e of f.entry_points) {
    if (seenEntry.has(e.id)) throw new BankError(`point d'entree duplique: ${e.id}`);
    seenEntry.add(e.id);
    if (!nodes.has(e.node)) throw new BankError(`${e.id}: noeud inconnu ${e.node}`);
    const d = visit(e.node).depth;
    if (d > MAX_DEPTH) throw new BankError(`${e.id}: profondeur ${d} > ${MAX_DEPTH}`);
    markReached(e.node);
    const phraseTokens: string[][] = [];
    for (const p of [...e.phrases.fr, ...e.phrases.en]) {
      const t = tokenize(p);
      if (t.length === 0) throw new BankError(`${e.id}: phrase sans mot significatif: ${p}`);
      const key = t.join(" ");
      const owner = seenPhrase.get(key);
      if (owner !== undefined && owner !== e.id) throw new BankError(`${e.id}: phrase deja utilisee par ${owner}: ${p}`);
      if (owner === e.id) continue;
      seenPhrase.set(key, e.id);
      phraseTokens.push(t);
    }
    entryPoints.push({ id: e.id, phraseTokens, node: e.node });
  }
  for (const nid of nodes.keys()) {
    if (!reachedNodes.has(nid)) throw new BankError(`noeud inatteignable: ${nid}`);
  }
  return { version: f.bank_version, unknownLabel: f.unknown_label, entryPoints, nodes, reachable };
}

export function loadRefinementBank(cb: CompletionBank, dir: string = fileURLToPath(new URL("../../banks/", import.meta.url))): RefinementBank {
  return buildRefinementBank(JSON.parse(readFileSync(join(dir, "refinement.json"), "utf8")) as unknown, cb);
}
