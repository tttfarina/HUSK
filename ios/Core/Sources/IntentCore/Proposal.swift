import Foundation
import Observation

/// Where the assistant sends the person for requests that open an existing screen or parcours.
public enum AssistantRoute: Equatable, Sendable {
    /// "Empty my head" (brain dump).
    case brainDump
    /// "Prioritise my tasks" (quick sort).
    case prioritize
    /// A goal or an event: the plan journey, with the family of the plan bank when known.
    case createPlan(goal: String?, planFamilyID: String?)
    /// The focus tab, with the duration asked for if any.
    case timer(minutes: Int?)
    case findNote(query: String?)
    case archives
    /// "Tired", "short on time", "something came up": handled by the app with AdaptationCore (closed questions, then a
    /// reorganisation card to approve). `minutes` is a duration read in the sentence, if any.
    case quickAction(QuickActionKind, minutes: Int?)
}

/// What the assistant answers to a request.
public enum AssistantOutcome {
    /// Blank text.
    case empty
    /// Cards to approve or cancel.
    case proposal(Proposal)
    case route(AssistantRoute)
    case clarification(Clarification)
    case notUnderstood(NotUnderstood)
    /// Nothing to propose; `key` is a String Catalog key ("nothing to move").
    case info(key: String)
    /// "How do you work?": the fixed honest answer (`AssistantHonesty`).
    case aboutAssistant
}

/// Cards waiting for the person: nothing is written until `AssistantEngine.approve`. `AssistantEngine.cancel`
/// leaves no trace at all. A card can be edited or left out before approving.
@MainActor
@Observable
public final class Proposal: Identifiable {
    public enum State: Equatable, Sendable {
        case pending
        /// Approved and applied. Can still be undone while it is the last action.
        case approved
        case cancelled
        /// Approved, then undone.
        case undone
    }

    public let id: UUID
    /// Key of the String Catalog for the sentence that introduces the cards.
    public let introKey: String
    public private(set) var cards: [ActionCard]
    /// Cards the person left out.
    public private(set) var excluded: Set<UUID> = []
    public private(set) var state: State = .pending
    /// Set once approved: what the approval did.
    public private(set) var result: ApprovalResult?

    public init(id: UUID, introKey: String, cards: [ActionCard]) {
        self.id = id
        self.introKey = introKey
        self.cards = cards
    }

    // Only the engine closes a proposal (approve, cancel, undo).
    func markApproved(_ result: ApprovalResult) { self.result = result; state = .approved }
    func markCancelled() { state = .cancelled }
    func markUndone() { state = .undone }

    public func isIncluded(_ cardID: UUID) -> Bool { !excluded.contains(cardID) }

    /// Cards that will be applied: kept, complete.
    public var approvableCards: [ActionCard] {
        cards.filter { !excluded.contains($0.id) && $0.isComplete }
    }

    /// The number shown in "Approve (n)".
    public var approveCount: Int { state == .pending ? approvableCards.count : 0 }

    public func setIncluded(_ cardID: UUID, _ included: Bool) {
        guard state == .pending else { return }
        if included { excluded.remove(cardID) } else { excluded.insert(cardID) }
    }

    /// Changes a card before approval (title, quantity, duration, day). Ignored once the proposal is no longer pending.
    public func edit(_ cardID: UUID, _ change: (inout ActionCard) -> Void) {
        guard state == .pending, let index = cards.firstIndex(where: { $0.id == cardID }) else { return }
        var card = cards[index]
        change(&card)
        cards[index] = card
    }
}

/// What approving did.
public struct ApprovalResult: Equatable, Sendable {
    /// Cards applied.
    public let applied: Int
    /// Articles that were already on the list (nothing added).
    public let alreadyThere: Int
    /// Cards that could not be applied (invalid or missing data). Nothing technical is exposed.
    public let failed: Int

    public init(applied: Int, alreadyThere: Int, failed: Int) {
        self.applied = applied
        self.alreadyThere = alreadyThere
        self.failed = failed
    }
}
