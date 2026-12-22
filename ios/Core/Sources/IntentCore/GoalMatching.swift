import Foundation
import CompletionCore

/// What a goal-like sentence matched in the plan bank.
public struct GoalMatch: Equatable, Sendable {
    /// Id of the completion entry that matched.
    public let completionID: String
    /// The family of the plan bank (PlanCore) the goal leads to. Always set: a goal without plan family is not a match.
    public let planFamilyID: String

    public init(completionID: String, planFamilyID: String) {
        self.completionID = completionID
        self.planFamilyID = planFamilyID
    }
}

/// Recognises a sentence that looks like a goal or an event ("marathon", "learn the guitar"), so it goes to the plan
/// journey instead of becoming a simple task. Local and deterministic; a stub replaces it in tests.
public protocol GoalMatching: Sendable {
    func match(_ text: String) -> GoalMatch?
}

/// Uses the completion engine of CompletionCore (the same banks as the goal field of the welcome).
public struct CompletionGoalMatcher: GoalMatching {
    private let engine: CompletionEngine

    public init(engine: CompletionEngine) {
        self.engine = engine
    }

    public func match(_ text: String) -> GoalMatch? {
        let result = engine.complete(CompletionQuery(text: text, limit: 1))
        guard result.topMatch >= CompletionConstants.localThreshold,
              let first = result.suggestions.first,
              let entry = engine.bank.entry(first.id),
              let planFamily = engine.bank.family(entry.family)?.planFamilyID else { return nil }
        return GoalMatch(completionID: entry.id, planFamilyID: planFamily)
    }
}
