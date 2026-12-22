import Foundation
import Observation

/// Links a task to its visual timer. The view asks for values "at a date" (from a
/// TimelineView), so nothing here depends on a running clock.
@MainActor
@Observable
public final class TimerSession {
    /// What a finished task took, as measured by the timer.
    public struct CompletedRun: Equatable, Sendable {
        /// Minutes the timer was set to at the start (before any "+5 minutes").
        public let plannedMinutes: Int
        /// Minutes really spent on the timer, rounded up (at least 1).
        public let actualMinutes: Int
    }

    public private(set) var timer: TaskTimer
    public let task: TaskItem
    public var saveFailed = false
    /// Set by `complete()` when the timer measured at least a minute.
    public private(set) var completedRun: CompletedRun?
    /// Called once, right after the task was marked done, with the measured run (used to learn durations).
    @ObservationIgnored public var onCompleted: ((CompletedRun) -> Void)?

    private let store: TaskStore
    private let now: () -> Date
    private var plannedMinutes: Int

    /// `minutes` overrides the duration of the task (the "Focus" tab lets the person choose it); nil keeps the task's.
    public init(task: TaskItem, store: TaskStore, minutes: Int? = nil, now: @escaping () -> Date = Date.init) {
        let initial = TaskTimer(minutes: minutes ?? task.estimatedMinutes)
        self.task = task
        self.store = store
        self.now = now
        self.timer = initial
        self.plannedMinutes = Int(initial.duration / 60)
    }

    /// Takes a new duration while the timer has not started (accepted learned duration). Ignored once started.
    public func adoptMinutes(_ minutes: Int) {
        guard timer.phase(at: now()) == .idle else { return }
        let fresh = TaskTimer(minutes: minutes)
        timer = fresh
        plannedMinutes = Int(fresh.duration / 60)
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
        let date = now()
        timer.pause(at: date)
        let seconds = timer.elapsed(at: date)
        save { try store.setState(task, .done) }
        let actual = Int((seconds / 60).rounded(.up))
        guard !saveFailed, actual >= 1 else { return }
        let run = CompletedRun(plannedMinutes: plannedMinutes, actualMinutes: actual)
        completedRun = run
        onCompleted?(run)
    }

    private func save(_ work: () throws -> Void) {
        do { try work() } catch { saveFailed = true }
    }
}
