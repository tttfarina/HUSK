import Foundation
import Observation
import CompletionCore
import ConversationCore
import IntentCore
import OnboardingCore
import ProfileCore
import ShoppingCore
import TaskCore
import CaptureCore
import AdaptationCore
import PlannerCore

/// The assistant as the app sees it: the conversation (messages, memory of the last proposal), the local responder
/// behind a router, the light history. The local side needs no network. The online assistant (`OnlineServices`) is
/// only asked after the person's consent, when the network and the allowance allow it, and never writes anything:
/// its proposals are cards to approve like the local ones. Built once in `AppStorage`.
///
/// What the person sees is `thread`: their sentences on the right, the assistant's sentences and cards on the left.
/// An answer shows a short "typing" moment, then its words one after the other (at most about 0.6 s in all); with
/// "Reduce motion" or the app setting it shows at once (`animatesReplies`).
@MainActor
@Observable
final class AssistantSession {
    private static let historyKey = "assistant.history"

    private(set) var name: String?
    /// How the person chose to see the assistant (avatar and tone). Kept in the profile; the root view keeps it up to date.
    private(set) var look: AssistantLook
    /// The messages of the conversation, in order.
    private(set) var thread = ConversationThread()
    /// The assistant is "typing": the indicator is shown.
    private(set) var isTyping = false
    /// Messages whose words are appearing right now.
    private(set) var animatedIDs: Set<UUID> = []
    /// Sentences that came from the online assistant (a discreet "online" mark is shown on them).
    private(set) var onlineIDs: Set<UUID> = []
    /// The online assistant: consent, switch, status. Nil only in previews and tests.
    let online: OnlineServices?
    /// What was kept from earlier visits (light, erasable).
    private(set) var previous: [ConversationLog.Entry]
    private(set) var changeCount = 0
    /// Counts the sentences sent (triggers the light haptic).
    private(set) var sentCount = 0
    let bank: IntentBank
    /// Words appear one by one. The screen sets it to false with "Reduce motion" or when the person asked for instant replies.
    @ObservationIgnored var animatesReplies = true
    /// Called when a request opens an existing screen. Set by the root view.
    @ObservationIgnored var onRoute: ((AssistantRoute) -> Void)?
    /// Called after something was written, so lists reload.
    @ObservationIgnored var onDataChanged: (() -> Void)?
    /// Called after the person approved at least one card (counts as a planning action for the growth counter).
    @ObservationIgnored var onApproved: (() -> Void)?

    @ObservationIgnored private let engine: AssistantEngine
    @ObservationIgnored private let local: LocalResponder
    @ObservationIgnored private var router: ResponderRouter
    @ObservationIgnored private var context: ConversationContext
    @ObservationIgnored private let taskStore: TaskStore
    @ObservationIgnored private let adaptation: AdaptationServices?
    /// The quick action waiting for an answer, if any.
    @ObservationIgnored private var quickFlow: QuickActionFlow?
    /// The reorganisations shown in the thread, by the id of their proposal (for the before / after).
    @ObservationIgnored private var reorganizations: [UUID: ReorganizationProposal] = [:]
    /// The hours of the profile, used to know how much time is left in the day. Set by the root view.
    @ObservationIgnored var timeline: TimelineRange = .default
    /// Names that must never be sent (the person's own name). Set by the root view.
    @ObservationIgnored var personalNames: [String] = []
    @ObservationIgnored private let goalMatcher: (any GoalMatching)?
    @ObservationIgnored private var suggester: CommandSuggester
    @ObservationIgnored private var log: ConversationLog
    @ObservationIgnored private let defaults: UserDefaults
    /// The answers are shown one after the other: each waits for the previous one.
    @ObservationIgnored private var presentation: Task<Void, Never>?

