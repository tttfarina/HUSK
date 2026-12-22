import type { Bank } from "../contract/bank.ts";
import { SCHEMA_VERSION } from "../contract/bank.ts";
import type { CompletionBank } from "../contract/completions.ts";
import { MAX_GOAL_CHARS, requestSchema, type ProfileSummary } from "../contract/request.ts";
import { UNKNOWN_ANSWER_ID, type RefinementBank } from "../contract/refinement.ts";
import { CompletionEngine, CONSTANTS, type Suggestion } from "../completion/engine.ts";
import { queryTokens } from "../completion/normalize.ts";
import { matchEntryPoint, refine, signalsFromProfile, type LeafResult } from "../completion/refine.ts";
import type { CallResult, ModelCaller } from "../openrouter/client.ts";
import { analyzeGoal } from "./analyze.ts";
import { analyzeEvent } from "./analyze-event.ts";
import { AGE_BANDS, BUDGETS, RELATIONS, type EventBanks } from "../contract/events.ts";
import { UNKNOWN_EVENT } from "../contract/event-response.ts";
import { EventRecognizer } from "../events/recognize.ts";
import { selectIdeas, type IdeaQuery } from "../events/ideas.ts";
import { buildGoalVocabulary, buildVocabulary, sanitizeTokens } from "../events/vocabulary.ts";
import { cacheKey, MemoryCache, type CacheStore } from "./cache.ts";
import { Semaphore } from "./semaphore.ts";
import { DecisionStats, DEFAULT_QUOTA, QuotaTracker, type QuotaConfig, type QuotaRefusal, type Reservation } from "./usage.ts";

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
  | "ai_busy"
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
  /** Banques d'evenements : active `decideEvent`. */
  events?: EventBanks;
  /** Appels simultanes maximum vers le fournisseur d'IA, pour tout le service (defaut 8). */
  maxConcurrentAi?: number;
  /** Appels en attente d'une place avant refus `ai_busy` (defaut 64). */
  maxQueuedAi?: number;
}

export const DEFAULT_MAX_CONCURRENT_AI = 8;
export const DEFAULT_MAX_QUEUED_AI = 64;

const REFUSED_CALL: CallResult = { ok: false, kind: "network", latencyMs: 0, usage: { inputTokens: 0, outputTokens: 0, costUsd: null } };

/** Etat d'un appel IA garde : raison d'un refus eventuel et cout retenu. */
interface Guard {
  call: ModelCaller;
  refusal(): QuotaRefusal | "busy" | null;
  costUsd(): number;
}

/** Contexte d'idees : categories fermees, jamais de prenom ni de texte libre. */
export interface EventIdeaContext {
  relation?: (typeof RELATIONS)[number];
  age_band?: (typeof AGE_BANDS)[number];
  budget?: (typeof BUDGETS)[number];
}

export interface EventLadderInput {
  text: string;
  context?: EventIdeaContext | undefined;
  /** Type choisi par la personne apres une question de clarification : liste fermee, jamais d'IA. */
  context_type?: string | undefined;
  user?: LadderInput["user"];
}

export type EventFallbackReason = Exclude<FallbackReason, "no_completions">;

export type EventDecision =
  | { kind: "local"; event_type_id: string; match: number }
  | { kind: "clarification"; question_id: "clarify.event_type"; options: string[]; unknown_answer_id: string }
  | { kind: "cache"; event_type_id: string; idea_ids: string[] }
  | { kind: "ai"; event_type_id: string; idea_ids: string[] }
  | { kind: "fallback"; reason: EventFallbackReason; event_type_ids: string[] }
  | { kind: "invalid"; reason: string };

export const DEFAULT_CACHE_TTL_MS = 7 * 24 * 3600 * 1000;
export const DEFAULT_CACHE_MAX_ENTRIES = 5000;
/** Les mots significatifs doivent totaliser au moins ce nombre de lettres avant tout cache ou appel IA. */
export const MIN_AI_CHARS = 4;

