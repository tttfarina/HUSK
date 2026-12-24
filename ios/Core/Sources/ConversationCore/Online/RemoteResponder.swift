import Foundation
import IntentCore
import OnboardingCore
import ProfileCore

/// What the online assistant gave back for one sentence.
public enum OnlineOutcome {
    case reply(ConversationReply)
    /// Nothing usable: the router answers locally and says why in one short sentence.
    case unavailable(OnlineFailure)
}

/// The online assistant, as the router sees it.
@MainActor
public protocol OnlineAssistant {
    func respondOnline(to text: String, context: ConversationContext) async -> OnlineOutcome
}

/// Asks the server for an answer to one sentence (`POST /v1/assistant/turn`) and turns it into what the conversation
/// shows: a sentence, closed answers, or one proposal of cards. Nothing the server says is applied: every action
/// becomes a card to approve, after the checks of `ActionConverter`.
///
/// It never throws: any problem (network, refused session, invalid answer, quota) is returned as
/// `.unavailable(failure)` and the router falls back to the local responder.
@MainActor
public final class RemoteResponder: ConversationResponder, OnlineAssistant {
    private let api: any OnlineAPI
    private let consent: OnlineConsent
    private let gate: OnlineGate
    private let engine: AssistantEngine
    private let items: @MainActor () -> [OnlineItemSource]
    private let history: @MainActor () -> [OnlineHistoryTurn]
    private let protectedNames: @MainActor () -> [String]
    private let now: () -> Date
    private let calendar: () -> Calendar
    private let fixedRefusal: (@MainActor (OutOfScopeKind, ConversationContext) -> ConversationReply)?

    /// `fixedRefusal`: the fixed answer of the bank for a request the server says is outside the domain
    /// (`LocalResponder.scopeReply`). Without it, the fixed sentence of the server itself is shown (still without cards).
    public init(
        api: any OnlineAPI, consent: OnlineConsent, gate: OnlineGate, engine: AssistantEngine,
        items: @escaping @MainActor () -> [OnlineItemSource], history: @escaping @MainActor () -> [OnlineHistoryTurn],
        protectedNames: @escaping @MainActor () -> [String] = { [] }, now: @escaping () -> Date = Date.init,
        calendar: @escaping () -> Calendar = { Calendar.current },
        fixedRefusal: (@MainActor (OutOfScopeKind, ConversationContext) -> ConversationReply)? = nil
    ) {
        self.api = api
        self.consent = consent
        self.gate = gate
        self.engine = engine
        self.items = items
        self.history = history
        self.protectedNames = protectedNames
        self.now = now
        self.calendar = calendar
        self.fixedRefusal = fixedRefusal
    }

    /// `ConversationResponder`: the reply, or an empty one (which the router reads as "keep the local answer").
    public func respond(to text: String, context: ConversationContext) async -> ConversationReply {
        switch await respondOnline(to: text, context: context) {
        case .reply(let reply): return reply
        case .unavailable: return ConversationReply(parts: [])
        }
    }

    public func respondOnline(to text: String, context: ConversationContext) async -> OnlineOutcome {
        let calendar = self.calendar()
        let builder = TurnRequestBuilder(
            now: now(), calendar: calendar, language: context.language, tone: context.tone,
            filter: SensitiveDataFilter(protectedNames: protectedNames()))
        guard case .ready(let request, let refs) = builder.build(message: text, items: items(), history: history()) else {
            return .unavailable(.privateContent)
        }

        // The server must know the consent before it answers (it keeps the proof). Told again if it was not.
        if consent.record?.serverInSync == false, await consent.syncToServer() == false {
            return fail(.network)
        }

        let response: OnlineTurnResponse
        do {
            do {
                response = try await api.turn(request)
            } catch OnlineFailure.consentRequired {
                // A new anonymous session has no consent on record: tell the server once more, then ask again.
                guard await resendConsent() else { return fail(.consentRequired) }
                response = try await api.turn(request)
            }
        } catch let failure as OnlineFailure {
            return fail(failure)
        } catch {
            return fail(.network)
        }

        guard let reply = reply(from: response, refs: refs, context: context, calendar: calendar) else {
            return fail(.invalidResponse)
        }
        gate.noteSuccess(quotaRemaining: response.meta.quotaRemaining)
        return .reply(reply)
    }

