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

/// Chooses who answers: the local responder always goes first. An online responder, if one exists, is only asked when
/// the local one was not sure AND the fallback is switched on. In this version it is switched off and nothing sets it:
/// no network call exists anywhere in the module.
///
/// What an online responder may do is limited (see `ConversationReply.restrictedForOnline`): talk and propose cards to
/// approve, never open a screen or act. A future online fallback also needs the person's consent, an account, quotas
/// and data minimisation, and must show that the answer comes from online.
@MainActor
public final class ResponderRouter: ConversationResponder {
    private let local: any ConversationResponder
    private let online: (any ConversationResponder)?

    /// Off by default. Nothing in the app turns it on yet.
    public var onlineFallbackEnabled = false

    public init(local: any ConversationResponder, online: (any ConversationResponder)? = nil) {
        self.local = local
        self.online = online
    }

    public func respond(to text: String, context: ConversationContext) async -> ConversationReply {
        let first = await local.respond(to: text, context: context)
        guard first.isUncertain, onlineFallbackEnabled, let online else { return first }
        let second = await online.respond(to: text, context: context)
        // An empty online answer keeps the local one (which is always complete).
        guard !second.parts.isEmpty else { return first }
        return second.restrictedForOnline()
    }
}
