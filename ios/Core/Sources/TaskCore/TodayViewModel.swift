import Foundation
import Observation

/// State of the "Today" screen. No UI code here.
@MainActor
@Observable
public final class TodayViewModel {
    public private(set) var today: [TaskItem] = []
    public private(set) var unscheduled: [TaskItem] = []
    /// Set when a disk operation failed; the view shows a calm message.
    public var saveFailed = false
    /// Set when the last save was refused for invalid input (see `lastError`).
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
        do {
            let plan = TaskPlanner.plan(for: try store.allTasks(), now: now(), calendar: calendar)
            today = plan.today
            unscheduled = plan.unscheduled
        } catch {
            saveFailed = true
        }
    }

    /// Creates a task. Returns true on success; on refusal `lastError` says why.
    @discardableResult
    public func create(title: String, minutes: Int, plannedDate: Date?, steps: [StepDraft]) -> Bool {
        run { try store.create(title: title, estimatedMinutes: minutes, plannedDate: plannedDate, steps: steps) }
    }

    @discardableResult
    public func update(_ task: TaskItem, title: String, minutes: Int, plannedDate: Date?, steps: [StepDraft]) -> Bool {
        run {
            try store.update(task, title: title, estimatedMinutes: minutes, plannedDate: plannedDate, steps: steps)
        }
    }

    /// Done <-> to do (a task that was in progress goes back to "to do" when unchecked).
    public func toggleDone(_ task: TaskItem) {
        let next: TaskState = task.state == .done ? .todo : .done
        run { try store.setState(task, next) }
    }

    public func toggleStep(_ step: TaskStep) {
        run { try store.toggleStep(step) }
    }

    public func delete(_ task: TaskItem) {
        run { try store.delete(task) }
    }

    /// Plans an unscheduled task for today.
    public func planForToday(_ task: TaskItem) {
        let date = now()
        run {
            try store.update(
                task, title: task.title, estimatedMinutes: task.estimatedMinutes, plannedDate: date,
                steps: task.orderedSteps.map { StepDraft(id: $0.id, title: $0.title, isDone: $0.isDone) })
        }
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