    /// Nil when a bank cannot be read: the app then keeps working without the assistant commands.
    init?(
        name: String?, look: AssistantLook = .default, taskStore: TaskStore, shoppingStore: ShoppingStore, noteStore: NoteStore,
        adaptation: AdaptationServices? = nil, online: OnlineServices? = nil, defaults: UserDefaults = .standard
    ) {
        guard let bank = try? IntentBank.loadBundled(), let sentences = try? ConversationBank.loadBundled() else {
            return nil
        }
        let matcher = Self.makeGoalMatcher()
        self.bank = bank
        self.name = AssistantName.clean(name)
        self.look = look
        self.goalMatcher = matcher
        self.defaults = defaults
        let saved = ConversationLog.decode(defaults.data(forKey: Self.historyKey))
        self.log = saved
        self.previous = saved.entries
        let engine = AssistantEngine(
            resolver: IntentResolver(bank: bank, goalMatcher: matcher, assistantName: AssistantName.clean(name)),
            taskStore: taskStore, shoppingStore: shoppingStore, noteStore: noteStore)
        self.engine = engine
        let local = LocalResponder(engine: engine, bank: sentences)
        self.local = local
        self.router = ResponderRouter(local: local)
        self.context = ConversationContext(language: AppLanguage.current, tone: look.tone)
        self.suggester = Self.makeSuggester(bank: bank)
        self.taskStore = taskStore
        self.adaptation = adaptation
        self.online = online
        // The planner never uses more than 80 % of the time available in a day.
        self.engine.planDayBudget = { [weak self] day in self?.planningBudget(for: day) }
        // A request obviously outside the domain (a poem, code, a general question...) gets a fixed refusal on the phone.
        self.router.refusal = { [local] kind, context in local.scopeReply(kind, context: context) }
        configureOnline()
    }

    /// Puts the online assistant behind the router (local shortcuts first, then online, then local). Without an
    /// API (not configured) the router stays local only.
    private func configureOnline() {
        guard let online, let api = online.api else { return }
        let remote = RemoteResponder(
            api: api, consent: online.consent, gate: online.gate, engine: engine,
            items: { [weak self] in self?.onlineItems() ?? [] },
            history: { [weak self] in self?.onlineHistory() ?? [] },
            protectedNames: { [weak self] in self?.personalNames ?? [] },
            fixedRefusal: { [local] kind, context in local.scopeReply(kind, context: context) })
        router = ResponderRouter(
            local: local, assistant: remote, gate: online.gate,
            notice: { [local] id, context in local.text(id, context: context) })
        router.refusal = { [local] kind, context in local.scopeReply(kind, context: context) }
    }

    /// The tasks the request may carry (the builder keeps the five most useful and drops anything personal).
    private func onlineItems() -> [OnlineItemSource] {
        guard let tasks = try? taskStore.allTasks() else { return [] }
        return tasks.map {
            OnlineItemSource(
                id: $0.id, title: $0.title, plannedDate: $0.plannedDate, startMinute: $0.startMinuteOfDay,
                minutes: $0.estimatedMinutes, isDone: $0.state == .done)
        }
    }

    /// The earlier sentences of the conversation (the person's and the assistant's, not the discreet lines).
    private func onlineHistory() -> [OnlineHistoryTurn] {
        thread.messages.compactMap { message in
            switch message.content {
            case .user(let text): return OnlineHistoryTurn(role: .user, text: text)
            case .assistantText(let text): return OnlineHistoryTurn(role: .assistant, text: text)
            case .proposal, .quickReplies, .system: return nil
            }
        }
    }

    private static func makeGoalMatcher() -> (any GoalMatching)? {
        guard let banks = try? CompletionBankLoader.loadBundled() else { return nil }
        return CompletionGoalMatcher(engine: CompletionEngine(bank: banks.completions))
    }

    private static func makeSuggester(bank: IntentBank) -> CommandSuggester {
        CommandSuggester(bank: bank, language: AppLanguage.current)
    }

    // MARK: Name and look

    /// The name shown in texts ("Assistant" when none was chosen).
    var displayName: String { AssistantName.display(name) }

    func updateName(_ stored: String?) {
        let clean = AssistantName.clean(stored)
        guard clean != name else { return }
        name = clean
        engine.resolver = IntentResolver(bank: bank, goalMatcher: goalMatcher, assistantName: clean)
    }

