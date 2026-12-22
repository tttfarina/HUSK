import Foundation

/// Everything the ladder reads about one request. Closed values and the typed text only.
public struct LadderInput: Sendable {
    public var text: String
    public var profile: CompletionProfile?
    /// Set after a clarification question (or a manual choice of a family).
    public var contextFamily: String?
    public var recentIDs: [String]
    public var recentFamilyIDs: [String]
    /// Local hour, 0...23.
    public var hour: Int?

    public init(
        text: String, profile: CompletionProfile? = nil, contextFamily: String? = nil,
        recentIDs: [String] = [], recentFamilyIDs: [String] = [], hour: Int? = nil
    ) {
        self.text = text
        self.profile = profile
        self.contextFamily = contextFamily
        self.recentIDs = recentIDs
        self.recentFamilyIDs = recentFamilyIDs
        self.hour = hour
    }
}

/// Why nothing could be proposed automatically. The person is then offered the list of families, never blocked.
/// Raw values are the names used by the backend.
public enum FallbackReason: String, Equatable, Sendable {
    /// No selector step is plugged in (the only case with the local ladder alone).
    case aiDisabled = "ai_disabled"
    case notAuthenticated = "not_authenticated"
    case noConsent = "no_consent"
    case quota = "quota"
    case tooShort = "too_short"
    case aiError = "ai_error"
    case aiRejected = "ai_rejected"
    case noCompletions = "no_completions"
}

/// What to show for a text. The ladder goes from the cheapest step to the most expensive one.
public enum Decision: Equatable, Sendable {
    /// 1. Completions from the bank.
    case local(suggestions: [CompletionSuggestion], topMatch: Int)
    /// 2a. A vague idea: closed questions, with a provisional result already.
    case refinement(entryPointID: String, nodeID: String, answerIDs: [String], provisional: RefinementLeafResult)
    /// 2b. An ambiguous text: "is it rather about..." over 3 or 4 families (plus "I don't know").
    case clarification(options: [String])
    /// 3. Ids found again in the cache of a previous answer.
    case cache(suggestions: [CompletionSuggestion])
    /// 4. Ids chosen by the selector step, validated against the bank.
    case selected(suggestions: [CompletionSuggestion])
    /// 5. Manual choice among all the families.
    case fallback(reason: FallbackReason, families: [String])
    /// Refused before any processing (empty, too long, looks like an e-mail address or a phone number).
    case invalid(reason: String)
}

/// A cache of earlier answers of the selector step. Not implemented in this version: the ladder only knows the
/// interface. The key is built from normalised words and the context family, never from the raw text,
/// and the stored value is a list of bank ids.
public protocol DecisionCache: Sendable {
    func ids(forWords words: [String], contextFamily: String?) async -> [String]?
    func store(ids: [String], forWords words: [String], contextFamily: String?) async
}

/// What the selector step receives: normalised words and closed values, never the raw text.
public struct SelectorRequest: Sendable {
    public let words: [String]
    public let contextFamily: String?
    public let profile: CompletionProfile?
}

public enum SelectorOutcome: Equatable, Sendable {
    /// Ids of completions of the bank, best first. Anything not in the bank is rejected by the ladder.
    case ids([String])
    /// Not available (offline, not signed in, no consent, quota...). Always leads to the manual choice.
    case unavailable(FallbackReason)
}

/// The step "selector" (a very light model on the backend, later). Not implemented in this version. It only returns
/// ids of the bank: the ladder never shows a text coming from it. Consent and quotas are its own business.
public protocol SuggestionSelector: Sendable {
    func select(_ request: SelectorRequest) async -> SelectorOutcome
}

/// The decision ladder, local steps first: input check, vague idea, completion, closed question, then (only if
/// plugged in) cache and selector, then manual choice. Reference: backend/src/service/ladder.ts, steps 0 to 7.
public struct DecisionLadder: Sendable {
    public let engine: CompletionEngine
    public let refiner: Refiner
    private let cache: (any DecisionCache)?
    private let selector: (any SuggestionSelector)?

    public init(
        engine: CompletionEngine, refiner: Refiner,
        cache: (any DecisionCache)? = nil, selector: (any SuggestionSelector)? = nil
    ) {
        self.engine = engine
        self.refiner = refiner
        self.cache = cache
        self.selector = selector
    }

    public var familyIDs: [String] { engine.bank.families.map(\.id) }

    // MARK: Steps that need nothing outside the device

    private static let email = try! NSRegularExpression(pattern: "[^\\s@]+@[^\\s@]+\\.[^\\s@]+")
    private static let longDigits = try! NSRegularExpression(pattern: "[0-9][0-9\\s.-]{7,}[0-9]")

