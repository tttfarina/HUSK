import Foundation
import Observation
import CompletionCore
import IntentCore
import OnboardingCore
import ProfileCore
import ShoppingCore
import TaskCore
import CaptureCore

/// What the assistant screen shows for the current visit, after the saved history.
struct AssistantItem: Identifiable {
    enum Content {
        case request(String)
        case line(key: String, argument: String?)
        case proposal(Proposal)
        case clarification(Clarification)
        case notUnderstood(NotUnderstood)
        case honesty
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
    private(set) var items: [AssistantItem] = []
    /// What was kept from earlier visits (light, erasable).
    private(set) var previous: [ConversationLog.Entry]
    private(set) var changeCount = 0
    let bank: IntentBank
    /// Called when a request opens an existing screen. Set by the root view.
    @ObservationIgnored var onRoute: ((AssistantRoute) -> Void)?
    /// Called after something was written, so lists reload.
    @ObservationIgnored var onDataChanged: (() -> Void)?

    @ObservationIgnored private let engine: AssistantEngine
    @ObservationIgnored private let goalMatcher: (any GoalMatching)?
    @ObservationIgnored private var suggester: CommandSuggester
    @ObservationIgnored private var log: ConversationLog
    @ObservationIgnored private let defaults: UserDefaults

    /// Nil when the bank cannot be read: the app then keeps working without the assistant commands.
    init?(
        name: String?, taskStore: TaskStore, shoppingStore: ShoppingStore, noteStore: NoteStore,
        defaults: UserDefaults = .standard
    ) {
        guard let bank = try? IntentBank.loadBundled() else { return nil }
        let matcher = Self.makeGoalMatcher()
        self.bank = bank
        self.name = AssistantName.clean(name)
        self.goalMatcher = matcher
        self.defaults = defaults
        let saved = ConversationLog.decode(defaults.data(forKey: Self.historyKey))
        self.log = saved
        self.previous = saved.entries
        self.engine = AssistantEngine(
            resolver: IntentResolver(bank: bank, goalMatcher: matcher, assistantName: AssistantName.clean(name)),
            taskStore: taskStore, shoppingStore: shoppingStore, noteStore: noteStore)
        self.suggester = Self.makeSuggester(bank: bank)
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
            onRoute?(route)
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

    // MARK: Cards

    func approve(_ proposal: Proposal) {
        let result = engine.approve(proposal)
        record(.action, text: "assistant.log.approved", argument: "\(result.applied)")
        onDataChanged?()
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
