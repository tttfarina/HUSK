import XCTest
import SwiftData
import TaskCore
@testable import PrioritizationCore

@MainActor
final class QuickClassifyViewModelTests: XCTestCase {
    private var container: ModelContainer?

    private final class Clock {
        var current = Date(timeIntervalSince1970: 1_700_000_000)
        func tick() -> Date {
            current = current.addingTimeInterval(10)
            return current
        }
    }

    private func makeStore(titles: [(String, TaskDomain, PriorityQuadrant)]) throws -> TaskStore {
        let container = try ModelContainer(
            for: TaskItem.self, TaskStep.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        self.container = container
        let clock = Clock()
        let store = TaskStore(context: container.mainContext, now: { clock.tick() })
        for (title, domain, quadrant) in titles {
            try store.createOrganized(title: title, domain: domain, quadrant: quadrant)
        }
        return store
    }

    func testQueueHoldsOnlyUnsortedOpenTasksOldestFirst() throws {
        let store = try makeStore(titles: [
            ("a", .work, .unclassified), ("b", .work, .now), ("c", .work, .unclassified)
        ])
        let done = try store.createOrganized(title: "d", domain: .work)
        try store.setState(done, .done)
        let model = QuickClassifyViewModel(store: store)
        XCTAssertEqual(model.queue.map(\.title), ["a", "c"])
        XCTAssertEqual(model.current?.title, "a")
    }

    func testClassifyMovesToNextAndFinishes() throws {
        let store = try makeStore(titles: [("a", .work, .unclassified), ("b", .work, .unclassified)])
        let model = QuickClassifyViewModel(store: store)
        model.classify(.now)
        XCTAssertEqual(model.current?.title, "b")
        model.classify(.later)
        XCTAssertTrue(model.isFinished)
        XCTAssertEqual(model.classifiedCount, 2)
        XCTAssertEqual(try store.allTasks().map(\.quadrant), [.now, .later])
    }

    func testClassifyAsUnclassifiedIsIgnored() throws {
        let store = try makeStore(titles: [("a", .work, .unclassified)])
        let model = QuickClassifyViewModel(store: store)
        model.classify(.unclassified)
        XCTAssertEqual(model.current?.title, "a")
    }

    func testSkipLeavesTaskUnsorted() throws {
        let store = try makeStore(titles: [("a", .work, .unclassified), ("b", .work, .unclassified)])
        let model = QuickClassifyViewModel(store: store)
        model.skip()
        XCTAssertEqual(model.current?.title, "b")
        XCTAssertEqual(try store.allTasks().first?.quadrant, .unclassified)
        XCTAssertEqual(model.classifiedCount, 0)
    }

    func testUndoRestoresLastGesture() throws {
        let store = try makeStore(titles: [("a", .work, .unclassified), ("b", .work, .unclassified)])
        let model = QuickClassifyViewModel(store: store)
        model.classify(.plan)
        model.skip()
        XCTAssertTrue(model.isFinished)
        model.undo()
        XCTAssertEqual(model.current?.title, "b")
        model.undo()
        XCTAssertEqual(model.current?.title, "a")
        XCTAssertEqual(try store.allTasks().first?.quadrant, .unclassified)
        XCTAssertFalse(model.canUndo)
        model.undo()
        XCTAssertEqual(model.current?.title, "a")
    }

    func testEmptyQueueIsFinishedAndSafe() throws {
        let store = try makeStore(titles: [])
        let model = QuickClassifyViewModel(store: store)
        XCTAssertTrue(model.isFinished)
        model.classify(.now)
        model.skip()
        model.undo()
        XCTAssertEqual(model.total, 0)
    }

    func testDomainFilter() throws {
        let store = try makeStore(titles: [("a", .work, .unclassified), ("b", .housework, .unclassified)])
        let model = QuickClassifyViewModel(store: store, domain: .housework)
        XCTAssertEqual(model.queue.map(\.title), ["b"])
    }
}