    /// Applies a new look everywhere the avatar is shown (they all read `look`). The tone of the sentences follows.
    func updateLook(_ newValue: AssistantLook) {
        guard newValue != look else { return }
        look = newValue
        context.tone = newValue.tone
    }

    // MARK: Command bar and suggestions

    func suggestions(for typed: String) -> [String] { suggester.suggestions(for: typed) }

    func chips(unclassifiedTasks: Int, inboxNotes: Int) -> [IntentChip] {
        let hour = Calendar.current.component(.hour, from: Date())
        return StarterChips.chips(
            for: ChipContext(hour: hour, unclassifiedTaskCount: unclassifiedTasks, inboxNoteCount: inboxNotes),
            bank: bank)
    }

    /// The three pills "Tired", "Short on time", "Something came up".
    var quickChips: [IntentChip] { StarterChips.quickChips(bank: bank) }

    /// A few sentences to try, shown in the empty conversation: several things at once, then simple requests.
    func exampleSentences() -> [String] {
        let language = AppLanguage.current
        var result = [L10n.string("chat.example.multi")]
        for kind in [IntentKind.addShopping, .addTask, .planDay] {
            if let example = bank.examples.first(where: { $0.kind == kind }) { result.append(example.text[language]) }
        }
        return result
    }

    var honestyText: String { AssistantHonesty.text(language: AppLanguage.current) }

    // MARK: Sending

    /// What the person typed (or tapped as a suggestion): shown on the right, answered on the left.
    func submit(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let shown = String(trimmed.prefix(MultiIntentSplitter.maxInputLength))
        thread.append(.user(shown), date: Date())
        record(.request, text: shown)
        sentCount += 1
        changeCount += 1
        answer { [self] in
            refreshContext()
            // The online answer takes a moment: the typing indicator is shown while waiting for it.
            let waitsOnline = online?.gate.canUseOnline ?? false
            if waitsOnline {
                isTyping = true
                changeCount += 1
            }
            let reply = await router.respond(to: shown, context: context)
            if waitsOnline { isTyping = false }
            await show(reply)
        }
    }

    /// Someone tapped one of the closed answers under the last message. The answer is shown as a sentence of theirs.
    func choose(_ reply: QuickReply) {
        switch reply.action {
        case .send(let text):
            submit(text)
        case .choose(let option):
            echo(reply)
            answer { [self] in
                refreshContext()
                await show(local.reply(forChoice: option.choice, context: context))
            }
        case .followUp(let followUp):
            echo(reply)
            answer { [self] in
                refreshContext()
                await show(local.reply(forFollowUp: followUp, context: context))
            }
        case .timeLeft(let minutes):
            echo(reply)
            answer { [self] in
                quickFlow?.chooseTimeLeft(minutes)
                await show(ConversationReply(parts: advanceQuickAction()))
            }
        case .duration(let minutes):
            echo(reply)
            answer { [self] in
                quickFlow?.chooseDuration(minutes)
                await show(ConversationReply(parts: advanceQuickAction()))
            }
        case .start(let start):
            echo(reply)
            answer { [self] in
                quickFlow?.chooseStart(start)
                await show(ConversationReply(parts: advanceQuickAction()))
            }
        }
    }

    /// The text of an answer, as shown in the conversation.
    func label(of reply: QuickReply) -> String {
        switch reply.label {
        case .verbatim(let text): return text
        case .catalogKey(let key): return L10n.string(key)
        }
    }

    private func echo(_ reply: QuickReply) {
        thread.append(.user(label(of: reply)), date: Date())
        sentCount += 1
        changeCount += 1
    }

    private func refreshContext() {
        context.language = AppLanguage.current
        context.tone = look.tone
    }

    /// Tells the screen that a card was edited (cards are observed values of their own).
    func touch() { changeCount += 1 }

    func showHonesty() {
        let text = honestyText
        answer { [self] in await show(ConversationReply(parts: [.text(text)])) }
    }

    // MARK: Showing a reply

    /// Runs the work after the previous answer is finished, so the answers keep their order.
    private func answer(_ work: @escaping @MainActor () async -> Void) {
        let before = presentation
        presentation = Task { @MainActor in
            await before?.value
            guard !Task.isCancelled else { return }
            await work()
        }
    }