    private func fail(_ failure: OnlineFailure) -> OnlineOutcome {
        gate.noteFailure(failure)
        return .unavailable(failure)
    }

    private func resendConsent() async -> Bool {
        guard let record = consent.record, record.granted else { return false }
        do {
            try await api.putConsent(granted: true, policyVersion: record.policyVersion)
            return true
        } catch {
            return false
        }
    }

    // MARK: From the answer to the conversation

    /// The parts to show, or nil when the answer cannot be used (then the local answer is shown instead).
    func reply(
        from response: OnlineTurnResponse, refs: [String: OnlineItemSource], context: ConversationContext,
        calendar: Calendar
    ) -> ConversationReply? {
        // Outside the domain: the server decided. Whatever else the answer holds (cards, a question) is never read.
        if response.meta.scope == .outOfScope { return outOfScopeReply(for: response, context: context) }

        // The sentence is shown to the person: it must hold nothing a card could not hold either.
        let sentence = SensitiveDataFilter.tidy(response.reply)
        guard !sentence.isEmpty, SensitiveDataFilter.isSafeToShow(sentence) else { return nil }
        var parts: [ConversationReply.Part] = [.text(sentence)]
        var asksPrecision = false

        if let clarification = response.clarification {
            // One bubble, as in a real conversation: "Saturday, noted. How many of you?"
            if context.canAskOnline, let replies = quickReplies(for: clarification) {
                parts = [.text(sentence + " " + clarification.question), .quickReplies(replies)]
                asksPrecision = true
            }
        } else if !response.actions.isEmpty {
            let converter = ActionConverter(
                now: now(), calendar: calendar, refs: refs, french: context.language == .fr,
                makeID: { [engine] in engine.newCardID() })
            let conversion = converter.convert(response.actions)
            // Actions were announced but none survived the checks: the answer is not trusted at all.
            guard !conversion.cards.isEmpty else { return nil }
            let proposal = engine.makeProposal(introKey: "assistant.proposal.online", cards: conversion.cards)
            parts.append(.proposal(proposal))
        }
        return ConversationReply(parts: parts, source: .online, asksPrecision: asksPrecision)
    }

    /// A refusal: a fixed sentence, no card, no question. The kind (closed list) chooses the sentence of the bank; the
    /// text of the request is never repeated.
    private func outOfScopeReply(for response: OnlineTurnResponse, context: ConversationContext) -> ConversationReply? {
        if let fixedRefusal {
            var reply = fixedRefusal(response.meta.outOfScopeKind ?? .other, context)
            reply.source = .online
            reply.isLocalShortcut = false
            return reply
        }
        let sentence = SensitiveDataFilter.tidy(response.reply)
        guard !sentence.isEmpty, SensitiveDataFilter.isSafeToShow(sentence) else { return nil }
        return ConversationReply(parts: [.text(sentence)], source: .online)
    }

    /// The closed answers: tapping one sends its words as the next sentence. Nil when a label cannot be shown.
    private func quickReplies(for clarification: OnlineClarification) -> [QuickReply]? {
        guard SensitiveDataFilter.isSafeToShow(clarification.question) else { return nil }
        var replies: [QuickReply] = []
        for (index, choice) in clarification.choices.enumerated() {
            let label = SensitiveDataFilter.singleLine(choice.label, limit: OnlineLimits.maxChoiceLabel)
            guard !label.isEmpty, SensitiveDataFilter.isSafeToShow(label) else { return nil }
            replies.append(QuickReply(id: "online\(index)", label: .verbatim(label), action: .send(label)))
        }
        return replies
    }
}
