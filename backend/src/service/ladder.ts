import type { Bank } from "../contract/bank.ts";
import { SCHEMA_VERSION } from "../contract/bank.ts";
import type { CompletionBank } from "../contract/completions.ts";
import { requestSchema, type ProfileSummary } from "../contract/request.ts";
import { UNKNOWN_ANSWER_ID, type RefinementBank } from "../contract/refinement.ts";
import { CompletionEngine, CONSTANTS, type Suggestion } from "../completion/engine.ts";
import { queryTokens } from "../completion/normalize.ts";
import { matchEntryPoint, refine, signalsFromProfile, type LeafResult } from "../completion/refine.ts";
import type { ModelCaller } from "../openrouter/client.ts";
import { analyzeGoal } from "./analyze.ts";
import { cacheKey, MemoryCache, type CacheStore } from "./cache.ts";
import { DecisionStats, DEFAULT_QUOTA, QuotaTracker, type QuotaConfig } from "./usage.ts";

export interface LadderInput {
  text: string;
  profile?: ProfileSummary | undefined;
  context_family?: string | undefined;
  recent_ids?: string[] | undefined;
  recent_family_ids?: string[] | undefined;
  /** Heure locale 0..23. */
  hour?: number | undefined;
  /** Absent = aucune IA possible (hors ligne, non connecte). */
  user?: { id: string; authenticated: boolean; ai_consent: boolean } | undefined;
}

export type FallbackReason =
  | "ai_disabled"
  | "not_authenticated"
  | "no_consent"
  | "quota_user_calls"
  | "quota_user_cost"
  | "quota_global_cost"
  | "too_short"
  | "ai_error"
  | "ai_rejected"
  | "ai_unknown"
  | "no_completions";

export type Decision =
  | { kind: "local"; suggestions: Suggestion[]; top_match: number }
  | {
      kind: "refinement";
      entry_point_id: string;
      node_id: string;
      answer_ids: string[];
      unknown_answer_id: string;
      provisional: LeafResult;
    }
  | { kind: "clarification"; question_id: "clarify.family"; options: string[]; unknown_answer_id: string }
  | { kind: "cache"; suggestions: Suggestion[] }
  | { kind: "ai"; suggestions: Suggestion[]; family: string }
  | { kind: "fallback"; reason: FallbackReason; families: string[] }
  | { kind: "invalid"; reason: string };

export interface LadderOptions {
  completions: CompletionBank;
  refinement: RefinementBank;
  plans: Bank;
  /** Absent : l'etape IA est desactivee (repli manuel). */
  ai?: { call: ModelCaller; model: string };
  cache?: CacheStore<string[]>;
  quota?: QuotaConfig;
  cacheTtlMs?: number;
  cacheMaxEntries?: number;
  now?: () => number;
  stats?: DecisionStats;
}

export const DEFAULT_CACHE_TTL_MS = 7 * 24 * 3600 * 1000;
export const DEFAULT_CACHE_MAX_ENTRIES = 5000;
/** Les mots significatifs doivent totaliser au moins ce nombre de lettres avant tout cache ou appel IA. */
export const MIN_AI_CHARS = 4;

export class DecisionLadder {
  readonly engine: CompletionEngine;
  readonly stats: DecisionStats;
  readonly quota: QuotaTracker;
  private readonly o: LadderOptions;
  private readonly cache: CacheStore<string[]>;
  private readonly now: () => number;
  private readonly ttl: number;

  constructor(o: LadderOptions) {
    this.o = o;
    this.engine = new CompletionEngine(o.completions);
    this.stats = o.stats ?? new DecisionStats();
    this.quota = new QuotaTracker(o.quota ?? DEFAULT_QUOTA);
    this.cache = o.cache ?? new MemoryCache<string[]>({ maxEntries: o.cacheMaxEntries ?? DEFAULT_CACHE_MAX_ENTRIES });
    this.now = o.now ?? Date.now;
    this.ttl = o.cacheTtlMs ?? DEFAULT_CACHE_TTL_MS;
  }

  private done<D extends Decision>(d: D): D {
    this.stats.count(d.kind);
    return d;
  }

  private fallback(reason: FallbackReason): Decision {
    return this.done({ kind: "fallback", reason, families: [...this.o.completions.families.keys()] });
  }

