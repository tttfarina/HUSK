import XCTest
import SwiftData
import TaskCore
@testable import PrioritizationCore

@MainActor
final class DomainListViewModelTests: XCTestCase {
    private var container: ModelContainer?
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private let now = Date(timeIntervalSince1970: 1_710_496_800)

    private final class Clock {
        var current = Date(timeIntervalSince1970: 1_700_000_000)
        func tick() -> Date {
            current = current.addingTimeInterval(10)
            return current
        }
    }

    private func makeModel() throws -> (DomainListViewModel, TaskStore) {
        let container = try ModelContainer(
            for: TaskItem.self, TaskStep.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        self.container = container
        let clock = Clock()
        let store = TaskStore(context: container.mainContext, now: { clock.tick() })
        let model = DomainListViewModel(store: store, now: { self.now }, calendar: calendar)
        return (model, store)
    }

    func testCreateClassifyAndListByBox() throws {
        let (model, _) = try makeModel()
        XCTAssertTrue(model.create(title: "Impôts", domain: .work))
        XCTAssertEqual(model.toClassify.map(\.title), ["Impôts"])
        let task = try XCTUnwrap(model.toClassify.first)
        model.classify(task, as: .plan)
        XCTAssertTrue(model.toClassify.isEmpty)
        XCTAssertEqual(model.tasks(in: .plan).map(\.title), ["Impôts"])
        XCTAssertEqual(model.counts[.plan], 1)
    }

    func testFilterRestrictsEverything() throws {
        let (model, _) = try makeModel()
        model.create(title: "w", domain: .work, quadrant: .now)
        model.create(title: "h", domain: .housework, quadrant: .now)
        model.filter = .housework
        XCTAssertEqual(model.visible.map(\.title), ["h"])
        XCTAssertEqual(model.counts[.now], 1)
        model.filter = nil
        XCTAssertEqual(model.visible.count, 2)
    }

    func testRefusedTitleSetsErrorAndNothingIsCreated() throws {
        let (model, _) = try makeModel()
        XCTAssertFalse(model.create(title: String(repeating: "a", count: 201), domain: .work))
        XCTAssertEqual(model.lastError, .titleTooLong)
        XCTAssertFalse(model.saveFailed)
        XCTAssertTrue(model.allTasks.isEmpty)
    }

    func testAllUrgentShowsHintAndMovingOneClearsIt() throws {
        let (model, _) = try makeModel()
        for index in 0..<4 { model.create(title: "t\(index)", domain: .work, quadrant: .now) }
        XCTAssertTrue(model.showsUrgentOverloadHint)
        model.classify(try XCTUnwrap(model.tasks(in: .now).first), as: .plan)
        XCTAssertFalse(model.showsUrgentOverloadHint)
    }

    func testManualOrderIsKept() throws {
        let (model, _) = try makeModel()
        for title in ["a", "b", "c"] { model.create(title: title, domain: .work, quadrant: .now) }
        XCTAssertEqual(model.tasks(in: .now).map(\.title), ["a", "b", "c"])
        model.move(try XCTUnwrap(model.tasks(in: .now).last), by: -1)
        XCTAssertEqual(model.tasks(in: .now).map(\.title), ["a", "c", "b"])
        model.move(try XCTUnwrap(model.tasks(in: .now).last), by: -2)
        XCTAssertEqual(model.tasks(in: .now).map(\.title), ["b", "a", "c"])
        model.reload()
        XCTAssertEqual(model.tasks(in: .now).map(\.title), ["b", "a", "c"])
    }

    func testMoveAtTheEdgesDoesNothing() throws {
        let (model, _) = try makeModel()
        for title in ["a", "b"] { model.create(title: title, domain: .work, quadrant: .now) }
        model.move(try XCTUnwrap(model.tasks(in: .now).first), by: -1)
        model.move(try XCTUnwrap(model.tasks(in: .now).last), by: 1)
        XCTAssertEqual(model.tasks(in: .now).map(\.title), ["a", "b"])
    }

    func testChangingBoxSendsTaskToTheEndOfTheNewBox() throws {
        let (model, _) = try makeModel()
        model.create(title: "a", domain: .work, quadrant: .now)
        model.create(title: "b", domain: .work, quadrant: .plan)
        model.create(title: "c", domain: .work, quadrant: .plan)
        model.classify(try XCTUnwrap(model.tasks(in: .now).first), as: .plan)
        XCTAssertEqual(model.tasks(in: .plan).map(\.title), ["b", "c", "a"])
    }

    func testDoneTaskLeavesTheSquareAndComesBack() throws {
        let (model, _) = try makeModel()
        model.create(title: "a", domain: .housework, quadrant: .quick)
        let task = try XCTUnwrap(model.visible.first)
        model.toggleDone(task)
        XCTAssertTrue(model.visible.isEmpty)
        model.toggleDone(task)
        XCTAssertEqual(model.visible.count, 1)
    }

    func testPlanSuggestionsForToday() throws {
        let (model, _) = try makeModel()
        for index in 0..<5 { model.create(title: "n\(index)", domain: .work, quadrant: .now) }
        XCTAssertEqual(model.todaySuggestions.count, 3)
        model.planSuggestionsForToday()
        XCTAssertEqual(model.allTasks.filter { $0.plannedDate != nil }.count, 3)
        XCTAssertTrue(model.todaySuggestions.isEmpty)
    }

    func testRoomOnlyForHousework() throws {
        let (model, _) = try makeModel()
        model.create(title: "w", domain: .work)
        let task = try XCTUnwrap(model.visible.first)
        model.setRoom(task, .kitchen)
        XCTAssertNil(task.room)
        model.setDomain(task, .housework)
        model.setRoom(task, .kitchen)
        XCTAssertEqual(task.room, .kitchen)
    }

    func testDeleteRemovesTask() throws {
        let (model, _) = try makeModel()
        model.create(title: "a", domain: .work)
        model.delete(try XCTUnwrap(model.visible.first))
        XCTAssertTrue(model.allTasks.isEmpty)
    }

    func testListsSplitTheTasksWhateverTheFilter() throws {
        let (model, _) = try makeModel()
        model.filter = .work
        XCTAssertTrue(model.create(title: "A", domain: .other, quadrant: .now, minutes: 25))
        XCTAssertTrue(model.create(title: "B", domain: .shopping))
        XCTAssertTrue(model.create(title: "C", domain: .housework))
        XCTAssertTrue(model.create(title: "D", domain: .housework))
        XCTAssertEqual(model.open(in: .todo).map(\.title), ["A", "B"])
        XCTAssertEqual(model.open(in: .todo).first?.estimatedMinutes, 25)
        XCTAssertEqual(model.open(in: .work).count, 0)
        for task in model.open(in: .home) { model.toggleDone(task) }
        XCTAssertEqual(model.open(in: .home).count, 0)
        XCTAssertEqual(model.done(in: .home).map(\.title), ["D", "C"])
        XCTAssertEqual(model.done(in: .home, limit: 1).map(\.title), ["D"])
        XCTAssertEqual(model.done(in: .mind).count, 0)
    }
}