    /// Same guard as the backend request: not empty, at most 1000 characters (UTF-16 units),
    /// no e-mail address, no long run of digits.
    static func rejects(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.utf16.count > CompletionConstants.maxTextChars { return true }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        return email.firstMatch(in: trimmed, range: range) != nil || longDigits.firstMatch(in: trimmed, range: range) != nil
    }

    /// Steps 0 to 4, instant and free. Returns nil when only the cache or the selector could still help
    /// (nothing local matched and the text is long enough).
    public func decideLocally(_ input: LadderInput) -> Decision? {
        if Self.rejects(input.text) { return .invalid(reason: "text_rejected") }
        if let family = input.contextFamily, engine.bank.family(family) == nil {
            return .invalid(reason: "unknown_context_family")
        }
        let tokens = CompletionText.queryTokens(input.text)
        let signals = RefinementSignals(profile: input.profile, hour: input.hour, recentFamilyIDs: input.recentFamilyIDs)
        let entry = input.contextFamily == nil ? refiner.matchEntryPoint(tokens) : nil

        func refinementDecision(_ match: EntryPointMatch) -> Decision? {
            guard let result = refiner.refine(entryPointID: match.entryPoint.id, answers: [], signals: signals) else { return nil }
            return .refinement(
                entryPointID: match.entryPoint.id, nodeID: match.entryPoint.node,
                answerIDs: result.nextQuestion?.answerIDs ?? [], provisional: result.provisional)
        }

        // A very vague idea typed alone goes straight to the questions (no misleading completion).
        if let entry, entry.extra == 0, let decision = refinementDecision(entry) { return decision }

        // Completion from the bank.
        let local = engine.complete(CompletionQuery(
            text: input.text, profile: input.profile, recentIDs: input.recentIDs, contextFamily: input.contextFamily))
        if !local.suggestions.isEmpty, local.topMatch >= CompletionConstants.localThreshold, local.ambiguousFamilies.isEmpty {
            return .local(suggestions: local.suggestions, topMatch: local.topMatch)
        }

        // A family was already chosen: closed list inside it, nothing else is tried.
        if input.contextFamily != nil {
            let list = !local.suggestions.isEmpty
                ? local.suggestions
                : engine.complete(CompletionQuery(
                    text: "", profile: input.profile, recentIDs: input.recentIDs, contextFamily: input.contextFamily)).suggestions
            return .local(suggestions: list, topMatch: local.topMatch)
        }

        // A vague idea with a few more words, then a closed question over the competing families.
        if let entry, let decision = refinementDecision(entry) { return decision }
        if !local.ambiguousFamilies.isEmpty { return .clarification(options: local.ambiguousFamilies) }

        if tokens.joined().utf8.count < CompletionConstants.minSelectorChars {
            return .fallback(reason: .tooShort, families: familyIDs)
        }
        return nil
    }

    /// The same decision without any cache or selector: what a keystroke handler needs (synchronous).
    public func decideOffline(_ input: LadderInput) -> Decision {
        decideLocally(input) ?? .fallback(reason: .aiDisabled, families: familyIDs)
    }

    // MARK: Full ladder

    /// Local steps, then the cache, then the selector (both only if plugged in), then the manual choice.
    /// Anything coming from the cache or the selector must be an id of the bank, else it is thrown away.
    public func decide(_ input: LadderInput) async -> Decision {
        if let local = decideLocally(input) { return local }
        let words = Array(Set(CompletionText.queryTokens(input.text))).sorted()

        if let cache, let ids = await cache.ids(forWords: words, contextFamily: input.contextFamily) {
            let suggestions = engine.pick(ids)
            if !suggestions.isEmpty { return .cache(suggestions: suggestions) }
        }
        guard let selector else { return .fallback(reason: .aiDisabled, families: familyIDs) }
        let outcome = await selector.select(SelectorRequest(
            words: words, contextFamily: input.contextFamily, profile: input.profile))
        switch outcome {
        case .unavailable(let reason):
            return .fallback(reason: reason, families: familyIDs)
        case .ids(let ids):
            let known = ids.filter { engine.bank.entry($0) != nil }
            // One unknown id rejects the whole answer.
            guard known.count == ids.count, !ids.isEmpty else {
                return .fallback(reason: ids.isEmpty ? .noCompletions : .aiRejected, families: familyIDs)
            }
            let suggestions = engine.pick(ids)
            guard !suggestions.isEmpty else { return .fallback(reason: .noCompletions, families: familyIDs) }
            await cache?.store(ids: suggestions.map(\.id), forWords: words, contextFamily: input.contextFamily)
            return .selected(suggestions: suggestions)
        }
    }
}