export class DecisionLadder {
  readonly engine: CompletionEngine;
  readonly stats: DecisionStats;
  readonly quota: QuotaTracker;
  /** Compteurs de l'echelle des evenements (separes de ceux des completions). */
  readonly eventStats = new DecisionStats();
  private readonly recognizer: EventRecognizer | undefined;
  private readonly vocabulary: ReadonlySet<string> | undefined;
  private readonly goalVocabulary: ReadonlySet<string>;
  private readonly gate: Semaphore;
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
    this.recognizer = o.events ? new EventRecognizer(o.events.events) : undefined;
    this.vocabulary = o.events ? buildVocabulary(o.events, o.completions) : undefined;
    this.goalVocabulary = buildGoalVocabulary(o.completions, o.events);
    this.gate = new Semaphore(o.maxConcurrentAi ?? DEFAULT_MAX_CONCURRENT_AI, o.maxQueuedAi ?? DEFAULT_MAX_QUEUED_AI);
  }

  /**
   * Enveloppe l'appel au modele : chaque requete HTTP reelle (premiere tentative, nouvelle tentative, repli de
   * mode) reserve le quota AVANT de partir, la concurrence globale est plafonnee, et le cout reel remplace le
   * cout suppose apres coup. Aucun appel ne part si une reservation est refusee.
   */
  private guard(userId: string, base: ModelCaller): Guard {
    let refusal: QuotaRefusal | "busy" | null = null;
    let cost = 0;
    const call: ModelCaller = async (input) => {
      const first = this.quota.reserve(userId, this.now());
      if (!first.ok) {
        refusal ??= first.reason;
        return REFUSED_CALL;
      }
      const extras: Reservation[] = [];
      if (!(await this.gate.acquire())) {
        this.quota.refund(first.reservation);
        refusal ??= "busy";
        return REFUSED_CALL;
      }
      try {
        const r = await base({
          ...input,
          beforeExtraRequest: () => {
            const more = this.quota.reserve(userId, this.now());
            if (!more.ok) {
              refusal ??= more.reason;
              return false;
            }
            extras.push(more.reservation);
            return true;
          },
        });
        cost += this.quota.settle(first.reservation, r.usage.costUsd);
        for (const e of extras) cost += this.quota.settle(e, null);
        return r;
      } catch (e) {
        // Echec inattendu du client : la requete a pu partir, on garde le cout suppose.
        cost += this.quota.settle(first.reservation, null);
        for (const x of extras) cost += this.quota.settle(x, null);
        throw e;
      } finally {
        this.gate.release();
      }
    };
    return { call, refusal: () => refusal, costUsd: () => cost };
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
    // La longueur est controlee AVANT toute autre analyse du texte (aucune regex sur une entree non bornee).
    if (typeof input.text !== "string" || input.text.length > MAX_GOAL_CHARS) return this.done({ kind: "invalid", reason: "text_rejected" });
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

    // Minimisation : seuls les mots du vocabulaire des banques relues peuvent partir vers l'IA (ni prenom, ni
    // lieu, ni URL, ni pseudo, ni nombre). Meme chaine que pour les evenements.
    const words = sanitizeTokens(tokens, this.goalVocabulary);
    if (words.join("").length < MIN_AI_CHARS) return this.fallback("too_short");

    // 3. Cache (aucun envoi : pas de consentement requis). La cle inclut ce qui filtre la reponse (profil sans enfant).
    const key = cacheKey(words, `goal|${input.profile?.children_count === "0" ? "no_children" : ""}`, this.o.completions.version);
    const cached = await this.cache.get(key, this.now());
    if (cached) {
      const suggestions = this.engine.pick(cached);
      if (suggestions.length > 0) return this.done({ kind: "cache", suggestions });
    }

    // 4. IA selectrice, en dernier recours, avec consentement et connexion.
    if (!this.o.ai) return this.fallback("ai_disabled");
    if (!input.user || !input.user.authenticated) return this.fallback("not_authenticated");
    if (!input.user.ai_consent) return this.fallback("no_consent");

    const g = this.guard(input.user.id, this.o.ai.call);
    const report = await analyzeGoal(
      { schema_version: SCHEMA_VERSION, goal_text: words.join(" "), ...(input.profile ? { profile_summary: input.profile } : {}) },
      this.o.plans,
      g.call,
      this.o.ai.model,
      { maxAttempts: 2 },
    );
    // Cout compte meme si la reponse est rejetee : l'appel a eu lieu (reserve avant, ajuste apres).
    this.stats.aiCostUsd += g.costUsd();
    const refused = g.refusal();
    if (refused && report.outcome.status !== "accepted") return this.fallback(refused === "busy" ? "ai_busy" : (`quota_${refused}` as FallbackReason));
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

  private doneEvent<D extends EventDecision>(d: D): D {
    this.eventStats.count(d.kind);
    return d;
  }

  private eventFallback(reason: EventFallbackReason): EventDecision {
    return this.doneEvent({ kind: "fallback", reason, event_type_ids: this.o.events!.events.list.map((t) => t.id) });
  }

  /**
   * Echelle de decision pour reconnaitre un type d'evenement (docs/specs/assistant-evenements.md, section 4) :
   * validation, type deja choisi, reconnaissance locale, clarification fermee, cache, IA selectrice (dernier
   * recours), repli manuel. L'IA ne renvoie que des identifiants (type d'evenement, idees) ; elle ne recoit que
   * des mots presents dans le vocabulaire des banques : un prenom ou un lieu ne part jamais.
   */
  async decideEvent(input: EventLadderInput): Promise<EventDecision> {
    const banks = this.o.events;
    if (!banks || !this.recognizer || !this.vocabulary) return this.doneEvent({ kind: "invalid", reason: "events_unavailable" });
    if (typeof input.text !== "string" || input.text.length > MAX_GOAL_CHARS) return this.doneEvent({ kind: "invalid", reason: "text_rejected" });
    const valid = requestSchema.safeParse({ schema_version: SCHEMA_VERSION, goal_text: input.text });
    if (!valid.success) return this.doneEvent({ kind: "invalid", reason: "text_rejected" });
    const ctx = input.context ?? {};
    const okEnum = (v: string | undefined, list: readonly string[]): boolean => v === undefined || list.includes(v);
    if (
      Object.keys(ctx).some((k) => !["relation", "age_band", "budget"].includes(k)) ||
      !okEnum(ctx.relation, RELATIONS) ||
      !okEnum(ctx.age_band, AGE_BANDS) ||
      !okEnum(ctx.budget, BUDGETS)
    ) {
      return this.doneEvent({ kind: "invalid", reason: "bad_context" });
    }
    if (input.context_type !== undefined) {
      if (!banks.events.types.has(input.context_type)) return this.doneEvent({ kind: "invalid", reason: "unknown_context_type" });
      return this.doneEvent({ kind: "local", event_type_id: input.context_type, match: 1000 });
    }

    // 1. Reconnaissance locale (memes principes que la completion).
    const rec = this.recognizer.recognize(input.text);
    if (rec.outcome.kind === "recognized") return this.doneEvent({ kind: "local", event_type_id: rec.outcome.type_id, match: rec.outcome.match });
    // 2. Clarification a choix ferme.
    if (rec.outcome.kind === "ambiguous") {
      return this.doneEvent({ kind: "clarification", question_id: "clarify.event_type", options: rec.outcome.options, unknown_answer_id: UNKNOWN_ANSWER_ID });
    }

    const words = sanitizeTokens(rec.tokens, this.vocabulary);
    if (words.join("").length < MIN_AI_CHARS) return this.eventFallback("too_short");

    // 3. Cache (aucun envoi : pas de consentement requis). Cle sans texte ni identifiant.
    const key = cacheKey(words, `event|${ctx.relation ?? ""}|${ctx.age_band ?? ""}|${ctx.budget ?? ""}`, banks.events.version);
    const cached = await this.cache.get(key, this.now());
    if (cached && cached.length > 0 && banks.events.types.has(cached[0]!) && cached.slice(1).every((i) => banks.ideas.byId.has(i))) {
      return this.doneEvent({ kind: "cache", event_type_id: cached[0]!, idea_ids: cached.slice(1) });
    }

    // 4. IA selectrice, en dernier recours, avec consentement et connexion.
    if (!this.o.ai) return this.eventFallback("ai_disabled");
    if (!input.user || !input.user.authenticated) return this.eventFallback("not_authenticated");
    if (!input.user.ai_consent) return this.eventFallback("no_consent");

    const query: IdeaQuery = { ...ctx, limit: 12 };
    const candidates = Object.keys(ctx).length > 0 ? selectIdeas(banks.ideas, query).map((p) => banks.ideas.byId.get(p.id)!) : [];
    const g = this.guard(input.user.id, this.o.ai.call);
    const report = await analyzeEvent(words.join(" "), ctx, banks.events, candidates, g.call, this.o.ai.model, { maxAttempts: 2 });
    this.eventStats.aiCostUsd += g.costUsd();
    const refused = g.refusal();
    if (refused && report.outcome.status !== "accepted") return this.eventFallback(refused === "busy" ? "ai_busy" : (`quota_${refused}` as EventFallbackReason));
    if (report.outcome.status === "error") return this.eventFallback("ai_error");
    if (report.outcome.status === "rejected") return this.eventFallback("ai_rejected");
    const value = report.outcome.value;
    if (value.event_type_id === UNKNOWN_EVENT) return this.eventFallback("ai_unknown");
    await this.cache.set(key, [value.event_type_id, ...value.idea_ids], this.ttl, this.now());
    return this.doneEvent({ kind: "ai", event_type_id: value.event_type_id, idea_ids: value.idea_ids });
  }
}
