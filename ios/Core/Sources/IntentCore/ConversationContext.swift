import Foundation
import OnboardingCore
import ProfileCore

/// What the assistant remembers during a conversation: the last proposal (to understand "put it on tomorrow", "not the
/// second one"), how many closed questions were asked in a row, and the language and tone of the sentences.
///
/// It lives in memory, for the current conversation only: `reset()` forgets everything (the person clears the history).
/// It holds no text typed by the person, except the answers of the project being prepared (`guided`).
@MainActor
public struct ConversationContext {
    /// A closed question is never asked more than this many times in a row: after that, the assistant offers to keep
    /// the sentence as a note, or points to the card, instead of asking again.
    public static let maxPrecisionStreak = 3
    /// The online assistant talks a project through one question at a time. The server ends it after five; this is only
    /// a safety net.
    public static let maxOnlineQuestionStreak = 8

    public var language: OnboardingLanguage
    public var tone: AssistantTone
    public private(set) var lastProposal: Proposal?
    /// Number of replies so far: it chooses the variant of a sentence (the same turn always gives the same variant).
    public private(set) var turn = 0
    /// Closed questions asked in a row.
    public private(set) var precisionStreak = 0
    /// The project being prepared question by question, if any. Any other reply ends it.
    public private(set) var guided: GuidedFlow?
    /// The last reply was a question of the online assistant: the next sentence is most likely its answer.
    public private(set) var awaitsOnlineAnswer = false

    public init(language: OnboardingLanguage = .fr, tone: AssistantTone = AssistantTone.default) {
        self.language = language
        self.tone = tone
    }

    /// The last proposal, only while it still waits for an answer.
    public var pendingProposal: Proposal? {
        guard let proposal = lastProposal, proposal.state == .pending else { return nil }
        return proposal
    }

    public var canAskPrecision: Bool { precisionStreak < Self.maxPrecisionStreak }
    public var canAskOnline: Bool { precisionStreak < Self.maxOnlineQuestionStreak }

    /// True when the last proposal only holds shopping articles ("also add bread" then means the shopping list).
    public var lastWasShopping: Bool {
        guard let proposal = lastProposal, !proposal.cards.isEmpty else { return false }
        return proposal.cards.allSatisfy { $0.kind == .addShoppingItem }
    }

    /// Notes what the last reply did. A reply with no question puts the counter back to zero.
    public mutating func recordTurn(
        proposal: Proposal?, askedQuestion: Bool, guided: GuidedFlow? = nil, isOnline: Bool = false
    ) {
        self.guided = guided
        awaitsOnlineAnswer = isOnline && askedQuestion
        if let proposal { lastProposal = proposal }
        turn += 1
        precisionStreak = askedQuestion ? precisionStreak + 1 : 0
    }

    /// Forgets the conversation. Language and tone stay.
    public mutating func reset() {
        lastProposal = nil
        turn = 0
        precisionStreak = 0
        guided = nil
        awaitsOnlineAnswer = false
    }
}
