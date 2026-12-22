import XCTest
import SwiftData
@testable import TaskCore

@MainActor
final class TaskPlannerTests: XCTestCase {
    private var container: ModelContainer?
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    // 2024-03-15 10:00 UTC
    private let now = Date(timeIntervalSince1970: 1_710_496_800)
    private func hours(_ h: Double, from base: Date? = nil) -> Date {
        (base ?? now).addingTimeInterval(h * 3600)
    }

    private var counter = 0
    private func make(_ title: String, planned: Date?, state: TaskState = .todo) throws -> TaskItem {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        if container == nil {
            container = try ModelContainer(for: TaskItem.self, TaskStep.self, configurations: config)
        }
        counter += 1
        let task = TaskItem(
            title: title, state: state, plannedDate: planned,
            createdAt: Date(timeIntervalSince1970: TimeInterval(counter)))
        try XCTUnwrap(container).mainContext.insert(task)
        return task
    }

    private func titles(_ tasks: [TaskItem]) -> [String] { tasks.map(\.title) }

    func testTodayIncludesOnlyToday() throws {
        let tasks = [
            try make("today", planned: hours(1)),
            try make("tomorrow", planned: hours(20)),
            try make("startOfDay", planned: calendar.startOfDay(for: now)),
            try make("lastSecond", planned: calendar.startOfDay(for: now).addingTimeInterval(86_399)),
            try make("midnightTomorrow", planned: calendar.startOfDay(for: now).addingTimeInterval(86_400))
        ]
        let plan = TaskPlanner.plan(for: tasks, now: now, calendar: calendar)
        XCTAssertEqual(Set(titles(plan.today)), ["today", "startOfDay", "lastSecond"])
    }

    func testOverdueUndoneAreCarriedOver() throws {
        let tasks = [
            try make("old", planned: hours(-72)),
            try make("oldDone", planned: hours(-72), state: .done),
            try make("oldInProgress", planned: hours(-30), state: .inProgress)
        ]
        let plan = TaskPlanner.plan(for: tasks, now: now, calendar: calendar)
        XCTAssertEqual(titles(plan.today), ["oldInProgress", "old"])
    }

    func testDoneTodayIsKeptAtTheEnd() throws {
        let tasks = [
            try make("done", planned: hours(-5), state: .done),
            try make("todo", planned: hours(1)),
            try make("doing", planned: hours(2), state: .inProgress)
        ]
        let plan = TaskPlanner.plan(for: tasks, now: now, calendar: calendar)
        XCTAssertEqual(titles(plan.today), ["doing", "todo", "done"])
    }

    func testSortByPlannedDateThenCreation() throws {
        let tasks = [
            try make("late", planned: hours(3)),
            try make("early", planned: hours(-2)),
            try make("sameA", planned: hours(1)),
            try make("sameB", planned: hours(1))
        ]
        let plan = TaskPlanner.plan(for: tasks, now: now, calendar: calendar)
        XCTAssertEqual(titles(plan.today), ["early", "sameA", "sameB", "late"])
    }

    func testUnscheduledSeparateAndDoneHidden() throws {
        let tasks = [
            try make("nodate", planned: nil),
            try make("nodateDone", planned: nil, state: .done),
            try make("today", planned: hours(1))
        ]
        let plan = TaskPlanner.plan(for: tasks, now: now, calendar: calendar)
        XCTAssertEqual(titles(plan.unscheduled), ["nodate"])
        XCTAssertEqual(titles(plan.today), ["today"])
    }

    func testEmpty() {
        let plan = TaskPlanner.plan(for: [], now: now, calendar: calendar)
        XCTAssertTrue(plan.today.isEmpty)
        XCTAssertTrue(plan.unscheduled.isEmpty)
    }

    func testDayChangeMovesTomorrowToToday() throws {
        let task = try make("tomorrow", planned: hours(20))
        XCTAssertTrue(TaskPlanner.plan(for: [task], now: now, calendar: calendar).today.isEmpty)
        let nextDay = hours(24)
        XCTAssertEqual(titles(TaskPlanner.plan(for: [task], now: nextDay, calendar: calendar).today), ["tomorrow"])
    }

    func testTimeZoneChangesTheDay() throws {
        // 23:30 UTC is already the next day in Paris (UTC+1 in March, before DST).
        let lateUTC = Date(timeIntervalSince1970: 1_710_545_400) // 2024-03-15 23:30 UTC
        let task = try make("t", planned: lateUTC)
        var paris = Calendar(identifier: .gregorian)
        paris.timeZone = TimeZone(identifier: "Europe/Paris")!
        let parisMorning = Date(timeIntervalSince1970: 1_710_496_800) // 2024-03-15 11:00 Paris
        XCTAssertEqual(titles(TaskPlanner.plan(for: [task], now: parisMorning, calendar: paris).today), [])
        XCTAssertEqual(titles(TaskPlanner.plan(for: [task], now: parisMorning, calendar: calendar).today), ["t"])
    }
}
