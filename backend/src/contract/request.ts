import { z } from "zod";
import { SCHEMA_VERSION } from "./bank.ts";

export const MAX_GOAL_CHARS = 1000;

// Enumerations alignees sur ProfileSummary de docs/api/openapi.yaml (champs fermes, aucun texte libre).
export const profileSummarySchema = z.strictObject({
  age_band: z.enum(["15_17", "18_24", "25_34", "35_44", "45_54", "55_64", "65_plus"]).optional(),
  situation: z.array(z.enum(["studies", "work", "job_seeking", "home", "retired", "other"])).max(6).optional(),
  children_count: z.enum(["0", "1", "2", "3_plus"]).optional(),
  children_age_bands: z.array(z.enum(["0_3", "4_6", "7_11", "12_17"])).max(4).optional(),
  living: z.enum(["alone", "with_others"]).optional(),
  energy_peak: z.enum(["morning", "afternoon", "evening", "variable"]).optional(),
  difficulties: z
    .array(
      z.enum([
        "starting_tasks",
        "time_perception",
        "feeling_overwhelmed",
        "keeping_routine",
        "remembering_everything",
        "managing_energy",
      ]),
    )
    .max(6)
    .optional(),
});

export type ProfileSummary = z.infer<typeof profileSummarySchema>;

const isSpace = (c: string): boolean => /\s/.test(c);
const isDigit = (c: string): boolean => c >= "0" && c <= "9";

/**
 * Adresse e-mail : un segment non vide avant un « @ », puis un segment contenant un point entouré de deux
 * caracteres (equivalent de /[^\s@]+@[^\s@]+\.[^\s@]+/). Parcours lineaire, sans regex a retour arriere :
 * le temps reste proportionnel a la longueur, meme sur une entree hostile (« a@ » repete).
 */
export function containsEmail(s: string): boolean {
  let i = 0;
  const n = s.length;
  while (i < n) {
    while (i < n && isSpace(s[i]!)) i += 1;
    const start = i;
    while (i < n && !isSpace(s[i]!)) i += 1;
    if (i === start) continue;
    const segs = s.slice(start, i).split("@");
    for (let k = 0; k + 1 < segs.length; k++) {
      const dom = segs[k + 1]!;
      if (segs[k]!.length === 0) continue;
      for (let j = 1; j < dom.length - 1; j++) if (dom[j] === ".") return true;
    }
  }
  return false;
}

/**
 * Longue suite de chiffres (numero de telephone, carte...) : au moins huit caracteres entre deux chiffres
 * d'une meme suite de chiffres, espaces, points et tirets (equivalent de /\d[\d\s.-]{7,}\d/). Lineaire.
 */
export function containsLongDigits(s: string): boolean {
  let first = -1;
  let last = -1;
  for (let i = 0; i <= s.length; i++) {
    const c = i < s.length ? s[i]! : "";
    if (isDigit(c)) {
      if (first < 0) first = i;
      last = i;
    } else if (!(c !== "" && (isSpace(c) || c === "." || c === "-"))) {
      if (first >= 0 && last - first >= 8) return true;
      first = -1;
      last = -1;
    }
  }
  return false;
}

/** Garde-fou de vie privee : ni adresse e-mail ni longue suite de chiffres. Refuse aussi tout texte trop long, sans le parcourir. */
export function containsPersonalIdentifier(s: string): boolean {
  if (s.length > MAX_GOAL_CHARS) return true;
  return containsEmail(s) || containsLongDigits(s);
}

export const requestSchema = z.strictObject({
  schema_version: z.literal(SCHEMA_VERSION),
  goal_text: z
    .string()
    .trim()
    .min(1)
    .max(MAX_GOAL_CHARS, { abort: true })
    .refine((s) => !containsPersonalIdentifier(s), "contains_personal_identifier"),
  /** Niveau declare par la personne, de 1 a 5. Facultatif. */
  declared_level: z.number().int().min(1).max(5).optional(),
  profile_summary: profileSummarySchema.optional(),
  /** Restreint la banque exposee a l'IA (extrait autorise). Absent = toutes les familles. */
  allowed_family_ids: z.array(z.string().regex(/^[a-z][a-z0-9_]*$/).max(40)).min(1).max(12).optional(),
});
export type GoalRequest = z.infer<typeof requestSchema>;