  async decide(input: LadderInput): Promise<Decision> {
    // 0. Validation d'entree (meme garde-fou que la requete IA : vide, trop long, e-mail, numero).
    const valid = requestSchema.safeParse({ schema_version: SCHEMA_VERSION, goal_text: input.text });
    if (!valid.success) return this.done({ kind: "invalid", reason: "text_rejected" });
    if (input.context_family !== undefined && !this.o.completions.families.has(input.context_family)) {
      return this.done({ kind: "invalid", reason: "unknown_context_family" });
    }
    const tokens = queryTokens(input.text);
    const signals = signalsFromProfile(input.profile, { hour: input.hour, recent_family_ids: input.recent_family_ids });
    const refinementDecision = (m: { entry: { id: string; node: string } }): Decision => {
      const r = refine(this.o.refinement, this.o.completions, m.entry.id, [], signals);
      return this.done({
        kind: "refinement",
        entry_point_id: m.entry.id,
        node_id: m.entry.node,
        answer_ids: r.next_question?.answer_ids ?? [],
        unknown_answer_id: UNKNOWN_ANSWER_ID,
        provisional: r.provisional,
      });
    };

    // 1/2. Une idee tres floue tapee seule va directement a l'affinage (pas de completion trompeuse).
    const entry = input.context_family === undefined ? matchEntryPoint(this.o.refinement, tokens) : null;
    if (entry && entry.extra === 0) return refinementDecision(entry);

    // 1. Completion locale.
    const local = this.engine.complete({
      text: input.text,
      profile: input.profile,
      recent_ids: input.recent_ids,
      context_family: input.context_family,
    });
    if (local.suggestions.length > 0 && local.topMatch >= CONSTANTS.LOCAL_THRESHOLD && local.ambiguousFamilies.length === 0) {
      return this.done({ kind: "local", suggestions: local.suggestions, top_match: local.topMatch });
    }

    // Famille deja choisie (apres une clarification) : liste fermee dans cette famille, jamais d'IA.
    if (input.context_family !== undefined) {
      const fallbackList =
        local.suggestions.length > 0
          ? local.suggestions
          : this.engine.complete({ text: "", profile: input.profile, recent_ids: input.recent_ids, context_family: input.context_family }).suggestions;
      return this.done({ kind: "local", suggestions: fallbackList, top_match: local.topMatch });
    }

    // 2. Affinage (phrase floue avec quelques mots en plus) ou question de clarification a choix ferme.
    if (entry) return refinementDecision(entry);
    if (local.ambiguousFamilies.length > 0) {
      return this.done({ kind: "clarification", question_id: "clarify.family", options: local.ambiguousFamilies, unknown_answer_id: UNKNOWN_ANSWER_ID });
    }

    if (tokens.join("").length < MIN_AI_CHARS) return this.fallback("too_short");

    // 3. Cache (aucun envoi : pas de consentement requis).
    const key = cacheKey(tokens, input.context_family, this.o.completions.version);
    const cached = await this.cache.get(key, this.now());
    if (cached) {
      const suggestions = this.engine.pick(cached);
      if (suggestions.length > 0) return this.done({ kind: "cache", suggestions });
    }

    // 4. IA selectrice, en dernier recours, avec consentement et connexion.
    if (!this.o.ai) return this.fallback("ai_disabled");
    if (!input.user || !input.user.authenticated) return this.fallback("not_authenticated");
    if (!input.user.ai_consent) return this.fallback("no_consent");
    const refused = this.quota.check(input.user.id, this.now());
    if (refused) return this.fallback(`quota_${refused}` as FallbackReason);

    const report = await analyzeGoal(
      { schema_version: SCHEMA_VERSION, goal_text: input.text, ...(input.profile ? { profile_summary: input.profile } : {}) },
      this.o.plans,
      this.o.ai.call,
      this.o.ai.model,
      { maxAttempts: 2 },
    );
    // Cout compte meme si la reponse est rejetee : l'appel a eu lieu.
    if (report.attempts > 0) {
      const cost = this.quota.record(input.user.id, report.usage.costUsd, this.now());
      this.stats.aiCostUsd += cost;
    }
    if (report.outcome.status === "error" || report.outcome.status === "invalid_request") return this.fallback("ai_error");
    if (report.outcome.status === "rejected") return this.fallback("ai_rejected");
    const value = report.outcome.value;
    if (value.goal_family === "unknown") return this.fallback("ai_unknown");

    const fam = [...this.o.completions.families.values()].find((f) => f.planFamilyId === value.goal_family);
    if (!fam) return this.fallback("no_completions");
    const chosen = new Set(value.proposal_ids);
    const candidates = this.o.completions.entries
      .filter((e) => e.family === fam.id && (input.profile?.children_count !== "0" || !e.conditions?.has_children))
      .map((e) => ({ e, overlap: e.plan_proposal_ids.filter((p) => chosen.has(p)).length }))
      .sort((a, b) => b.overlap - a.overlap || b.e.popularity - a.e.popularity || (a.e.id < b.e.id ? -1 : 1));
    const suggestions = this.engine.pick(candidates.map((c) => c.e.id));
    // Verification finale : tout id renvoye existe dans la banque (jamais de texte de l'IA).
    if (suggestions.length === 0 || suggestions.some((s) => !this.o.completions.byId.has(s.id))) return this.fallback("no_completions");
    await this.cache.set(key, suggestions.map((s) => s.id), this.ttl, this.now());
    return this.done({ kind: "ai", suggestions, family: fam.id });
  }
}
