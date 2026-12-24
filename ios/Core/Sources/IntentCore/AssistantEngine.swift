import Foundation
import CaptureCore
import TaskCore
import ShoppingCore
import PrioritizationCore
import OnboardingCore

/// Understands a request, builds cards, applies them once approved, and undoes the last approved action.
///
/// Rules (see docs/specs/assistant-interface.md): the assistant always proposes first. Nothing is written before
/// `approve`; `cancel` touches no store at all; after `approve`, `undoLast` puts things back. Every write goes
/// through the existing stores (TaskStore, ShoppingStore, NoteStore), so their validation rules apply.
/// No network, no AI, no clock of its own (`now` is injected).
@MainActor
public final class AssistantEngine {
    public static let maxPlanDayCards = 5
    public static let maxPostponeCards = 10
    /// Cards of a proposal that comes from one sentence with several requests.
    public static let maxMultiCards = 20
    static let journalCapacity = 10

    public var resolver: IntentResolver

    /// Minutes that can still be added to a day without filling it (the planner never uses more than 80 % of the
    /// available time, see AdaptationCore). Receives the target day; nil = no limit. Set by the app.
    public var planDayBudget: ((Date) -> Int?)?

    private let taskStore: TaskStore
    private let shoppingStore: ShoppingStore
    private let noteStore: NoteStore
    private let now: () -> Date
    private let calendar: Calendar
    private let makeID: () -> UUID

    /// What is needed to put one write back.
    private enum UndoStep {
        case deleteTask(UUID)
        case removeShoppingItems(added: [UUID], revived: [UUID])
        case deleteNote(UUID)
        case restorePlannedDate(taskID: UUID, previous: Date?)
        case restoreSchedule(taskID: UUID, date: Date?, startMinute: Int?, minutes: Int)
        case removeSteps(taskID: UUID, ids: [UUID])
    }

    private struct Batch {
        let token: UUID
        let proposal: Proposal
        let steps: [UndoStep]
    }

    private var journal: [Batch] = []

    public init(
        resolver: IntentResolver,
        taskStore: TaskStore,
        shoppingStore: ShoppingStore,
        noteStore: NoteStore,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current,
        makeID: @escaping () -> UUID = UUID.init
    ) {
        self.resolver = resolver
        self.taskStore = taskStore
        self.shoppingStore = shoppingStore
        self.noteStore = noteStore
        self.now = now
        self.calendar = calendar
        self.makeID = makeID
    }

    // MARK: Guided conversations

    /// The conversation that prepares what the sentence asks to organise, or nil (see `GuidedFlow`).
    public func guidedFlow(requestedBy text: String, bank: GuidedBank, language: OnboardingLanguage) -> GuidedFlow? {
        GuidedFlow.requested(by: text, bank: bank, language: language, now: now(), calendar: calendar)
    }

    public func guidedFlow(
        forGoal goal: String?, text: String, bank: GuidedBank, language: OnboardingLanguage
    ) -> GuidedFlow? {
        GuidedFlow.forGoal(goal, text: text, bank: bank, language: language, now: now(), calendar: calendar)
    }

    public func answer(_ text: String, in flow: inout GuidedFlow) -> GuidedFlow.Step {
        flow.answer(text, now: now(), calendar: calendar)
    }

    /// The tasks that follow from the answers, as cards to approve.
    public func proposal(for flow: GuidedFlow) -> Proposal {
        proposal("assistant.proposal.addTask", flow.cards(now: now(), calendar: calendar, makeID: makeID))
    }

    // MARK: Understanding

    public func handle(_ text: String) -> AssistantOutcome {
        switch resolver.resolve(text) {
        case .empty: return .empty
        case .aboutAssistant: return .aboutAssistant
        case .clarification(let question): return .clarification(question)
        case .notUnderstood(let value): return .notUnderstood(value)
        case .intent(let intent): return outcome(for: intent)
        }
    }

