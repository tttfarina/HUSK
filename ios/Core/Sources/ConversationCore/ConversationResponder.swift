import Foundation
import IntentCore

/// Something that answers what the person says. The conversation only knows this protocol, so the local answers
/// (rules and fixed sentences) and, later, an online service can be swapped without touching the screens.
@MainActor
public protocol ConversationResponder {
    /// The answer to `text`, given what was said before (`context`). Never writes any data: a change only happens
    /// when the person approves a card.
    func respond(to text: String, context: ConversationContext) async -> ConversationReply
}

/// Chooses who answers, in this order:
///
/// 0. a request that is obviously outside the domain of the assistant (see `ScopePrefilter`: a poem, code, a general
///    question, medical advice, a role-play...) gets a fixed refusal at once, with no card and no call: nothing leaves the
///    phone. Distress gets a gentle fixed message, never a refusal. Only when `refusal` is set (the app sets it);
/// 1. the local answer when it is obviously enough (a greeting, a thanks, a follow-up on a card, a screen to open, a
///    quick action): exact, free, instant, and no sentence leaves the phone. Except right after a question of the
///    online assistant: the sentence is then the answer to that question;
/// 2. the online assistant, when EVERY condition holds (see `OnlineGate`: configured, consent given, switched on,
///    network, allowance left, service not paused). Its answer is shown with the "online" source;
/// 3. the local answer otherwise, and whenever the online assistant fails (network, busy, quota, invalid answer):
///    then a short honest line says so, without any blame.
///
/// The local responder is always available, offline included. What an online answer may do is limited (see
/// `ConversationReply.restrictedForOnline`): talk and propose cards to approve, never open a screen or act.
///
/// The older, narrower path is kept: `online` (any `ConversationResponder`) with `onlineFallbackEnabled`, asked only
/// when the local answer was not sure. It is off unless someone turns it on.
@MainActor
public final class ResponderRouter: ConversationResponder {
    private let local: any ConversationResponder
    private let online: (any ConversationResponder)?
    private let assistant: (any OnlineAssistant)?
    private let gate: OnlineGate?
    private let notice: (@MainActor (SentenceID, ConversationContext) -> String)?

    /// Off by default: the narrow fallback of `online`. Nothing in the app turns it on.
    public var onlineFallbackEnabled = false

    /// The fixed answer for a request outside the domain (`LocalResponder.scopeReply`). Nil: no pre-filter.
    public var refusal: (@MainActor (OutOfScopeKind, ConversationContext) -> ConversationReply)?

    public init(local: any ConversationResponder, online: (any ConversationResponder)? = nil) {
        self.local = local
        self.online = online
        self.assistant = nil
        self.gate = nil
        self.notice = nil
    }

    /// The router of the app: local shortcuts, then the online assistant behind its gate, then local.
    /// `notice` gives the fixed sentence of the bank for a failure (`LocalResponder.text`).
    public init(
        local: any ConversationResponder, assistant: any OnlineAssistant, gate: OnlineGate,
        notice: @escaping @MainActor (SentenceID, ConversationContext) -> String
    ) {
        self.local = local
        self.online = nil
        self.assistant = assistant
        self.gate = gate
        self.notice = notice
    }

    public func respond(to text: String, context: ConversationContext) async -> ConversationReply {
        if let refusal, let kind = ScopePrefilter.check(text) { return refusal(kind, context) }
        let first = await local.respond(to: text, context: context)
        // "Tomorrow" or "the second one" after a question of the online assistant answers that question, not a card.
        // Only an explicit screen or quick action stays on the phone.
        let staysLocal = first.parts.contains { part in
            switch part {
            case .route, .quickAction: return true
            default: return false
            }
        }
        let answersOnline = context.awaitsOnlineAnswer && !staysLocal && gate?.canUseOnline == true
        if first.isLocalShortcut, !answersOnline { return first }

        if let assistant, let gate, !first.parts.isEmpty, gate.canUseOnline {
            switch await assistant.respondOnline(to: text, context: context) {
            case .reply(let reply):
                return reply.restrictedForOnline()
            case .unavailable(let failure):
                return first.withNotice(for: failure, context: context, make: notice)
            }
        }
        guard first.isUncertain, onlineFallbackEnabled, let online else { return first }
        let second = await online.respond(to: text, context: context)
        // An empty online answer keeps the local one (which is always complete).
        guard !second.parts.isEmpty else { return first }
        return second.restrictedForOnline()
    }
}

extension ConversationReply {
    /// The local answer, preceded by one discreet line that says why the online assistant did not answer.
    @MainActor
    fileprivate func withNotice(
        for failure: OnlineFailure, context: ConversationContext,
        make: (@MainActor (SentenceID, ConversationContext) -> String)?
    ) -> ConversationReply {
        guard let make else { return self }
        // A request that was refused as malformed is our own fault, not worth a sentence.
        if failure == .rejected { return self }
        var copy = self
        // The server's own fixed sentence when it paused the assistant (already cleaned), the bank's otherwise.
        var line = make(failure.sentenceID, context)
        if case .paused(let message?, _) = failure { line = message }
        copy.parts.insert(.system(line), at: 0)
        return copy
    }
}
