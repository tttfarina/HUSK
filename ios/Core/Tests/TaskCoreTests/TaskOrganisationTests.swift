import XCTest
import SwiftData
@testable import TaskCore

@MainActor
final class TaskOrganisationTests: XCTestCase {
    private var container: ModelContainer?

    private final class Clock {
        var current = Date(timeIntervalSince1970: 1_700_000_000)
        func tick() -> Date {
            current = current.addingTimeInterval(10)
            return current
        }
    }

    private func makeStore() throws -> TaskStore {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: TaskItem.self, TaskStep.self, configurations: config)
        self.container = container // keep alive: the context does not retain it
        let clock = Clock()
        return TaskStore(context: container.mainContext, now: { clock.tick() })
    }

    // MARK: Defaults (existing data, no migration step)

    func testTaskWithoutOrganisationFieldsReadsAsOtherAndUnclassified() {
        let task = TaskItem(title: "Ancienne tâche")
        XCTAssertNil(task.domainRaw)
        XCTAssertNil(task.quadrantRaw)
        XCTAssertEqual(task.domain, .other)
        XCTAssertEqual(task.quadrant, .unclassified)
        XCTAssertNil(task.room)
        XCTAssertNil(task.manualOrder)
    }

    func testUnknownRawValuesFallBackToDefaults() {
        let task = TaskItem(title: "x")
        task.domainRaw = "from-the-future"
        task.quadrantRaw = "from-the-future"
        task.roomRaw = "from-the-future"
        XCTAssertEqual(task.domain, .other)
        XCTAssertEqual(task.quadrant, .unclassified)
        XCTAssertNil(task.room)
    }

    func testSettingUnclassifiedStoresNil() {
        let task = TaskItem(title: "x")
        task.quadrant = .now
        XCTAssertEqual(task.quadrantRaw, "now")
        task.quadrant = .unclassified
        XCTAssertNil(task.quadrantRaw)
    }

    func testQuadrantRanksFollowDisplayOrder() {
        let ranked = PriorityQuadrant.allCases.sorted { $0.rank < $1.rank }
        XCTAssertEqual(ranked, [.now, .plan, .quick, .later, .unclassified])
        XCTAssertEqual(PriorityQuadrant.classified.count, 4)
    }

    // MARK: Creation

    func testCreateOrganizedKeepsDomainQuadrantAndRoom() throws {
        let store = try makeStore()
        let task = try store.createOrganized(
            title: "Nettoyer le four", domain: .housework, quadrant: .plan, room: .kitchen)
        XCTAssertEqual(task.domain, .housework)
        XCTAssertEqual(task.quadrant, .plan)
        XCTAssertEqual(task.room, .kitchen)
        XCTAssertEqual(task.estimatedMinutes, TaskLimits.defaultMinutes)
        XCTAssertNil(task.plannedDate)
    }

    func testRoomIsDroppedOutsideHousework() throws {
        let store = try makeStore()
        let task = try store.createOrganized(title: "Rapport", domain: .work, room: .kitchen)
        XCTAssertNil(task.room)
    }

    func testCreateOrganizedCollapsesLineBreaks() throws {
        let store = try makeStore()
        let task = try store.createOrganized(title: "Appeler\nle  plombier ", domain: .other)
        XCTAssertEqual(task.title, "Appeler le plombier")
    }

    func testTitleOf200CharactersIsAcceptedAnd201Refused() throws {
        let store = try makeStore()
        XCTAssertNoThrow(try store.createOrganized(title: String(repeating: "a", count: 200), domain: .work))
        XCTAssertThrowsError(try store.createOrganized(title: String(repeating: "a", count: 201), domain: .work)) {
            XCTAssertEqual($0 as? TaskError, .titleTooLong)
        }
        XCTAssertEqual(try store.allTasks().count, 1)
    }

    func testBlankTitleIsRefused() throws {
        let store = try makeStore()
        XCTAssertThrowsError(try store.createOrganized(title: " \n ", domain: .work)) {
            XCTAssertEqual($0 as? TaskError, .emptyTitle)
        }
        XCTAssertTrue(try store.allTasks().isEmpty)
    }

    func testInvalidDurationIsRefused() throws {
        let store = try makeStore()
        XCTAssertThrowsError(try store.createOrganized(title: "x", domain: .work, estimatedMinutes: 0))
        XCTAssertTrue(try store.allTasks().isEmpty)
    }

    func testFindTaskById() throws {
        let store = try makeStore()
        let task = try store.createOrganized(title: "x", domain: .work)
        XCTAssertEqual(try store.task(id: task.id)?.id, task.id)
        XCTAssertNil(try store.task(id: UUID()))
    }

    // MARK: Changes

    func testSetQuadrantKeepsPositionInSameBoxAndGoesLastInNewBox() throws {
        let store = try makeStore()
        let task = try store.createOrganized(title: "x", domain: .work, quadrant: .now)
        try store.applyManualOrder([task])
        XCTAssertEqual(task.manualOrder, 0)
        try store.setQuadrant(task, .now)
        XCTAssertEqual(task.manualOrder, 0)
        let other = try store.createOrganized(title: "y", domain: .work, quadrant: .later)
        try store.setQuadrant(task, .later)
        XCTAssertEqual(other.manualOrder, 0)
        XCTAssertEqual(task.manualOrder, 1)
        XCTAssertEqual(task.quadrant, .later)
        try store.setQuadrant(task, .unclassified)
        XCTAssertNil(task.manualOrder)
    }

    func testSetDomainAwayFromHouseworkClearsRoom() throws {
        let store = try makeStore()
        let task = try store.createOrganized(title: "x", domain: .housework, room: .bathroom)
        try store.setDomain(task, .work)
        XCTAssertEqual(task.domain, .work)
        XCTAssertNil(task.room)
    }

    func testSetRoomIgnoredOutsideHousework() throws {
        let store = try makeStore()
        let work = try store.createOrganized(title: "x", domain: .work)
        try store.setRoom(work, .kitchen)
        XCTAssertNil(work.room)
        let home = try store.createOrganized(title: "y", domain: .housework)
        try store.setRoom(home, .laundry)
        XCTAssertEqual(home.room, .laundry)
        try store.setRoom(home, nil)
        XCTAssertNil(home.room)
    }

    func testApplyManualOrderNumbersFromZero() throws {
        let store = try makeStore()
        let a = try store.createOrganized(title: "a", domain: .work)
        let b = try store.createOrganized(title: "b", domain: .work)
        try store.applyManualOrder([b, a])
        XCTAssertEqual(b.manualOrder, 0)
        XCTAssertEqual(a.manualOrder, 1)
    }

    func testPlanSetsDate() throws {
        let store = try makeStore()
        let task = try store.createOrganized(title: "x", domain: .work)
        let day = Date(timeIntervalSince1970: 1_700_100_000)
        try store.plan(task, on: day)
        XCTAssertEqual(task.plannedDate, day)
    }

    func testExistingCreationPathsStayUnorganised() throws {
        let store = try makeStore()
        let task = try store.create(title: "ancien chemin", plannedDate: nil)
        XCTAssertEqual(task.domain, .other)
        XCTAssertEqual(task.quadrant, .unclassified)
    }
}