    /// The answer the person picked in a closed question.
    public func outcome(for choice: ClarificationOption.Choice) -> AssistantOutcome {
        switch choice {
        case .intent(let intent):
            return outcome(for: intent)
        case .task(let text):
            let title = TaskValidation.collapsingWhitespace(text)
            return .proposal(proposal("assistant.proposal.addTask", [card(.createTask, title: title)]))
        case .note(let text):
            return .proposal(proposal("assistant.proposal.note", [card(.createNote, title: text)]))
        }
    }

    public func outcome(for intent: ResolvedIntent) -> AssistantOutcome {
        let p = intent.parameters
        switch intent.kind {
        case .addTask:
            let c = card(.createTask, title: p.title ?? "", minutes: p.minutes, day: p.day)
            return .proposal(proposal("assistant.proposal.addTask", [c]))
        case .addShopping:
            var cards = p.items.map { card(.addShoppingItem, title: $0.name, quantity: $0.quantity) }
            // Nothing read: one empty card the person can fill in.
            if cards.isEmpty { cards = [card(.addShoppingItem, title: "")] }
            return .proposal(proposal("assistant.proposal.addShopping", cards))
        case .brainDump: return .route(.brainDump)
        case .prioritize: return .route(.prioritize)
        case .createPlan: return .route(.createPlan(goal: p.title, planFamilyID: p.planFamilyID))
        case .startTimer: return .route(.timer(minutes: p.minutes))
        case .findNote: return .route(.findNote(query: p.query))
        case .openArchives: return .route(.archives)
        case .feelTired, .shortOnTime, .unexpected:
            return .route(.quickAction(QuickActionKind(intent.kind), minutes: p.minutes))
        case .planDay: return planDay(day: p.day ?? .today)
        case .postponeUnfinished: return postpone(to: p.day ?? .tomorrow)
        }
    }

    /// Several requests of one sentence ("buy milk, call Paul tomorrow"): one proposal with a card per thing, in the
    /// order said. Only `addTask` and `addShopping` intentions are read; nothing is written before `approve`.
    public func outcome(forIntents intents: [ResolvedIntent]) -> AssistantOutcome {
        var cards: [ActionCard] = []
        for intent in intents {
            let p = intent.parameters
            switch intent.kind {
            case .addTask:
                cards.append(card(.createTask, title: p.title ?? "", minutes: p.minutes, day: p.day))
            case .addShopping:
                cards.append(contentsOf: p.items.map { card(.addShoppingItem, title: $0.name, quantity: $0.quantity) })
            default:
                break
            }
        }
        guard !cards.isEmpty else { return .empty }
        return .proposal(proposal("assistant.proposal.multi", Array(cards.prefix(Self.maxMultiCards))))
    }

    // MARK: Cards that read the tasks

    /// Open tasks that are not on `day` yet, most important first. Blocks with a start time and tasks planned for a
    /// later day are left alone.
    private func planDay(day: DayReference) -> AssistantOutcome {
        guard let all = try? taskStore.allTasks().withoutRepeats else { return .info(key: "assistant.info.error") }
        let target = calendar.startOfDay(for: day.date(from: now(), calendar: calendar))
        let eligible = Prioritizer.ordered(all).filter { task in
            guard task.startMinuteOfDay == nil else { return false }
            guard let planned = task.plannedDate else { return true }
            return planned < target
        }
        guard !eligible.isEmpty else { return .info(key: "assistant.info.planDay.nothing") }
        // Rest: never more than the budget of the day. A task that does not fit is skipped, a shorter one may still fit.
        var chosen: [TaskItem] = []
        var left = planDayBudget?(target)
        for task in eligible where chosen.count < Self.maxPlanDayCards {
            if let remaining = left {
                guard task.estimatedMinutes <= remaining else { continue }
                left = remaining - task.estimatedMinutes
            }
            chosen.append(task)
        }
        guard !chosen.isEmpty else { return .info(key: "assistant.info.planDay.full") }
        let cards = chosen.map { card(.planTask, title: $0.title, day: day, taskID: $0.id) }
        return .proposal(proposal("assistant.proposal.planDay", cards))
    }

