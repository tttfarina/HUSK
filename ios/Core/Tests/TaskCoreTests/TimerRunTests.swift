import XCTest
import SwiftData
@testable import TaskCore

/// What the timer measures when a task is finished (used to learn durations), and the small store additions
/// of the daily adaptation (estimate, deadline).
@MainActor
final class TimerRunTests: XCTestCase {
    private var container: ModelContainer?
    private let start = Date(timeIntervalSince1970: 1_710_496_800) // 2024-03-15 10:00 UTC
    private var current = Date(timeIntervalSince1970: 1_710_496_800)

    private func makeStore() throws -> TaskStore {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: TaskItem.self, TaskStep.self, configurations: config)
        self.container = container
        return TaskStore(context: container.mainContext, now: { [unowned self] in self.current })
    }

    private func makeSession(minutes: Int = 2) throws -> (TimerSession, TaskItem) {
        let store = try makeStore()
        let task = try store.create(title: "A", estimatedMinutes: minutes, plannedDate: start)
        let session = TimerSession(task: task, store: store, now: { [unowned self] in self.current })
        return (session, task)
    }

    func testAFullRunIsMeasured() throws {
        let (session, task) = try makeSession(minutes: 2)
        var seen: [TimerSession.CompletedRun] = []
        session.onCompleted = { seen.append($0) }
        session.start()
        current = start.addingTimeInterval(120)
        session.complete()
        XCTAssertEqual(task.state, .done)
        XCTAssertEqual(session.completedRun, TimerSession.CompletedRun(plannedMinutes: 2, actualMinutes: 2))
        XCTAssertEqual(seen, [TimerSession.CompletedRun(plannedMinutes: 2, actualMinutes: 2)])
    }

    func testFinishingEarlyRoundsTheMeasuredTimeUp() throws {
        let (session, _) = try makeSession(minutes: 10)
        session.start()
        current = start.addingTimeInterval(30)
        session.complete()
        XCTAssertEqual(session.completedRun, TimerSession.CompletedRun(plannedMinutes: 10, actualMinutes: 1))
    }

    func testNothingIsMeasuredWhenTheTimerNeverRan() throws {
        let (session, task) = try makeSession()
        var called = false
        session.onCompleted = { _ in called = true }
        session.complete()
        XCTAssertEqual(task.state, .done)
        XCTAssertNil(session.completedRun)
        XCTAssertFalse(called)
    }

    func testExtraMinutesCountInTheActualTimeNotInThePlannedOne() throws {
        let (session, _) = try makeSession(minutes: 2)
        session.start()
        current = start.addingTimeInterval(60)
        session.addFiveMinutes()
        current = start.addingTimeInterval(400)
        session.complete()
        XCTAssertEqual(session.completedRun, TimerSession.CompletedRun(plannedMinutes: 2, actualMinutes: 7))
    }

    func testAnAcceptedDurationChangesThePlannedOneOnlyBeforeTheStart() throws {
        let (session, _) = try makeSession(minutes: 2)
        session.adoptMinutes(10)
        XCTAssertEqual(session.remaining(at: current), 600)
        session.start()
        session.adoptMinutes(30)
        XCTAssertEqual(session.remaining(at: current), 600, "ignored once started")
        current = start.addingTimeInterval(600)
        session.complete()
        XCTAssertEqual(session.completedRun, TimerSession.CompletedRun(plannedMinutes: 10, actualMinutes: 10))
    }

    // MARK: Store additions

    func testSetEstimatedMinutesValidatesFirst() throws {
        let store = try makeStore()
        let task = try store.create(title: "A", estimatedMinutes: 20, plannedDate: nil)
        try store.setEstimatedMinutes(task, 45)
        XCTAssertEqual(task.estimatedMinutes, 45)
        XCTAssertThrowsError(try store.setEstimatedMinutes(task, 0)) {
            XCTAssertEqual($0 as? TaskError, .invalidDuration)
        }
        XCTAssertThrowsError(try store.setEstimatedMinutes(task, TaskLimits.maxMinutes + 1))
        XCTAssertEqual(task.estimatedMinutes, 45, "a refused value changes nothing")
    }

    func testSetDueDateSetsAndClears() throws {
        let store = try makeStore()
        let task = try store.create(title: "A", estimatedMinutes: 5, plannedDate: nil)
        XCTAssertNil(task.dueDate, "a new task has no deadline (older stores migrate with nil)")
        try store.setDueDate(task, start)
        XCTAssertEqual(task.dueDate, start)
        try store.setDueDate(task, nil)
        XCTAssertNil(task.dueDate)
    }
}