    private func show(_ reply: ConversationReply) async {
        context.record(reply)
        // A screen to open is opened at once: it needs no typing moment.
        for part in reply.parts {
            if case .route(let route) = part { onRoute?(route) }
        }
        var parts = reply.parts
        var index = 0
        var isFirstText = true
        while index < parts.count {
            guard !Task.isCancelled else {
                isTyping = false
                return
            }
            let part = parts[index]
            index += 1
            switch part {
            case .text(let text):
                let id = await showText(text, animated: isFirstText && animatesReplies, skipsTyping: reply.source == .online)
                if reply.source == .online, let id { onlineIDs.insert(id) }
                isFirstText = false
            case .proposal(let proposal):
                thread.append(.proposal(proposal), date: Date())
            case .quickReplies(let replies):
                thread.append(.quickReplies(replies), date: Date())
            case .system(let text):
                thread.append(.system(text), date: Date())
            case .route:
                break
            case .quickAction(let kind, let minutes):
                parts.insert(contentsOf: startQuickAction(kind, minutes: minutes), at: index)
            }
            changeCount += 1
        }
    }

    /// The typing indicator, then the words one by one. The whole thing never lasts more than `TextReveal.maxTotalSeconds`.
    /// Returns the id of the message, or nil when the answer was cancelled meanwhile.
    @discardableResult
    private func showText(_ text: String, animated: Bool, skipsTyping: Bool = false) async -> UUID? {
        let plan = TextReveal.plan(for: text, animated: animated)
        if plan.typingDelay > 0, !skipsTyping {
            isTyping = true
            changeCount += 1
            try? await Task.sleep(for: .seconds(plan.typingDelay))
            isTyping = false
            guard !Task.isCancelled else { return nil }
        }
        let id = thread.append(.assistantText(text), date: Date())
        changeCount += 1
        if plan.revealDuration > 0 {
            animatedIDs.insert(id)
            try? await Task.sleep(for: .seconds(plan.revealDuration))
            animatedIDs.remove(id)
        }
        return id
    }

    // MARK: Quick actions (tired, short on time, something came up) and the gauge

    /// A fixed sentence of the adaptation bank, in the language of the app.
    func adaptationText(_ id: String, _ values: [String: String] = [:]) -> String {
        adaptation?.text(id, values) ?? ""
    }

    private func errorText() -> String {
        local.text(.infoError, context: context)
    }

    private func startQuickAction(_ kind: QuickActionKind, minutes: Int?) -> [ConversationReply.Part] {
        guard adaptation != nil else { return [.text(errorText())] }
        quickFlow = QuickActionFlow(kind: kind, minutes: minutes)
        return advanceQuickAction()
    }

    /// The next closed question of the quick action, or the reorganisation card once everything is known.
    private func advanceQuickAction() -> [ConversationReply.Part] {
        guard let flow = quickFlow else { return [] }
        if let request = flow.request {
            quickFlow = nil
            return propose(request, on: Date())
        }
        var parts: [ConversationReply.Part] = []
        if let id = flow.questionMessageID { parts.append(.text(adaptationText(id))) }
        let replies = quickReplies(for: flow)
        if !replies.isEmpty { parts.append(.quickReplies(replies)) }
        return parts
    }

    /// The closed answers of a quick action: never free text.
    private func quickReplies(for flow: QuickActionFlow) -> [QuickReply] {
        switch flow.step {
        case .askTimeLeft:
            return QuickActionFlow.timeLeftChoices.enumerated().map { index, choice in
                QuickReply(
                    id: "time\(index)", label: .catalogKey(QuickActionFlow.durationLabelKey(choice)),
                    action: .timeLeft(choice))
            }
        case .askDuration:
            return QuickActionFlow.unexpectedDurations.enumerated().map { index, minutes in
                QuickReply(
                    id: "duration\(index)", label: .catalogKey(QuickActionFlow.durationLabelKey(minutes)),
                    action: .duration(minutes))
            }
        case .askStart:
            return UnexpectedStart.allCases.enumerated().map { index, start in
                QuickReply(
                    id: "start\(index)", label: .catalogKey(QuickActionFlow.startLabelKey(start)),
                    action: .start(start))
            }
        case .ready:
            return []
        }
    }