    /// Tasks planned today or before and not done, proposed for `day`.
    private func postpone(to day: DayReference) -> AssistantOutcome {
        guard let all = try? taskStore.allTasks().withoutRepeats else { return .info(key: "assistant.info.error") }
        let startOfToday = calendar.startOfDay(for: now())
        guard let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) else {
            return .info(key: "assistant.info.error")
        }
        let target = day.date(from: now(), calendar: calendar)
        let unfinished = all.filter { task in
            guard task.state != .done, let planned = task.plannedDate, planned < startOfTomorrow else { return false }
            return !calendar.isDate(planned, inSameDayAs: target)
        }.sorted { a, b in
            let (da, db) = (a.plannedDate ?? .distantPast, b.plannedDate ?? .distantPast)
            if da != db { return da < db }
            if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
            return a.id.uuidString < b.id.uuidString
        }
        let cards = unfinished.prefix(Self.maxPostponeCards).map {
            card(.planTask, title: $0.title, day: day, taskID: $0.id)
        }
        guard !cards.isEmpty else { return .info(key: "assistant.info.postpone.nothing") }
        return .proposal(proposal("assistant.proposal.postpone", cards))
    }

    private func card(
        _ kind: ActionCard.Kind, title: String, quantity: String? = nil, minutes: Int? = nil,
        day: DayReference? = nil, taskID: UUID? = nil
    ) -> ActionCard {
        ActionCard(id: makeID(), kind: kind, title: title, quantity: quantity, minutes: minutes, day: day, taskID: taskID)
    }

    /// A proposal built by another responder (the online assistant) from cards it made: same states, same approval,
    /// same undo as every other proposal.
    public func makeProposal(introKey: String, cards: [ActionCard]) -> Proposal {
        proposal(introKey, cards)
    }

    /// A new identifier for a card built outside the engine.
    public func newCardID() -> UUID { makeID() }

    private func proposal(_ introKey: String, _ cards: [ActionCard]) -> Proposal {
        Proposal(id: makeID(), introKey: introKey, cards: cards)
    }

    // MARK: Approve, cancel, undo

    /// "Cancel" before approval: the proposal is closed and nothing was ever written.
    public func cancel(_ proposal: Proposal) {
        guard proposal.state == .pending else { return }
        proposal.markCancelled()
    }

    /// "Approve (n)": applies the kept, complete cards through the stores. Calling it twice never applies twice.
    @discardableResult
    public func approve(_ proposal: Proposal) -> ApprovalResult {
        guard proposal.state == .pending else {
            return proposal.result ?? ApprovalResult(applied: 0, alreadyThere: 0, failed: 0)
        }
        let cards = proposal.approvableCards
        guard !cards.isEmpty else { return ApprovalResult(applied: 0, alreadyThere: 0, failed: 0) }

        var steps: [UndoStep] = []
        var applied = 0
        var alreadyThere = 0
        var failed = 0
        for card in cards {
            do {
                if let step = try apply(card) {
                    steps.append(step)
                    applied += 1
                } else {
                    alreadyThere += 1
                }
            } catch {
                failed += 1
            }
        }
        let result = ApprovalResult(applied: applied, alreadyThere: alreadyThere, failed: failed)
        proposal.markApproved(result)
        if !steps.isEmpty {
            journal.append(Batch(token: makeID(), proposal: proposal, steps: steps))
            if journal.count > Self.journalCapacity { journal.removeFirst(journal.count - Self.journalCapacity) }
        }
        return result
    }

    /// Returns the way to undo the write, or nil when nothing was added (the article was already on the list).
    private func apply(_ card: ActionCard) throws -> UndoStep? {
        switch card.kind {
        case .createTask:
            var planned = card.exactDay ?? card.day.map { $0.date(from: now(), calendar: calendar) }
            // A start time needs a day: without one, the block is for today.
            if planned == nil, card.startMinute != nil { planned = calendar.startOfDay(for: now()) }
            let task = try taskStore.createOrganized(
                title: card.title, domain: .other,
                estimatedMinutes: card.minutes ?? TaskLimits.defaultMinutes, plannedDate: planned)
            do {
                if !card.steps.isEmpty { try taskStore.appendSteps(task, titles: card.steps) }
                if let start = card.startMinute { try taskStore.setSchedule(task, plannedDate: planned, startMinute: start) }
            } catch {
                // A task half built is never left behind.
                try? taskStore.delete(task)
                throw error
            }
            return .deleteTask(task.id)
        case .addShoppingItem:
            let result = try shoppingStore.add(text: TaskValidation.collapsingWhitespace(card.title))
            if let quantity = card.quantity?.trimmingCharacters(in: .whitespacesAndNewlines), !quantity.isEmpty {
                for item in try shoppingStore.items(ids: result.addedIDs) {
                    try shoppingStore.update(item, name: item.name, quantity: quantity)
                }
            }
            guard result.changedCount > 0 else { return nil }
            return .removeShoppingItems(added: result.addedIDs, revived: result.revivedIDs)
        case .createNote:
            guard let note = try noteStore.add(card.title) else { throw TaskError.emptyTitle }
            return .deleteNote(note.id)
        case .planTask:
            guard let id = card.taskID, let task = try taskStore.task(id: id) else { throw TaskError.emptyTitle }
            let target: Date
            if let exact = card.exactDay {
                target = exact
            } else if let day = card.day {
                target = day.date(from: now(), calendar: calendar)
            } else {
                throw TaskError.emptyTitle
            }
            let previous = task.plannedDate
            // Day only: the task keeps its other fields (a block keeps its time), as before.
            guard card.startMinute != nil || card.minutes != nil else {
                try taskStore.plan(task, on: target)
                return .restorePlannedDate(taskID: id, previous: previous)
            }
            let before = UndoStep.restoreSchedule(
                taskID: id, date: previous, startMinute: task.startMinuteOfDay, minutes: task.estimatedMinutes)
            try taskStore.setSchedule(
                task, plannedDate: target, startMinute: card.startMinute ?? task.startMinuteOfDay, minutes: card.minutes)
            return before
        case .addSteps:
            guard let id = card.taskID, let task = try taskStore.task(id: id) else { throw TaskError.emptyTitle }
            let added = try taskStore.appendSteps(task, titles: card.steps)
            guard !added.isEmpty else { return nil }
            return .removeSteps(taskID: id, ids: added)
        }
    }

    /// True when this proposal is the last approved action: only that one can be undone.
    public func canUndo(_ proposal: Proposal) -> Bool {
        journal.last?.proposal === proposal
    }

    public var canUndoLast: Bool { !journal.isEmpty }

    /// Undoes the last approved action. Returns false when there was nothing to undo or a step could not be undone.
    @discardableResult
    public func undoLast() -> Bool {
        guard let batch = journal.popLast() else { return false }
        var allUndone = true
        for step in batch.steps.reversed() {
            do { try undo(step) } catch { allUndone = false }
        }
        batch.proposal.markUndone()
        return allUndone
    }

    private func undo(_ step: UndoStep) throws {
        switch step {
        case .deleteTask(let id):
            if let task = try taskStore.task(id: id) { try taskStore.delete(task) }
        case .removeShoppingItems(let added, let revived):
            try shoppingStore.deleteItems(ids: added)
            try shoppingStore.check(ids: revived)
        case .deleteNote(let id):
            if let note = try noteStore.note(id: id) { _ = try noteStore.delete(note) }
        case .restorePlannedDate(let id, let previous):
            if let task = try taskStore.task(id: id) { try taskStore.setPlannedDate(task, previous) }
        case .restoreSchedule(let id, let date, let startMinute, let minutes):
            if let task = try taskStore.task(id: id) {
                try taskStore.setSchedule(task, plannedDate: date, startMinute: startMinute, minutes: minutes)
            }
        case .removeSteps(let id, let ids):
            if let task = try taskStore.task(id: id) { try taskStore.removeSteps(task, ids: ids) }
        }
    }
}
