import { loadBank } from "../src/contract/bank.ts";

export const bank = loadBank();

/** Reponse valide de reference pour la famille sport_endurance. */
export function validResponse(): Record<string, any> {
  return {
    schema_version: 1,
    goal_family: "sport_endurance",
    proposal_ids: ["p.sport.training", "p.sport.rest", "p.sport.meals"],
    questions_by_proposal: [
      { proposal_id: "p.sport.training", question_ids: ["q.start_date", "q.level", "q.sessions_per_week", "q.days"] },
      { proposal_id: "p.sport.meals", question_ids: ["q.shopping_day", "q.meals_prepped"] },
    ],
    defaults: [
      { question_id: "q.sessions_per_week", value: 3 },
      { question_id: "q.shopping_day", value: "sat" },
      { question_id: "q.days", value: ["tue", "thu"] },
    ],
    program_template_id: "t.sport.progressive_endurance",
  };
}

export const goalInput = (goal_text: string, extra: Record<string, unknown> = {}) => ({
  schema_version: 1,
  goal_text,
  ...extra,
});
