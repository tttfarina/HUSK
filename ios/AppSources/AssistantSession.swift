import Foundation
import Observation
import CompletionCore
import IntentCore
import OnboardingCore
import ProfileCore
import ShoppingCore
import TaskCore
import CaptureCore
import AdaptationCore
import PlannerCore

/// What the assistant screen shows for the current visit, after the saved history.
struct AssistantItem: Identifiable {
    enum Content {
        case request(String)
        case line(key: String, argument: String?)
        case proposal(Proposal)
        case clarification(Clarification)
        case notUnderstood(NotUnderstood)
        case honesty
        /// A fixed sentence of the adaptation bank (nothing to move, ...).
        case adaptationLine(id: String)
        /// A closed question of a quick action ("how much time is left?").
        case quickQuestion(QuickActionFlow)
        /// A reorganisation proposed by a quick action or by the gauge, with its before / after.
        case reorganization(ReorganizationProposal)
    }

    let id = UUID()
    let content: Content
}

/// The assistant as the app sees it: the engine, the local suggestions, the light history. Everything is local:
/// no network, no AI. Built once in `AppStorage`.
@MainActor
@Observable
final class AssistantSession {
    private static let historyKey = "assistant.history"

    private(set) var name: String?
    /// How the person chose to see the assistant (avatar and tone). Kept in the profile; the root view keeps it up to date.
    private(set) var look: AssistantLook
    private(set) var items: [AssistantItem] = []
    /// What was kept from earlier visits (light, erasable).
    private(set) var previous: [ConversationLog.Entry]
    private(set) var changeCount = 0
    let bank: IntentBank
    /// Called when a request opens an existing screen. Set by the root view.
    @ObservationIgnored var onRoute: ((AssistantRoute) -> Void)?
    /// Called after something was written, so lists reload.
    @ObservationIgnored var onDataChanged: (() -> Void)?
    /// Called after the person approved at least one card (counts as a planning action for the growth counter).
    @ObservationIgnored var onApproved: (() -> Void)?

    @ObservationIgnored private let engine: AssistantEngine
    @ObservationIgnored private let taskStore: TaskStore
    @ObservationIgnored private let adaptation: AdaptationServices?
    /// The quick action waiting for an answer, if any.
    @ObservationIgnored private var quickFlow: QuickActionFlow?
    /// The hours of the profile, used to know how much time is left in the day. Set by the root view.
    @ObservationIgnored var timeline: TimelineRange = .default
    @ObservationIgnored private let goalMatcher: (any GoalMatching)?
    @ObservationIgnored private var suggester: CommandSuggester
    @ObservationIgnored private var log: ConversationLog
    @ObservationIgnored private let defaults: UserDefaults

    /// Nil when the bank cannot be read: the app then keeps working without the assistant commands.
    init?(
        name: String?, look: AssistantLook = .default, taskStore: TaskStore, shoppingStore: ShoppingStore, noteStore: NoteStore,
        adaptation: AdaptationServices? = nil, defaults: UserDefaults = .standard
    ) {
        guard let bank = try? IntentBank.loadBundled() else { return nil }
        let matcher = Self.makeGoalMatcher()
        self.bank = bank
        self.name = AssistantName.clean(name)
        self.look = look
        self.goalMatcher = matcher
        self.defaults = defaults
        let saved = ConversationLog.decode(defaults.data(forKey: Self.historyKey))
        self.log = saved
        self.previous = saved.entries
        self.engine = AssistantEngine(
            resolver: IntentResolver(bank: bank, goalMatcher: matcher, assistantName: AssistantName.clean(name)),
            taskStore: taskStore, shoppingStore: shoppingStore, noteStore: noteStore)
        self.suggester = Self.makeSuggester(bank: bank)
        self.taskStore = taskStore
        self.adaptation = adaptation
        // The planner never uses more than 80 % of the time available in a day.
        self.engine.planDayBudget = { [weak self] day in self?.planningBudget(for: day) }
    }

    private static func makeGoalMatcher() -> (any GoalMatching)? {
        guard let banks = try? CompletionBankLoader.loadBundled() else { return nil }
        return CompletionGoalMatcher(engine: CompletionEngine(bank: banks.completions))
    }

    private static func makeSuggester(bank: IntentBank) -> CommandSuggester {
        CommandSuggester(bank: bank, language: AppLanguage.current)
    }

    // MARK: Name

    /// The name shown in texts ("Assistant" when none was chosen).
    var displayName: String { AssistantName.display(name) }

    func updateName(_ stored: String?) {
        let clean = AssistantName.clean(stored)
        guard clean != name else { return }
        name = clean
        engine.resolver = IntentResolver(bank: bank, goalMatcher: goalMatcher, assistantName: clean)
    }

    /// Applies a new look everywhere the avatar is shown (they all read `look`).
    func updateLook(_ newValue: AssistantLook) {
        guard newValue != look else { return }
        look = newValue
    }

