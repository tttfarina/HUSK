import XCTest
import SwiftData
import TaskCore
@testable import PrioritizationCore

@MainActor
final class PrioritizerTests: XCTestCase {
    private var container: ModelContainer?
    private var counter = 0
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    // 2024-03-15 10:00 UTC
    private let now = Date(timeIntervalSince1970: 1_710_496_800)

    private func make(
        _ title: String, domain: TaskDomain = .work, quadrant: PriorityQuadrant = .unclassified,
        state: TaskState = .todo, order: Int? = nil, planned: Date? = nil
    ) throws -> TaskItem {
        if container == nil {
            container = try ModelContainer(
                for: TaskItem.self, TaskStep.self,
                configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        counter += 1
        let task = TaskItem(
            title: title, state: state, plannedDate: planned,
            createdAt: Date(timeIntervalSince1970: TimeInterval(counter)))
        task.domain = domain
        task.quadrant = quadrant
        task.manualOrder = order
        try XCTUnwrap(container).mainContext.insert(task)
        return task
    }

    private func titles(_ tasks: [TaskItem]) -> [String] { tasks.map(\.title) }

    // MARK: Order

    func testOrderedByQuadrantThenCreation() throws {
        let tasks = [
            try make("later", quadrant: .later),
            try make("plan1", quadrant: .plan),
            try make("now", quadrant: .now),
            try make("quick", quadrant: .quick),
            try make("plan2", quadrant: .plan),
            try make("unsorted")
        ]
        XCTAssertEqual(
            titles(Prioritizer.ordered(tasks)),
            ["now", "plan1", "plan2", "quick", "later", "unsorted"])
    }

    func testManualOrderBeatsCreationOrderInsideABox() throws {
        let a = try make("a", quadrant: .now)
        let b = try make("b", quadrant: .now)
        let c = try make("c", quadrant: .now)
        b.manualOrder = 0
        a.manualOrder = 1
        XCTAssertEqual(titles(Prioritizer.ordered([a, b, c])), ["b", "a", "c"])
    }

    func testManualOrderDoesNotCrossBoxes() throws {
        let a = try make("a", quadrant: .later, order: 0)
        let b = try make("b", quadrant: .now, order: 5)
        XCTAssertEqual(titles(Prioritizer.ordered([a, b])), ["b", "a"])
    }

    func testSameDateAndTitleIsStable() throws {
        let a = try make("same", quadrant: .now)
        let b = try make("same", quadrant: .now)
        b.createdAt = a.createdAt
        let first = Prioritizer.ordered([a, b]).map(\.id)
        let second = Prioritizer.ordered([b, a]).map(\.id)
        XCTAssertEqual(first, second)
    }

    func testDoneTasksAreIgnored() throws {
        let done = try make("done", quadrant: .now, state: .done)
        let todo = try make("todo", quadrant: .now)
        XCTAssertEqual(titles(Prioritizer.ordered([done, todo])), ["todo"])
        XCTAssertEqual(Prioritizer.counts([done, todo])[.now], 1)
    }

    func testDomainFilter() throws {
        let work = try make("w", domain: .work, quadrant: .now)
        let home = try make("h", domain: .housework, quadrant: .now)
        XCTAssertEqual(titles(Prioritizer.ordered([work, home], domain: .housework)), ["h"])
        XCTAssertEqual(titles(Prioritizer.ordered([work, home], domain: nil)).count, 2)
    }

    func testToClassifyListsUnsortedOldestFirst() throws {
        let a = try make("a")
        let b = try make("b")
        _ = try make("c", quadrant: .now)
        XCTAssertEqual(titles(Prioritizer.toClassify([b, a, try make("c2", quadrant: .plan)])), ["a", "b"])
    }

    func testCountsAlwaysHaveFiveKeys() {
        let counts = Prioritizer.counts([])
        XCTAssertEqual(counts.count, 5)
        XCTAssertTrue(counts.values.allSatisfy { $0 == 0 })
    }

    func testEmptyInputGivesEmptyResults() {
        XCTAssertTrue(Prioritizer.ordered([]).isEmpty)
        XCTAssertFalse(Prioritizer.hasTooManyUrgent([]))
        XCTAssertTrue(Prioritizer.suggestionForToday([], now: now, calendar: calendar).isEmpty)
    }

    // MARK: Everything is "now"

    func testAllNowFlagsOnlyFromThreshold() throws {
        var tasks: [TaskItem] = []
        for index in 0..<(Prioritizer.urgentOverloadThreshold - 1) {
            tasks.append(try make("t\(index)", quadrant: .now))
        }
        XCTAssertFalse(Prioritizer.hasTooManyUrgent(tasks))
        tasks.append(try make("last", quadrant: .now))
        XCTAssertTrue(Prioritizer.hasTooManyUrgent(tasks))
    }

    func testOneOtherClassifiedTaskClearsTheHint() throws {
        var tasks: [TaskItem] = []
        for index in 0..<6 { tasks.append(try make("t\(index)", quadrant: .now)) }
        tasks.append(try make("calm", quadrant: .plan))
        XCTAssertFalse(Prioritizer.hasTooManyUrgent(tasks))
    }

    func testUnclassifiedTasksDoNotCountForTheHint() throws {
        var tasks: [TaskItem] = []
        for index in 0..<4 { tasks.append(try make("t\(index)", quadrant: .now)) }
        tasks.append(try make("unsorted"))
        XCTAssertTrue(Prioritizer.hasTooManyUrgent(tasks))
    }

    // MARK: Suggestion for today

    func testSuggestionIsCappedAtThree() throws {
        var tasks: [TaskItem] = []
        for index in 0..<5 { tasks.append(try make("n\(index)", quadrant: .now)) }
        tasks.append(try make("p", quadrant: .plan))
        let suggestion = Prioritizer.suggestionForToday(tasks, now: now, calendar: calendar)
        XCTAssertEqual(titles(suggestion), ["n0", "n1", "n2"])
    }

    func testSuggestionCountsTasksAlreadyPlannedToday() throws {
        let planned = try make("planned", quadrant: .now, planned: now)
        let a = try make("a", quadrant: .now)
        let b = try make("b", quadrant: .now)
        let c = try make("c", quadrant: .now)
        let suggestion = Prioritizer.suggestionForToday([planned, a, b, c], now: now, calendar: calendar)
        XCTAssertEqual(titles(suggestion), ["a", "b"])
    }

    func testSuggestionEmptyWhenThreeAlreadyPlanned() throws {
        var tasks: [TaskItem] = []
        for index in 0..<3 { tasks.append(try make("p\(index)", quadrant: .now, planned: now)) }
        tasks.append(try make("more", quadrant: .now))
        XCTAssertTrue(Prioritizer.suggestionForToday(tasks, now: now, calendar: calendar).isEmpty)
    }

    func testSuggestionIgnoresDoneAndOtherBoxes() throws {
        let tasks = [
            try make("done", quadrant: .now, state: .done),
            try make("plan", quadrant: .plan),
            try make("unsorted")
        ]
        XCTAssertTrue(Prioritizer.suggestionForToday(tasks, now: now, calendar: calendar).isEmpty)
    }

    func testSuggestionKeepsTasksPlannedOnAnotherDay() throws {
        let tomorrow = now.addingTimeInterval(86_400)
        let task = try make("later-day", quadrant: .now, planned: tomorrow)
        XCTAssertEqual(titles(Prioritizer.suggestionForToday([task], now: now, calendar: calendar)), ["later-day"])
    }
}
