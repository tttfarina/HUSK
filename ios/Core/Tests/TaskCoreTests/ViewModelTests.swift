import XCTest
import SwiftData
@testable import TaskCore

@MainActor
final class ViewModelTests: XCTestCase {
    private var container: ModelContainer?
    private var current = Date(timeIntervalSince1970: 1_710_496_800) // 2024-03-15 10:00 UTC
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func makeStore() throws -> TaskStore {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: TaskItem.self, TaskStep.self, configurations: config)
        self.container = container
        return TaskStore(context: container.mainContext, now: { [unowned self] in self.current })
    }

    private func makeModel() throws -> TodayViewModel {
        TodayViewModel(store: try makeStore(), now: { [unowned self] in self.current }, calendar: calendar)
    }

    func testCreateShowsInToday() throws {
        let model = try makeModel()
        XCTAssertTrue(model.create(title: "A", minutes: 10, plannedDate: current, steps: []))
        XCTAssertEqual(model.today.map(\.title), ["A"])
    }

    func testInvalidCreateReportsError() throws {
        let model = try makeModel()
        XCTAssertFalse(model.create(title: " ", minutes: 10, plannedDate: nil, steps: []))
        XCTAssertEqual(model.lastError, .emptyTitle)
        XCTAssertFalse(model.saveFailed)
        XCTAssertTrue(model.create(title: "ok", minutes: 10, plannedDate: nil, steps: []))
        XCTAssertNil(model.lastError)
        XCTAssertEqual(model.unscheduled.map(\.title), ["ok"])
    }

    func testToggleDoneAndBack() throws {
        let model = try makeModel()
        model.create(title: "A", minutes: 10, plannedDate: current, steps: [])
        let task = try XCTUnwrap(model.today.first)
        model.toggleDone(task)
        XCTAssertEqual(task.state, .done)
        model.toggleDone(task)
        XCTAssertEqual(task.state, .todo)
    }

    func testPlanForToday() throws {
        let model = try makeModel()
        model.create(title: "A", minutes: 10, plannedDate: nil, steps: [StepDraft(title: "s")])
        let task = try XCTUnwrap(model.unscheduled.first)
        model.planForToday(task)
        XCTAssertEqual(model.today.map(\.title), ["A"])
        XCTAssertTrue(model.unscheduled.isEmpty)
        XCTAssertEqual(task.steps.count, 1)
    }

    func testDelete() throws {
        let model = try makeModel()
        model.create(title: "A", minutes: 10, plannedDate: current, steps: [])
        model.delete(try XCTUnwrap(model.today.first))
        XCTAssertTrue(model.today.isEmpty)
    }

    func testTimerSessionCanOverrideTheTaskDuration() throws {
        let store = try makeStore()
        let task = try store.create(title: "A", estimatedMinutes: 2, plannedDate: current)
        let session = TimerSession(task: task, store: store, minutes: 25, now: { [unowned self] in self.current })
        XCTAssertEqual(session.remaining(at: current), 25 * 60)
        XCTAssertEqual(task.estimatedMinutes, 2, "the task keeps its own estimate")
    }

    func testSetPlannedDateSetsAndClears() throws {
        let store = try makeStore()
        let task = try store.create(title: "A", estimatedMinutes: 5, plannedDate: nil)
        try store.setPlannedDate(task, current)
        XCTAssertEqual(task.plannedDate, current)
        try store.setPlannedDate(task, nil)
        XCTAssertNil(task.plannedDate)
    }

    func testTimerSessionStartMarksInProgressAndCompleteMarksDone() throws {
        let store = try makeStore()
        let task = try store.create(title: "A", estimatedMinutes: 2, plannedDate: current)
        let session = TimerSession(task: task, store: store, now: { [unowned self] in self.current })
        XCTAssertEqual(session.phase(at: current), .idle)
        session.start()
        XCTAssertEqual(task.state, .inProgress)
        current = current.addingTimeInterval(30)
        XCTAssertEqual(session.remaining(at: current), 90)
        session.pause()
        current = current.addingTimeInterval(1_000)
        XCTAssertEqual(session.remaining(at: current), 90)
        session.complete()
        XCTAssertEqual(task.state, .done)
    }

    func testTimerSessionKeepsDoneStateOnStart() throws {
        let store = try makeStore()
        let task = try store.create(title: "A", plannedDate: current)
        try store.setState(task, .done)
        let session = TimerSession(task: task, store: store, now: { [unowned self] in self.current })
        session.start()
        XCTAssertEqual(task.state, .done)
    }

    func testTimerSessionExtend() throws {
        let store = try makeStore()
        let task = try store.create(title: "A", estimatedMinutes: 1, plannedDate: current)
        let session = TimerSession(task: task, store: store, now: { [unowned self] in self.current })
        session.start()
        current = current.addingTimeInterval(90)
        XCTAssertEqual(session.phase(at: current), .finished)
        session.addFiveMinutes()
        XCTAssertEqual(session.phase(at: current), .running)
        XCTAssertEqual(session.remaining(at: current), 300)
    }
}