    // MARK: Command bar

    func suggestions(for typed: String) -> [String] { suggester.suggestions(for: typed) }

    func chips(unclassifiedTasks: Int, inboxNotes: Int) -> [IntentChip] {
        let hour = Calendar.current.component(.hour, from: Date())
        return StarterChips.chips(
            for: ChipContext(hour: hour, unclassifiedTaskCount: unclassifiedTasks, inboxNoteCount: inboxNotes),
            bank: bank)
    }

    var honestyText: String { AssistantHonesty.text(language: AppLanguage.current) }

    // MARK: Requests

    func submit(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        items.append(AssistantItem(content: .request(trimmed)))
        record(.request, text: trimmed)
        present(engine.handle(trimmed))
    }

    func choose(_ option: ClarificationOption) {
        present(engine.outcome(for: option.choice))
    }

    private func present(_ outcome: AssistantOutcome) {
        switch outcome {
        case .empty:
            break
        case .proposal(let proposal):
            items.append(AssistantItem(content: .proposal(proposal)))
        case .route(let route):
            if case .quickAction(let kind, let minutes) = route {
                startQuickAction(kind, minutes: minutes)
            } else {
                onRoute?(route)
            }
        case .clarification(let clarification):
            items.append(AssistantItem(content: .clarification(clarification)))
        case .notUnderstood(let value):
            items.append(AssistantItem(content: .notUnderstood(value)))
        case .info(let key):
            items.append(AssistantItem(content: .line(key: key, argument: nil)))
        case .aboutAssistant:
            items.append(AssistantItem(content: .honesty))
        }
        changeCount += 1
    }

    /// Tells the screen that a card was edited (cards are observed values of their own).
    func touch() { changeCount += 1 }

    func showHonesty() {
        items.append(AssistantItem(content: .honesty))
        changeCount += 1
    }

    // MARK: Quick actions (tired, short on time, something came up) and the gauge

    /// A fixed sentence of the adaptation bank, in the language of the app.
    func adaptationText(_ id: String, _ values: [String: String] = [:]) -> String {
        adaptation?.text(id, values) ?? ""
    }

    /// The three pills of the command bar and of the assistant screen.
    var quickChips: [IntentChip] { StarterChips.quickChips(bank: bank) }

    private func startQuickAction(_ kind: QuickActionKind, minutes: Int?) {
        guard adaptation != nil else {
            items.append(AssistantItem(content: .line(key: "assistant.info.error", argument: nil)))
            return
        }
        quickFlow = QuickActionFlow(kind: kind, minutes: minutes)
        advanceQuickAction()
    }

    private func advanceQuickAction() {
        guard let flow = quickFlow else { return }
        if let request = flow.request {
            quickFlow = nil
            propose(request, on: Date())
        } else {
            items.append(AssistantItem(content: .quickQuestion(flow)))
        }
    }

    func chooseTimeLeft(_ minutes: Int?) {
        quickFlow?.chooseTimeLeft(minutes)
        advanceQuickAction()
        changeCount += 1
    }

    func chooseDuration(_ minutes: Int) {
        quickFlow?.chooseDuration(minutes)
        advanceQuickAction()
        changeCount += 1
    }

    func chooseStart(_ start: UnexpectedStart) {
        quickFlow?.chooseStart(start)
        advanceQuickAction()
        changeCount += 1
    }

    /// From the gauge of a heavy day: proposes to move one task. Same card as the quick actions.
    func proposeLighten(day: Date) {
        propose(.lighten, on: day)
        changeCount += 1
    }

    /// Builds the reorganisation card. Nothing is written: it waits for "Approve".
    private func propose(_ request: QuickActionRequest, on day: Date) {
        guard let adaptation, let all = try? taskStore.allTasks() else {
            items.append(AssistantItem(content: .line(key: "assistant.info.error", argument: nil)))
            return
        }
        let context = ReorganizationContext(
            now: Date(), calendar: .current, day: day, range: timeline, rules: adaptation.bank.demanding)
        switch ReorganizationPlanner.plan(for: request, tasks: all.map(TaskSnapshot.init), context: context) {
        case .nothing(let id):
            items.append(AssistantItem(content: .adaptationLine(id: id)))
        case .plan(let plan):
            items.append(AssistantItem(content: .reorganization(ReorganizationProposal(plan: plan))))
        }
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

    func clearHistory() {
        log.clear()
        previous = []
        items = []
        defaults.removeObject(forKey: Self.historyKey)
        changeCount += 1
    }

    private func record(_ kind: ConversationLog.Entry.Kind, text: String, argument: String? = nil) {
        log.record(kind, text: text, argument: argument, date: Date())
        if let data = log.encoded() { defaults.set(data, forKey: Self.historyKey) }
    }
}