    /// From the gauge of a heavy day: proposes to move one task. Same card as the quick actions.
    func proposeLighten(day: Date) {
        answer { [self] in await show(ConversationReply(parts: propose(.lighten, on: day))) }
    }

    /// Builds the reorganisation card. Nothing is written: it waits for "Approve".
    private func propose(_ request: QuickActionRequest, on day: Date) -> [ConversationReply.Part] {
        guard let adaptation, let all = try? taskStore.allTasks() else { return [.text(errorText())] }
        let reorganizationContext = ReorganizationContext(
            now: Date(), calendar: .current, day: day, range: timeline, rules: adaptation.bank.demanding)
        switch ReorganizationPlanner.plan(for: request, tasks: all.map(TaskSnapshot.init), context: reorganizationContext) {
        case .nothing(let id):
            return [.text(adaptationText(id))]
        case .plan(let plan):
            let item = ReorganizationProposal(plan: plan)
            reorganizations[item.proposal.id] = item
            return [.text(adaptationText(item.plan.introMessageID)), .proposal(item.proposal)]
        }
    }

    /// The before / after of a reorganisation card, nil for any other proposal.
    func reorganization(for proposal: Proposal) -> ReorganizationProposal? {
        reorganizations[proposal.id]
    }

    /// Minutes the planner may still add to `day` (80 % of the available time, minus what is planned). Nil when the
    /// adaptation is not available.
    private func planningBudget(for day: Date) -> Int? {
        guard adaptation != nil, let all = try? taskStore.allTasks() else { return nil }
        return DayLoadGauge.remainingBudget(
            tasks: all.map(TaskSnapshot.init), on: day, now: Date(), calendar: .current, range: timeline)
    }

    // MARK: Cards

    func approve(_ proposal: Proposal) {
        let result = engine.approve(proposal)
        record(.action, text: "assistant.log.approved", argument: "\(result.applied)")
        onDataChanged?()
        if result.applied > 0 { onApproved?() }
        changeCount += 1
    }

    /// Cards waiting in the conversation, and how many actions "Approve all" would do.
    var pendingProposalCount: Int { thread.pendingProposals.filter { $0.approveCount > 0 }.count }
    var pendingApprovalCount: Int { thread.pendingProposals.reduce(0) { $0 + $1.approveCount } }

    /// "Approve all": approves every proposal waiting in the conversation (the person sees the number first).
    func approveAll() {
        let waiting = thread.pendingProposals.filter { $0.approveCount > 0 }
        guard !waiting.isEmpty else { return }
        var applied = 0
        for proposal in waiting { applied += engine.approve(proposal).applied }
        record(.action, text: "assistant.log.approved", argument: "\(applied)")
        onDataChanged?()
        if applied > 0 { onApproved?() }
        changeCount += 1
    }

    func cancel(_ proposal: Proposal) {
        engine.cancel(proposal)
        record(.action, text: "assistant.log.cancelled")
        changeCount += 1
    }

    func canUndo(_ proposal: Proposal) -> Bool { engine.canUndo(proposal) }

    func undoLast() {
        if engine.undoLast() {
            record(.action, text: "assistant.log.undone")
            onDataChanged?()
        }
        changeCount += 1
    }

    // MARK: History

    /// Forgets the conversation, what the assistant remembered of it and the saved history.
    func clearHistory() {
        presentation?.cancel()
        presentation = nil
        isTyping = false
        animatedIDs = []
        onlineIDs = []
        thread.clear()
        context.reset()
        quickFlow = nil
        reorganizations = [:]
        log.clear()
        previous = []
        defaults.removeObject(forKey: Self.historyKey)
        changeCount += 1
    }

    private func record(_ kind: ConversationLog.Entry.Kind, text: String, argument: String? = nil) {
        log.record(kind, text: text, argument: argument, date: Date())
        if let data = log.encoded() { defaults.set(data, forKey: Self.historyKey) }
    }
}
