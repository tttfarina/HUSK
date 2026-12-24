import Foundation
import Observation
import TaskCore

/// State of the "My tasks" screens: list by domain, priority square, "To sort" box.
/// No UI code here.
@MainActor
@Observable
public final class DomainListViewModel {
    /// Domain filter. Nil = all domains.
    public var filter: TaskDomain?
    public private(set) var allTasks: [TaskItem] = []
    /// Set when a disk operation failed; the view shows a calm message.
    public var saveFailed = false
    /// Set when the last change was refused for invalid input.
    public private(set) var lastError: TaskError?

    public let store: TaskStore
    private let now: () -> Date
    private let calendar: Calendar

    public init(store: TaskStore, now: @escaping () -> Date = Date.init, calendar: Calendar = .current) {
        self.store = store
        self.now = now
        self.calendar = calendar
        reload()
    }

    public func reload() {
        do { allTasks = try store.allTasks().withoutRepeats } catch { saveFailed = true }
    }

    // MARK: Read

    /// Open tasks in display order (square order), for the current filter.
    public var visible: [TaskItem] { Prioritizer.ordered(allTasks, domain: filter) }

    public func tasks(in quadrant: PriorityQuadrant) -> [TaskItem] {
        Prioritizer.tasks(in: quadrant, from: allTasks, domain: filter)
    }

    /// Open tasks of one list, in display order, whatever the filter.
    public func open(in list: TodoList) -> [TaskItem] {
        Prioritizer.ordered(allTasks.filter { list.domains.contains($0.domain) })
    }

    /// The last finished tasks of one list, most recent first.
    public func done(in list: TodoList, limit: Int = 20) -> [TaskItem] {
        let done = allTasks.filter { $0.state == .done && list.domains.contains($0.domain) }
        return Array(done.sorted { ($0.modifiedAt, $0.title) > ($1.modifiedAt, $1.title) }.prefix(limit))
    }

    /// The "To sort" box.
    public var toClassify: [TaskItem] { Prioritizer.toClassify(allTasks, domain: filter) }

    public var counts: [PriorityQuadrant: Int] { Prioritizer.counts(allTasks, domain: filter) }

    public var showsUrgentOverloadHint: Bool { Prioritizer.hasTooManyUrgent(allTasks, domain: filter) }

    public var todaySuggestions: [TaskItem] {
        Prioritizer.suggestionForToday(allTasks, domain: filter, now: now(), calendar: calendar)
    }

    // MARK: Actions

    @discardableResult
    public func create(
        title: String, domain: TaskDomain, quadrant: PriorityQuadrant = .unclassified, room: HouseRoom? = nil,
        minutes: Int = TaskLimits.defaultMinutes
    ) -> Bool {
        run {
            try store.createOrganized(
                title: title, domain: domain, quadrant: quadrant, room: room, estimatedMinutes: minutes)
        }
    }

    public func classify(_ task: TaskItem, as quadrant: PriorityQuadrant) {
        run { try store.setQuadrant(task, quadrant) }
    }

    public func setDomain(_ task: TaskItem, _ domain: TaskDomain) {
        run { try store.setDomain(task, domain) }
    }

    public func setRoom(_ task: TaskItem, _ room: HouseRoom?) {
        run { try store.setRoom(task, room) }
    }

    public func toggleDone(_ task: TaskItem) {
        let next: TaskState = task.state == .done ? .todo : .done
        run { try store.setState(task, next) }
    }

    public func delete(_ task: TaskItem) {
        run { try store.delete(task) }
    }

    /// Puts the suggested tasks (at most 3) in today's plan.
    public func planSuggestionsForToday() {
        let date = now()
        let picks = todaySuggestions
        run { for task in picks { try store.plan(task, on: date) } }
    }

    /// Keeps the order the person chose for one box (`ordered` = the box in its new order).
    public func applyOrder(_ ordered: [TaskItem]) {
        run { try store.applyManualOrder(ordered) }
    }

    /// Moves a task up (negative) or down (positive) inside its box. The alternative to dragging,
    /// used by VoiceOver actions. Does nothing at the edges.
    public func move(_ task: TaskItem, by offset: Int) {
        var box = tasks(in: task.quadrant)
        guard let index = box.firstIndex(where: { $0.id == task.id }) else { return }
        let target = index + offset
        guard box.indices.contains(target) else { return }
        box.insert(box.remove(at: index), at: target)
        applyOrder(box)
    }

    @discardableResult
    private func run<T>(_ work: () throws -> T) -> Bool {
        lastError = nil
        var ok = false
        do {
            _ = try work()
            ok = true
        } catch let error as TaskError {
            lastError = error
        } catch {
            saveFailed = true
        }
        reload()
        return ok
    }
}
