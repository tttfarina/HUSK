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

// Garde-fou de vie privee : le but ne doit contenir ni adresse e-mail ni longue suite de chiffres.
const EMAIL = /[^\s@]+@[^\s@]+\.[^\s@]+/;
const LONG_DIGITS = /\d[\d\s.-]{7,}\d/;

export const requestSchema = z.strictObject({
  schema_version: z.literal(SCHEMA_VERSION),
  goal_text: z
    .string()
    .trim()
    .min(1)
    .max(MAX_GOAL_CHARS)
    .refine((s) => !EMAIL.test(s) && !LONG_DIGITS.test(s), "contains_personal_identifier"),
  /** Niveau declare par la personne, de 1 a 5. Facultatif. */
  declared_level: z.number().int().min(1).max(5).optional(),
  profile_summary: profileSummarySchema.optional(),
  /** Restreint la banque exposee a l'IA (extrait autorise). Absent = toutes les familles. */
  allowed_family_ids: z.array(z.string().regex(/^[a-z][a-z0-9_]*$/).max(40)).min(1).max(12).optional(),
});
export type GoalRequest = z.infer<typeof requestSchema>;
