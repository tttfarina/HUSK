import { readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { z } from "zod";
import { fold, tokenize } from "../completion/normalize.ts";
import { BankError, ID_PATTERN, SCHEMA_VERSION, type Bank } from "./bank.ts";

export const MAX_COMPLETION_TEXT = 90;
export const MIN_COMPLETION_TEXT = 6;
export const MAX_TERMS_PER_LANG = 40;

const id = z.string().regex(ID_PATTERN).max(64);
const shortId = z.string().regex(/^[a-z][a-z0-9_]*$/).max(40);
const term = z.string().min(2).max(40);
const termList = z.array(term).max(MAX_TERMS_PER_LANG);
const sentenceEnd = z.string().min(MIN_COMPLETION_TEXT).max(MAX_COMPLETION_TEXT);

export const conditionsSchema = z.strictObject({
  /** Souple : une situation de profil correspondante remonte la suggestion. */
  situation: z.array(z.enum(["studies", "work", "job_seeking", "home", "retired", "other"])).min(1).max(6).optional(),
  /** `true` : suggestion exclue si le profil indique 0 enfant ; remontee s'il y en a. */
  has_children: z.literal(true).optional(),
  energy_peak: z.array(z.enum(["morning", "afternoon", "evening", "variable"])).min(1).max(4).optional(),
});

export const completionEntrySchema = z.strictObject({
  id,
  family: shortId,
  subtheme: shortId,
  /** Fin de phrase (apres « J'aimerais » / « I'd like to »), sans majuscule ni ponctuation finale. */
  text: z.strictObject({ fr: sentenceEnd, en: sentenceEnd }),
  keywords: z.strictObject({ fr: termList, en: termList }),
  synonyms: z.strictObject({ fr: termList, en: termList }),
  popularity: z.number().int().min(1).max(100),
  conditions: conditionsSchema.optional(),
  /** Propositions de la banque de plans que ce choix implique (facultatif). */
  plan_proposal_ids: z.array(id).max(6),
});
export type CompletionEntry = z.infer<typeof completionEntrySchema>;

export const completionsFileSchema = z.strictObject({
  schema_version: z.literal(SCHEMA_VERSION),
  bank_version: z.number().int().min(1),
  families: z
    .array(
      z.strictObject({
        id: shortId,
        label: z.strictObject({ fr: z.string().min(1).max(60), en: z.string().min(1).max(60) }),
        /** Famille de la banque de plans correspondante, si elle existe. */
        plan_family_id: shortId.optional(),
      }),
    )
    .min(1)
    .max(40),
  completions: z.array(completionEntrySchema).min(1).max(5000),
});

export interface CompletionFamily {
  id: string;
  label: { fr: string; en: string };
  planFamilyId?: string;
}
export interface CompletionBank {
  version: number;
  families: Map<string, CompletionFamily>;
  entries: CompletionEntry[];
  byId: Map<string, CompletionEntry>;
}

/** Contenu a ne jamais publier : chiffres (aucun conseil chiffre), promesses, vocabulaire medical encadre. */
const FORBIDDEN =
  /\d|garanti|guarante|medicament|medication|traitement|treatment|diagnosti|prescri|posolog|dosage|regime alimentaire|\bdiet\b|maigrir|lose weight|guerir|\bcure\b|miracle/;

/** Construit et valide la banque de completions. `plans` : banque de plans, pour verifier les liens. */
export function buildCompletionBank(raw: unknown, plans: Bank): CompletionBank {
  const f = completionsFileSchema.parse(raw);
  const families = new Map<string, CompletionFamily>();
  for (const fam of f.families) {
    if (fam.id === "unknown") throw new BankError("identifiant de famille reserve: unknown");
    if (families.has(fam.id)) throw new BankError(`famille dupliquee: ${fam.id}`);
    if (fam.plan_family_id !== undefined && !plans.families.has(fam.plan_family_id)) {
      throw new BankError(`${fam.id}: famille de plans inconnue ${fam.plan_family_id}`);
    }
    families.set(fam.id, {
      id: fam.id,
      label: fam.label,
      ...(fam.plan_family_id !== undefined ? { planFamilyId: fam.plan_family_id } : {}),
    });
  }
  const byId = new Map<string, CompletionEntry>();
  const texts = { fr: new Set<string>(), en: new Set<string>() };
  const used = new Set<string>();
  for (const e of f.completions) {
    const fail = (m: string): never => {
      throw new BankError(`${e.id}: ${m}`);
    };
    if (byId.has(e.id)) fail("id duplique");
    const fam = families.get(e.family);
    if (!fam) return fail(`famille inconnue ${e.family}`);
    for (const lang of ["fr", "en"] as const) {
      const key = fold(e.text[lang]);
      if (key === "") fail(`texte ${lang} vide apres normalisation`);
      if (texts[lang].has(key)) fail(`texte ${lang} en double`);
      texts[lang].add(key);
      if (e.text[lang] !== e.text[lang].trim()) fail(`texte ${lang} avec espaces en bordure`);
      if (/[.!?…]$/.test(e.text[lang])) fail(`texte ${lang} avec ponctuation finale`);
      if (FORBIDDEN.test(fold(e.text[lang]))) fail(`texte ${lang} contient un terme interdit (chiffre, promesse ou sujet medical)`);
      if (e.keywords[lang].length === 0) fail(`aucun mot-cle ${lang}`);
      for (const t of [...e.keywords[lang], ...e.synonyms[lang]]) {
        if (tokenize(t).length === 0) fail(`terme ${lang} sans mot significatif: ${t}`);
      }
    }
    if (new Set(e.plan_proposal_ids).size !== e.plan_proposal_ids.length) fail("liens de plan dupliques");
    for (const pid of e.plan_proposal_ids) {
      if (!fam.planFamilyId) fail(`lien de plan ${pid} alors que la famille n'a pas de famille de plans`);
      if (!plans.families.get(fam.planFamilyId!)!.proposals.has(pid)) fail(`proposition inconnue ou d'une autre famille: ${pid}`);
    }
    used.add(e.family);
    byId.set(e.id, e);
  }
  for (const fid of families.keys()) {
    if (!used.has(fid)) throw new BankError(`famille sans completion: ${fid}`);
  }
  return { version: f.bank_version, families, entries: f.completions, byId };
}

export function loadCompletionBank(plans: Bank, dir: string = fileURLToPath(new URL("../../banks/", import.meta.url))): CompletionBank {
  return buildCompletionBank(JSON.parse(readFileSync(join(dir, "completions.json"), "utf8")) as unknown, plans);
}
