import Foundation
import AdaptationCore
import IntentCore

/// A tappable answer under the last message: a closed question, a suggestion, an answer of a quick action.
/// The label is either a text that already exists (a card title, an example) or a key of the String Catalog of the app.
public struct QuickReply: Identifiable, Equatable, Sendable {
    public enum Label: Equatable, Sendable {
        case verbatim(String)
        case catalogKey(String)
    }

    /// What tapping the answer does. Always one of a closed list: never free text.
    public enum Action: Equatable, Sendable {
        /// Sends the sentence as if the person had typed it (suggestions, examples).
        case send(String)
        /// An answer of a closed question of the resolver ("a task" / "a note").
        case choose(ClarificationOption)
        /// An answer of a precision question ("which card?", "which day?").
        case followUp(FollowUp)
        /// Answers of the closed questions of a quick action (tired, short on time, something came up).
        case timeLeft(Int?)
        case duration(Int)
        case start(UnexpectedStart)
    }

    public let id: String
    public let label: Label
    public let action: Action

    public init(id: String, label: Label, action: Action) {
        self.id = id
        self.label = label
        self.action = action
    }
}

/// One message of the conversation.
public struct ConversationMessage: Identifiable {
    public enum Content {
        /// What the person typed or chose.
        case user(String)
        /// A sentence of the assistant.
        case assistantText(String)
        /// Cards to approve or cancel, shown in the thread.
        case proposal(Proposal)
        /// Answers to tap. Only the last message of the thread can hold some.
        case quickReplies([QuickReply])
        /// A discreet line (history cleared, language change...).
        case system(String)
    }

    public enum Author: Equatable, Sendable {
        case user
        case assistant
        case system
    }

    public let id: UUID
    public let date: Date
    public let content: Content

    public init(id: UUID = UUID(), date: Date, content: Content) {
        self.id = id
        self.date = date
        self.content = content
    }

    public var author: Author {
        switch content {
        case .user: return .user
        case .assistantText, .proposal, .quickReplies: return .assistant
        case .system: return .system
        }
    }

    /// The text of a bubble (user, assistant or system), nil for cards and answers.
    public var text: String? {
        switch content {
        case .user(let text), .assistantText(let text), .system(let text): return text
        case .proposal, .quickReplies: return nil
        }
    }

    public var proposal: Proposal? {
        if case .proposal(let value) = content { return value }
        return nil
    }

    public var quickReplies: [QuickReply]? {
        if case .quickReplies(let value) = content { return value }
        return nil
    }
}

/// What a responder answers: sentences, cards, closed answers, and what the app must do next (open a screen, start a
/// quick action). Parts are shown in order.
public struct ConversationReply {
    public enum Part {
        case text(String)
        case proposal(Proposal)
        case quickReplies([QuickReply])
        case system(String)
        /// Open an existing screen (the app decides how).
        case route(AssistantRoute)
        /// Start the closed questions of a quick action (see AdaptationCore).
        case quickAction(QuickActionKind, minutes: Int?)
    }

    public enum Source: Equatable, Sendable {
        case local
        /// Answered by the online assistant (after consent, through our server). Shown with a discreet indicator.
        case online
    }

    public var parts: [Part]
    public var source: Source
    /// The local responder did not really understand: an online fallback, if one is allowed, may do better.
    public var isUncertain: Bool
    /// The reply asks a closed question (counts for the limit of questions in a row).
    public var asksPrecision: Bool
    /// The local answer is obviously enough and cheap (a greeting, a thanks, a follow-up on a card, a screen to open):
    /// the router keeps it and never asks the online assistant, which saves a call.
    public var isLocalShortcut: Bool
    /// The project being prepared, waiting for the answer to the question this reply asks.
    public var guided: GuidedFlow?

    public init(
        parts: [Part], source: Source = .local, isUncertain: Bool = false, asksPrecision: Bool = false,
        isLocalShortcut: Bool = false, guided: GuidedFlow? = nil
    ) {
        self.parts = parts
        self.source = source
        self.isUncertain = isUncertain
        self.asksPrecision = asksPrecision
        self.isLocalShortcut = isLocalShortcut
        self.guided = guided
    }

    /// The proposal of the reply, if it carries one.
    public var proposal: Proposal? {
        for part in parts {
            if case .proposal(let value) = part { return value }
        }
        return nil
    }

    /// The sentences of the reply, in order.
    public var texts: [String] {
        parts.compactMap { part in
            if case .text(let value) = part { return value }
            return nil
        }
    }

    public var quickReplies: [QuickReply] {
        for part in parts {
            if case .quickReplies(let value) = part { return value }
        }
        return []
    }

    public var route: AssistantRoute? {
        for part in parts {
            if case .route(let value) = part { return value }
        }
        return nil
    }

    /// An online answer may only talk and propose cards to approve: it can never open a screen or start an action by
    /// itself. This keeps what is invented by a remote service behind the person's approval.
    public func restrictedForOnline() -> ConversationReply {
        let kept = parts.filter { part in
            switch part {
            case .route, .quickAction: return false
            case .text, .proposal, .quickReplies, .system: return true
            }
        }
        return ConversationReply(parts: kept, source: .online, isUncertain: false, asksPrecision: asksPrecision)
    }
}

@MainActor
extension ConversationContext {
    /// Notes what a reply did (its proposal, whether it asked a question) and moves to the next turn.
    public mutating func record(_ reply: ConversationReply) {
        recordTurn(proposal: reply.proposal, askedQuestion: reply.asksPrecision, guided: reply.guided,
                   isOnline: reply.source == .online)
    }
}
