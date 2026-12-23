import Foundation
import CaptureCore
import IntentCore
import OnboardingCore
import ProfileCore

/// The assistant's own answers: understands the request with the rules of IntentCore (one request, or several in one
/// sentence), follows up on the last proposal ("put it on tomorrow", "not the second one"), asks short closed
/// questions, and says everything with the fixed sentences of the bank, in the tone chosen by the person.
///
/// Everything is local and deterministic: no network, no AI, no clock. It never writes any data: it builds cards that
/// only the person can approve (through `AssistantEngine.approve`). Typing "yes" never approves a card.
@MainActor
public final class LocalResponder: ConversationResponder {
    /// Cards offered as answers of a "which card?" question (the others are reached with the pencil).
    public static let maxChoiceCards = 6

    private let engine: AssistantEngine
    private let bank: ConversationBank
    private let guidedBank: GuidedBank?

    public init(engine: AssistantEngine, bank: ConversationBank) {
        self.engine = engine
        self.bank = bank
        self.guidedBank = try? GuidedBank.loadBundled()
    }

    public func respond(to text: String, context: ConversationContext) async -> ConversationReply {
        reply(to: text, context: context)
    }

    // MARK: Entry points

    /// The reply to a typed sentence (also used for the suggestions and the examples, which send their sentence).
    public func reply(to text: String, context: ConversationContext) -> ConversationReply {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ConversationReply(parts: []) }
        // An answer to the question just asked about a project comes before anything else.
        if let flow = context.guided, let answered = reply(to: trimmed, in: flow, context: context) { return answered }
        if let parsed = FollowUpParser.parse(
            trimmed, resolver: engine.resolver, hasPending: context.pendingProposal != nil) {
            var result = reply(forParse: parsed, context: context)
            // "Also add bread" is a new request; every other follow-up is about a card the local side knows.
            if case .addMore = parsed {} else { result.isLocalShortcut = true }
            return result
        }
        // A greeting or a thanks: a short sentence, no card, nothing to ask a server.
        if engine.resolver.isCourtesyOnly(trimmed) {
            var result = say(.courtesy, context)
            result.isLocalShortcut = true
            return result
        }
        return request(trimmed, context: context, preferShopping: false)
    }

    /// The answer the person tapped in a closed question ("a task" / "a note").
    public func reply(forChoice choice: ClarificationOption.Choice, context: ConversationContext) -> ConversationReply {
        reply(for: engine.outcome(for: choice), original: "", context: context)
    }

    /// The answer the person tapped in a precision question ("which card?", "which day?").
    public func reply(forFollowUp followUp: FollowUp, context: ConversationContext) -> ConversationReply {
        guard let pending = context.pendingProposal else { return say(.followupNothing, context) }
        switch FollowUpApplier.resolve(followUp.target, in: pending) {
        case .outOfRange:
            return say(.followupOutOfRange, context)
        case .ambiguous:
            return askWhichCard(for: followUp.change, in: pending, context: context)
        case .cards(let ids):
            guard FollowUpApplier.apply(followUp.change, to: ids, in: pending) > 0 else {
                return say(.followupCannot, context)
            }
            // The card comes back under the sentence: the person sees the change where the conversation is.
            return ConversationReply(parts: [.text(doneSentence(for: followUp.change, context)), .proposal(pending)])
        }
    }

    /// The fixed answer to a request outside the domain of the assistant: one sentence of the bank chosen by the kind,
    /// no card, no question, nothing of the request repeated. `isLocalShortcut`: nothing more is asked of anyone.
    /// Distress is answered the same way (a gentle message, not a refusal).
    public func scopeReply(_ kind: OutOfScopeKind, context: ConversationContext) -> ConversationReply {
        ConversationReply(parts: [.text(sentence(kind.sentenceID, context))], isLocalShortcut: true)
    }

    // MARK: Sentences

    /// A fixed sentence of the bank, in the tone and language of the context (for the texts the app itself shows).
    public func text(_ id: SentenceID, context: ConversationContext) -> String {
        sentence(id, context)
    }

    private func sentence(_ id: SentenceID, _ context: ConversationContext, _ values: [String: String] = [:]) -> String {
        bank.sentence(id, tone: context.tone, language: context.language, seed: context.turn, values: values)
    }

    private func say(_ id: SentenceID, _ context: ConversationContext) -> ConversationReply {
        ConversationReply(parts: [.text(sentence(id, context))])
    }

    private func doneSentence(for change: FollowUp.Change, _ context: ConversationContext) -> String {
        switch change {
        case .day(let day):
            return sentence(.followupDoneDay, context, ["day": bank.word(forDay: day, language: context.language)])
        case .minutes(let minutes):
            return sentence(.followupDoneMinutes, context, ["minutes": String(minutes)])
        case .exclude:
            return sentence(.followupDoneExclude, context)
        }
    }

    // MARK: A request

    private func request(_ text: String, context: ConversationContext, preferShopping: Bool) -> ConversationReply {
        if let guided = guidedStart(text, context: context) { return guided }
        if let several = severalTasks(in: text, context: context) { return several }
        var outcome = engine.handle(text)
        // "Also add bread" right after a shopping proposal means the shopping list: no need to ask.
        if preferShopping, case .clarification(let question) = outcome,
           question.questionKey == "assistant.clarify.groceries",
           case .intent(let intent)? = question.options.first?.choice {
            outcome = engine.outcome(for: intent)
        }
        return reply(for: outcome, original: text, context: context)
    }

    /// One sentence with several things to do: one proposal with a card per thing. Nil when the sentence is one
    /// request ("add milk, bread and eggs to the shopping list", "plan my day") or when a piece is not a thing to do.
    private func severalTasks(in text: String, context: ConversationContext) -> ConversationReply? {
        let split = MultiIntentSplitter.split(text)
        guard split.segments.count >= 2 else { return nil }
        let resolver = engine.resolver

        // The whole sentence decides whether it is one request.
        switch resolver.resolve(text) {
        case .notUnderstood:
            break
        case .intent(let intent):
            switch intent.kind {
            case .addTask:
                break
            case .addShopping:
                // A list of known groceries is one shopping request, however many commas it has.
                if resolver.areAllGroceries(intent.parameters.items) { return nil }
            default:
                return nil
            }
        default:
            return nil
        }

        var intents: [ResolvedIntent] = []
        // "I'm wiped out, call Paul and buy bread": how the person feels is not a thing to do.
        for segment in split.segments where !resolver.isCourtesyOnly(segment) && !resolver.isSituation(segment) {
            guard let intent = taskIntent(for: segment) else { return nil }
            intents.append(intent)
        }
        guard intents.count >= 2, case .proposal(let proposal) = engine.outcome(forIntents: intents) else { return nil }

        var parts: [ConversationReply.Part] = [
            .text(sentence(.proposalMulti, context, ["count": String(proposal.cards.count)]))
        ]
        if split.truncated {
            parts.append(.text(sentence(.multiTruncated, context, ["count": String(split.segments.count)])))
        }
        parts.append(.proposal(proposal))
        return ConversationReply(parts: parts)
    }

    /// A piece of a longer sentence as a task or as shopping articles. Nil when it is something else (a screen to open,
    /// a question...): the sentence is then read as a whole.
    private func taskIntent(for segment: String) -> ResolvedIntent? {
        let resolver = engine.resolver
        switch resolver.resolve(segment) {
        case .intent(let intent):
            switch intent.kind {
            case .addTask:
                guard let title = intent.parameters.title, !title.isEmpty else { return nil }
                return intent
            case .addShopping:
                return intent.parameters.items.isEmpty ? nil : intent
            case .createPlan:
                // In a list, a goal-like piece is just one more thing to note; the plan can be made from the task later.
                return resolver.resolveAsTask(segment)
            default:
                return nil
            }
        case .clarification(let question):
            guard question.questionKey == "assistant.clarify.groceries",
                  case .intent(let intent)? = question.options.first?.choice, intent.kind == .addShopping else { return nil }
            return intent
        case .notUnderstood(let value):
            guard value.canBeTask else { return nil }
            if let items = resolver.bareGroceries(segment) {
                return ResolvedIntent(kind: .addShopping, parameters: IntentParameters(items: items))
            }
            return resolver.resolveAsTask(segment)
        default:
            return nil
        }
    }

    // MARK: Preparing a project, question by question

    /// "Organise a party at my place": the first question, in the conversation. Nil when the sentence is not that.
    /// Not a shortcut: the online assistant, when it is available, prepares it better.
    private func guidedStart(_ text: String, context: ConversationContext) -> ConversationReply? {
        guard let guidedBank, MultiIntentSplitter.split(text).segments.count < 3,
              !engine.resolver.isSituation(text),
              let flow = engine.guidedFlow(requestedBy: text, bank: guidedBank, language: context.language) else { return nil }
        return next(in: flow, prefix: flow.opening)
    }

    /// The next question with its answers to tap, or the tasks once everything useful is known.
    private func next(in flow: GuidedFlow, prefix: String? = nil, isShortcut: Bool = false) -> ConversationReply {
        if let question = flow.questionText {
            let replies = flow.suggestions.enumerated().map { index, label in
                QuickReply(id: "guided\(index)", label: .verbatim(label), action: .send(label))
            }
            let text = [prefix, question].compactMap { $0 }.joined(separator: " ")
            var parts: [ConversationReply.Part] = [.text(text)]
            if !replies.isEmpty { parts.append(.quickReplies(replies)) }
            return ConversationReply(parts: parts, isLocalShortcut: isShortcut, guided: flow)
        }
        return ConversationReply(
            parts: [.text(flow.closing), .proposal(engine.proposal(for: flow))], isLocalShortcut: isShortcut)
    }

    /// Nil when the sentence is another request: the project is then left, and the sentence is read as usual.
    private func reply(to text: String, in flow: GuidedFlow, context: ConversationContext) -> ConversationReply? {
        var flow = flow
        switch engine.answer(text, in: &flow) {
        case .advanced:
            return next(in: flow, isShortcut: true)
        case .cancelled:
            return ConversationReply(parts: [.text(flow.cancelledText)], isLocalShortcut: true)
        case .unclear:
            // A vague goal is not a new request: it may just be an answer that was not understood.
            if case .intent(let intent) = engine.resolver.resolve(text), intent.kind != .createPlan { return nil }
            // Asked again once, then the conversation goes on without the answer.
            if flow.hasRetried {
                flow.skip()
                return next(in: flow, isShortcut: true)
            }
            flow.markRetried()
            return next(in: flow, prefix: flow.retryText, isShortcut: true)
        }
    }

    // MARK: What the engine decided

    private func reply(for outcome: AssistantOutcome, original: String, context: ConversationContext) -> ConversationReply {
        switch outcome {
        case .empty:
            return ConversationReply(parts: [])
        case .proposal(let proposal):
            return proposalReply(proposal, context: context, isUncertain: false)
        case .route(let route):
            // Opening a screen or starting a quick action is exact and free locally. A plan for a goal is the one route
            // the online assistant can do better (dated steps), so it is not a shortcut.
            var isPlan = false
            if case .createPlan(let goal, _) = route {
                isPlan = true
                // Preparing something is talked through here, never on another screen.
                if let guidedBank, let flow = engine.guidedFlow(
                    forGoal: goal, text: original, bank: guidedBank, language: context.language) {
                    return next(in: flow, prefix: flow.opening)
                }
            }
            if case .quickAction(let kind, let minutes) = route {
                return ConversationReply(parts: [.quickAction(kind, minutes: minutes)], isLocalShortcut: true)
            }
            return ConversationReply(
                parts: [.text(sentence(.routeOpen, context)), .route(route)], isLocalShortcut: !isPlan)
        case .clarification(let question):
            let replies = question.options.enumerated().map { index, option in
                QuickReply(id: "option\(index)", label: .catalogKey(option.labelKey), action: .choose(option))
            }
            return ask(SentenceID.forClarificationKey(question.questionKey), replies, original: original,
                       context: context, isUncertain: false)
        case .notUnderstood(let value):
            let replies = value.options.enumerated().map { index, option in
                QuickReply(id: "option\(index)", label: .catalogKey(option.labelKey), action: .choose(option))
            }
            return ask(.notUnderstood, replies, original: original, context: context, isUncertain: true)
        case .info(let key):
            return say(SentenceID.forInfoKey(key), context)
        case .aboutAssistant:
            // The honest answer is fixed and never varied by tone.
            return ConversationReply(parts: [.text(AssistantHonesty.text(language: context.language))], isLocalShortcut: true)
        }
    }

    private func proposalReply(_ proposal: Proposal, context: ConversationContext, isUncertain: Bool) -> ConversationReply {
        let id = SentenceID.forProposalIntro(proposal.introKey)
        let text = sentence(id, context, ["count": String(proposal.cards.count)])
        return ConversationReply(parts: [.text(text), .proposal(proposal)], isUncertain: isUncertain)
    }

    // MARK: Closed questions (never more than three in a row)

    private func ask(
        _ id: SentenceID, _ replies: [QuickReply], original: String, context: ConversationContext, isUncertain: Bool
    ) -> ConversationReply {
        guard context.canAskPrecision, !replies.isEmpty else {
            return giveUp(original: original, context: context, isUncertain: isUncertain)
        }
        return ConversationReply(
            parts: [.text(sentence(id, context)), .quickReplies(replies)],
            isUncertain: isUncertain, asksPrecision: true)
    }

    /// After three questions in a row, no new question: the sentence is offered as a note (a card to approve), or the
    /// person is pointed to the card.
    private func giveUp(original: String, context: ConversationContext, isUncertain: Bool) -> ConversationReply {
        if NoteText.isSavable(original), case .proposal(let proposal) = engine.outcome(for: .note(original)) {
            return proposalReply(proposal, context: context, isUncertain: isUncertain)
        }
        return ConversationReply(parts: [.text(sentence(.precisionGiveUp, context))], isUncertain: isUncertain)
    }

    private func askWhichCard(
        for change: FollowUp.Change, in proposal: Proposal, context: ConversationContext
    ) -> ConversationReply {
        guard context.canAskPrecision else { return say(.precisionGiveUp, context) }
        var replies = proposal.cards.prefix(Self.maxChoiceCards).enumerated().map { index, card in
            QuickReply(
                id: "card\(index)", label: .verbatim(Self.shortTitle(card)),
                action: .followUp(FollowUp(change: change, target: .card(card.id))))
        }
        if change != .exclude {
            replies.append(QuickReply(
                id: "all", label: .catalogKey("chat.reply.all"),
                action: .followUp(FollowUp(change: change, target: .all))))
        }
        return ConversationReply(
            parts: [.text(sentence(.precisionWhichCard, context)), .quickReplies(replies)], asksPrecision: true)
    }

    private func askDay(for target: CardTarget, context: ConversationContext) -> ConversationReply {
        guard let pending = context.pendingProposal else { return say(.followupNothing, context) }
        guard case .cards(let ids) = FollowUpApplier.resolve(target, in: pending) else {
            return say(.followupOutOfRange, context)
        }
        guard context.canAskPrecision else { return say(.precisionGiveUp, context) }
        let scope: CardTarget = ids.count == 1 ? .card(ids[0]) : target
        let days: [(key: String, day: DayReference)] = [
            ("assistant.day.today", .today), ("assistant.day.tomorrow", .tomorrow),
            ("assistant.day.dayAfterTomorrow", .dayAfterTomorrow)
        ]
        let replies = days.enumerated().map { index, entry in
            QuickReply(
                id: "day\(index)", label: .catalogKey(entry.key),
                action: .followUp(FollowUp(change: .day(entry.day), target: scope)))
        }
        return ConversationReply(
            parts: [.text(sentence(.precisionWhichDay, context)), .quickReplies(replies)], asksPrecision: true)
    }

    private static func shortTitle(_ card: ActionCard) -> String {
        let title = card.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { return "…" }
        return title.count > 32 ? String(title.prefix(31)) + "…" : title
    }

    // MARK: Follow-ups

    private func reply(forParse parse: FollowUpParse, context: ConversationContext) -> ConversationReply {
        switch parse {
        case .addMore(let rest):
            return request(rest, context: context, preferShopping: context.lastWasShopping)
        case .approvalHint:
            return say(.followupUseButton, context)
        case .cancelProposal:
            guard let pending = context.pendingProposal else { return say(.followupNothing, context) }
            engine.cancel(pending)
            return say(.followupCancelled, context)
        case .askDay(let target):
            return askDay(for: target, context: context)
        case .change(let followUp):
            return reply(forFollowUp: followUp, context: context)
        }
    }
}
