import Foundation
import Observation

/// Links a task to its visual timer. The view asks for values "at a date" (from a
/// TimelineView), so nothing here depends on a running clock.
@MainActor
@Observable
public final class TimerSession {
    public private(set) var timer: TaskTimer
    public let task: TaskItem
    public var saveFailed = false

    private let store: TaskStore
    private let now: () -> Date

    /// `minutes` overrides the duration of the task (the "Focus" tab lets the person choose it); nil keeps the task's.
    public init(task: TaskItem, store: TaskStore, minutes: Int? = nil, now: @escaping () -> Date = Date.init) {
        self.task = task
        self.store = store
        self.now = now
        self.timer = TaskTimer(minutes: minutes ?? task.estimatedMinutes)
    }

    public func phase(at date: Date) -> TaskTimer.Phase { timer.phase(at: date) }
    public func remaining(at date: Date) -> TimeInterval { timer.remaining(at: date) }
    public func fraction(at date: Date) -> Double { timer.remainingFraction(at: date) }

    /// Starts or resumes. Marks the task "in progress" (unless already done).
    public func start() {
        timer.start(at: now())
        if task.state == .todo { save { try store.setState(task, .inProgress) } }
    }

    public func pause() { timer.pause(at: now()) }

    public func reset() { timer.reset() }

    public func addFiveMinutes() { timer.extend(byMinutes: 5, at: now()) }

    /// First step not yet checked, if any.
    public var nextStep: TaskStep? { task.orderedSteps.first { !$0.isDone } }

    public func toggleStep(_ step: TaskStep) {
        save { try store.toggleStep(step) }
    }

    /// Marks the task done and stops the timer.
    public func complete() {
        timer.pause(at: now())
        save { try store.setState(task, .done) }
    }

    private func save(_ work: () throws -> Void) {
        do { try work() } catch { saveFailed = true }
    }
}
