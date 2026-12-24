import XCTest
import SwiftData
import TaskCore
@testable import PrioritizationCore

@MainActor
final class ListStoreTests: XCTestCase {
    private var container: ModelContainer?
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private let today = Date(timeIntervalSince1970: 1_710_496_800)

    private func makeStore() throws -> ListStore {
        let container = try ModelContainer(
            for: TaskItem.self, TaskStep.self, RepeatSeries.self, UserList.self, Routine.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        self.container = container
        let tasks = TaskStore(context: container.mainContext, now: { self.today })
        return ListStore(store: tasks, context: container.mainContext, now: { self.today }, calendar: calendar)
    }

    func testTabRawValueRoundTrip() {
        for tab in [ListTab.list(.todo), .list(.mind), .custom(UUID()), .routines, .notes] {
            XCTAssertEqual(ListTab(rawValue: tab.rawValue), tab)
        }
        XCTAssertNil(ListTab(rawValue: "?"))
    }

    func testImportantTasksComeFirst() throws {
        let store = try makeStore()
        try store.add("Normale", to: .list(.todo))
        let low = try store.add("Un jour", to: .list(.todo))
        let high = try store.add("Vite", to: .list(.todo))
        try store.setLevel(low, .low)
        try store.setLevel(high, .high)
        XCTAssertEqual(try store.open(in: .list(.todo)).map(\.title), ["Vite", "Normale", "Un jour"])
    }

    func testTouchingTheDrawingGoesThroughTheThreeLevels() {
        XCTAssertEqual(ListStore.next(after: .medium), .high)
        XCTAssertEqual(ListStore.next(after: .high), .low)
        XCTAssertEqual(ListStore.next(after: .low), .medium)
    }

    func testAPlannedTaskLeavesTheListAndComesBackWhenItsDayHasPassed() throws {
        let store = try makeStore()
        let task = try store.add("Relancer Karim", to: .list(.work))
        try store.plan(task, inDays: 0)
        XCTAssertTrue(try store.open(in: .list(.work)).isEmpty)
        try store.plan(task, inDays: -1)
        XCTAssertEqual(try store.open(in: .list(.work)).map(\.title), ["Relancer Karim"])
    }

    func testRepeatedTasksAreNotInTheLists() throws {
        let store = try makeStore()
        try store.add("Yoga", to: .list(.todo)).seriesID = UUID()
        XCTAssertTrue(try store.open(in: .list(.todo)).isEmpty)
    }

    func testRemovingAListLosesNothing() throws {
        let store = try makeStore()
        let mine = try store.createList("  Vacances ")
        try store.add("Billets", to: mine)
        try store.add("Lessive", to: .list(.home))
        XCTAssertEqual(try store.tabs().last?.name, "Vacances")
        try store.remove(mine)
        try store.remove(.list(.home))
        XCTAssertFalse(try store.tabs().contains { $0.tab == .list(.home) })
        XCTAssertEqual(Set(try store.open(in: .list(.todo)).map(\.title)), ["Billets", "Lessive"])
    }

    func testTheMainListsCannotBeRemoved() throws {
        let store = try makeStore()
        try store.remove(.list(.todo))
        XCTAssertEqual(try store.tabs().count, TodoList.allCases.count)
    }

    func testRenameAndMove() throws {
        let store = try makeStore()
        try store.rename(.list(.work), "Bureau")
        XCTAssertEqual(try store.tabs().first { $0.tab == .list(.work) }?.name, "Bureau")
        XCTAssertThrowsError(try store.rename(.list(.work), "  "))
        let task = try store.add("Trier", to: .list(.todo))
        try store.move(task, to: .list(.work))
        XCTAssertEqual(try store.open(in: .list(.work)).count, 1)
        XCTAssertTrue(try store.open(in: .list(.todo)).isEmpty)
    }

    func testClearDoneKeepsOpenTasks() throws {
        let store = try makeStore()
        let done = try store.add("Faite", to: .list(.todo))
        try store.add("À faire", to: .list(.todo))
        try store.store.setState(done, .done)
        XCTAssertEqual(try store.done(in: .list(.todo)).count, 1)
        try store.clearDone(in: .list(.todo))
        XCTAssertTrue(try store.done(in: .list(.todo)).isEmpty)
        XCTAssertEqual(try store.open(in: .list(.todo)).count, 1)
    }

    func testRoutineStepsAndUndo() throws {
        let store = try makeStore()
        let routine = try store.createRoutine("Matin")
        try store.addStep("Volets", to: routine, minutes: 5)
        try store.addStep("Café", to: routine)
        XCTAssertEqual(routine.totalMinutes, 15)
        let copy = try store.backup()
        try store.toggle(routine.steps[0], of: routine)
        XCTAssertTrue(routine.isDone(routine.steps[0], on: today, calendar: calendar))
        try store.deleteRoutine(routine)
        try store.createList("De trop")
        try store.restore(copy)
        let back = try XCTUnwrap(try store.routines().first)
        XCTAssertEqual(back.steps.map(\.title), ["Volets", "Café"])
        XCTAssertFalse(back.isDone(back.steps[0], on: today, calendar: calendar))
        XCTAssertFalse(try store.tabs().contains { $0.name == "De trop" })
    }
}
