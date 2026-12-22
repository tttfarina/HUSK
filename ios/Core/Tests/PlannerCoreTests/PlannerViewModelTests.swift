import XCTest
import SwiftData
import TaskCore
@testable import PlannerCore

@MainActor
final class PlannerViewModelTests: XCTestCase {
    private typealias T = TestSupport

    private var container: ModelContainer!
    private var store: TaskStore!
    private var clock = T.date(2024, 3, 15, 10, 7) // Friday 10:07 UTC
    private let calendar = T.utc

    override func setUp() async throws {
        container = try ModelContainer(
            for: TaskItem.self, TaskStep.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        store = TaskStore(context: container.mainContext, now: { [unowned self] in self.clock })
    }

    private func makeModel() -> PlannerViewModel {
        PlannerViewModel(store: store, now: { [unowned self] in self.clock }, calendar: calendar)
    }

    // MARK: Empty day

    func testEmptyDay() {
        let model = makeModel()
        XCTAssertTrue(model.blocks.isEmpty)
        XCTAssertTrue(model.isToday)
        XCTAssertEqual(model.snapshot(at: clock), .empty)
        XCTAssertFalse(model.showsReplanList)
        XCTAssertEqual(model.visibleRange, .default)
    }

    // MARK: Day list (the "Day" tab)

    func testDayTasksListsBlocksAndFreeTasksOfTheSelectedDay() throws {
        let model = makeModel()
        let day = T.day(2024, 3, 15)
        try store.createBlock(title: "Block", plannedDate: day, startMinute: 600, minutes: 30, iconRaw: nil, colorRaw: nil)
        try store.create(title: "Anytime", plannedDate: day)
        try store.create(title: "Tomorrow", plannedDate: T.day(2024, 3, 16))
        try store.create(title: "Unplanned", plannedDate: nil)
        model.reload()
        XCTAssertEqual(Set(model.dayTasks.map(\.title)), ["Block", "Anytime"])
    }

    func testShowDayJumpsToAnyDayAndReloads() throws {
        let model = makeModel()
        try store.create(title: "Later", plannedDate: T.day(2024, 3, 18))
        model.reload()
        XCTAssertTrue(model.dayTasks.isEmpty)
        model.show(day: T.date(2024, 3, 18, 15, 30))
        XCTAssertEqual(model.selectedDay, T.day(2024, 3, 18))
        XCTAssertEqual(model.dayTasks.map(\.title), ["Later"])
        XCTAssertFalse(model.isToday)
    }

    // MARK: Create

    func testAddBlockAppearsOnSelectedDay() {
        let model = makeModel()
        XCTAssertTrue(model.addBlock(title: "  Courses ", startMinute: T.m(14), duration: 45, icon: .shopping, color: .green))
        XCTAssertEqual(model.blocks.count, 1)
        let block = model.blocks[0]
        XCTAssertEqual(block.title, "Courses")
        XCTAssertEqual(block.startMinute, T.m(14))
        XCTAssertEqual(block.durationMinutes, 45)
        XCTAssertEqual(block.icon, .shopping)
        XCTAssertEqual(block.color, .green)
    }

    func testAddBlockRefusesEmptyTitleAndLeavesDataAlone() {
        let model = makeModel()
        XCTAssertFalse(model.addBlock(title: "   ", startMinute: T.m(9), duration: 30, icon: .task, color: .blue))
        XCTAssertEqual(model.lastError, .emptyTitle)
        XCTAssertTrue(model.blocks.isEmpty)
        XCTAssertFalse(model.saveFailed)
    }

    func testAddBlockRefusesBadDurationAndBadStart() {
        let model = makeModel()
        XCTAssertFalse(model.addBlock(title: "x", startMinute: T.m(9), duration: 0, icon: .task, color: .blue))
        XCTAssertEqual(model.lastError, .invalidDuration)
        XCTAssertFalse(model.addBlock(title: "x", startMinute: 1_440, duration: 30, icon: .task, color: .blue))
        XCTAssertEqual(model.lastError, .invalidStart)
        XCTAssertFalse(model.addBlock(title: "x", startMinute: -1, duration: 30, icon: .task, color: .blue))
        XCTAssertTrue(model.blocks.isEmpty)
    }

    func testSuggestedStartIsNextFreeQuarter() {
        let model = makeModel()
        XCTAssertEqual(model.suggestedStart(at: clock), T.m(10, 15))
        model.addBlock(title: "busy", startMinute: T.m(10, 15), duration: 30, icon: .task, color: .blue)
        XCTAssertEqual(model.suggestedStart(at: clock), T.m(10, 45))
    }

    func testBlocksOnlyShowOnTheirOwnDay() {
        let model = makeModel()
        model.addBlock(title: "today", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        model.showNextDay()
        XCTAssertTrue(model.blocks.isEmpty)
        XCTAssertFalse(model.isToday)
        model.addBlock(title: "tomorrow", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        XCTAssertEqual(model.blocks.map(\.title), ["tomorrow"])
        model.showToday()
        XCTAssertEqual(model.blocks.map(\.title), ["today"])
        model.showPreviousDay()
        XCTAssertTrue(model.blocks.isEmpty)
    }

    func testNoNowOnOtherDays() {
        let model = makeModel()
        model.addBlock(title: "now", startMinute: T.m(10), duration: 30, icon: .task, color: .blue)
        XCTAssertEqual(model.snapshot(at: clock).current?.title, "now")
        model.showNextDay()
        XCTAssertNil(model.nowMinute(at: clock))
        XCTAssertEqual(model.snapshot(at: clock), .empty)
    }

    // MARK: Edit and move

    func testUpdateBlockChangesTimeAndDuration() throws {
        let model = makeModel()
        model.addBlock(title: "a", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        let id = model.blocks[0].id
        XCTAssertTrue(model.updateBlock(id: id, title: "b", startMinute: T.m(11, 20), duration: 50, icon: .rest, color: .pink))
        let block = try XCTUnwrap(model.blocks.first)
        XCTAssertEqual(block.id, id)
        XCTAssertEqual(block.title, "b")
        XCTAssertEqual(block.startMinute, T.m(11, 20))
        XCTAssertEqual(block.durationMinutes, 50)
        XCTAssertEqual(block.icon, .rest)
    }

    func testMoveSnapsToFiveMinutes() {
        let model = makeModel()
        model.addBlock(title: "a", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        let id = model.blocks[0].id
        XCTAssertTrue(model.move(id: id, byMinutes: 22))
        XCTAssertEqual(model.blocks[0].startMinute, T.m(9, 20))
        XCTAssertTrue(model.move(id: id, byMinutes: -3))
        XCTAssertEqual(model.blocks[0].startMinute, T.m(9, 15))
    }

    func testMoveStaysInsideVisibleHours() {
        let model = makeModel()
        model.addBlock(title: "a", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        let id = model.blocks[0].id
        model.move(id: id, byMinutes: 5_000)
        XCTAssertEqual(model.blocks[0].startMinute, T.m(21, 30))
        model.move(id: id, byMinutes: -5_000)
        XCTAssertEqual(model.blocks[0].startMinute, T.m(7))
    }

    func testMoveOfUnknownBlockDoesNothing() {
        let model = makeModel()
        XCTAssertFalse(model.move(id: UUID(), byMinutes: 10))
    }

    func testOverlapIsAllowedAndReported() {
        let model = makeModel()
        model.addBlock(title: "a", startMinute: T.m(9), duration: 60, icon: .task, color: .blue)
        model.addBlock(title: "b", startMinute: T.m(9, 30), duration: 60, icon: .task, color: .blue)
        XCTAssertEqual(model.blocks.count, 2)
        XCTAssertEqual(model.overlappingIDs.count, 2)
        let placements = ColumnLayout.place(model.blocks)
        XCTAssertEqual(Set(placements.values.map(\.column)), [0, 1])
    }

    // MARK: Existing tasks

    func testTaskWithoutStartIsPlaceable() throws {
        let existing = try store.create(title: "Ranger", estimatedMinutes: 20, plannedDate: nil)
        _ = try store.create(title: "Déjà fait", estimatedMinutes: 10, plannedDate: nil)
        let model = makeModel()
        XCTAssertEqual(model.placeable.count, 2)
        XCTAssertTrue(model.blocks.isEmpty)
        XCTAssertTrue(model.place(existing, at: clock))
        XCTAssertEqual(model.blocks.count, 1)
        XCTAssertEqual(model.blocks[0].id, existing.id)
        XCTAssertEqual(model.blocks[0].durationMinutes, 20)
        XCTAssertEqual(model.blocks[0].startMinute, T.m(10, 15))
        XCTAssertEqual(model.placeable.count, 1)
    }

    func testDoneTaskWithoutStartIsNotPlaceable() throws {
        let task = try store.create(title: "fait", estimatedMinutes: 10, plannedDate: nil)
        try store.setState(task, .done)
        XCTAssertTrue(makeModel().placeable.isEmpty)
    }

    func testTaskPlannedTodayWithoutStartIsPlaceableNotABlock() throws {
        _ = try store.createFromNote(text: "idée")
        let model = makeModel()
        XCTAssertTrue(model.blocks.isEmpty)
        XCTAssertEqual(model.placeable.count, 1)
    }

    // MARK: Old data (migration safety)

    func testTaskWithoutPlannerFieldsReadsWithDefaults() throws {
        let task = try store.create(title: "ancienne", estimatedMinutes: 15, plannedDate: clock)
        XCTAssertNil(task.startMinuteOfDay)
        XCTAssertNil(task.blockIconRaw)
        XCTAssertNil(task.blockColorRaw)
        XCTAssertFalse(task.needsReplanning)
        XCTAssertFalse(task.isPlannerBlock)
        XCTAssertNil(task.plannerBlock)
        XCTAssertEqual(task.blockIcon, .default)
        XCTAssertEqual(task.blockColor, .default)
    }

    func testUnknownIconAndColourFallBackToDefaults() throws {
        let block = try store.createBlock(
            title: "x", plannedDate: clock, startMinute: T.m(9), minutes: 30, iconRaw: "unicorn", colorRaw: "red")
        XCTAssertEqual(block.blockIcon, .default)
        XCTAssertEqual(block.blockColor, .default)
        XCTAssertNotNil(block.plannerBlock)
    }

    func testImpossibleStartMinuteIsNotABlock() throws {
        let task = try store.create(title: "x", estimatedMinutes: 15, plannedDate: clock)
        task.startMinuteOfDay = 5_000
        XCTAssertNil(task.plannerBlock)
    }

    // MARK: Done and "not today"

    func testDoneAndUndone() {
        let model = makeModel()
        model.addBlock(title: "a", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        let id = model.blocks[0].id
        model.toggleDone(id: id)
        XCTAssertTrue(model.blocks[0].isDone)
        XCTAssertEqual(model.status(of: model.blocks[0], at: clock), .done)
        model.toggleDone(id: id)
        XCTAssertFalse(model.blocks[0].isDone)
    }

    func testSkipTodayMovesToReplanListWithoutDeleting() {
        let model = makeModel()
        model.addBlock(title: "a", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        let id = model.blocks[0].id
        model.skipToday(id: id)
        XCTAssertEqual(model.blocks.count, 1)
        XCTAssertEqual(model.status(of: model.blocks[0], at: clock), .toReplan)
        XCTAssertEqual(model.toReplan.map(\.id), [id])
        XCTAssertTrue(model.showsReplanList)
        XCTAssertEqual(model.snapshot(at: clock), .empty)
    }

    func testRestoreBringsBlockBack() {
        let model = makeModel()
        model.addBlock(title: "a", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        let id = model.blocks[0].id
        model.skipToday(id: id)
        model.restore(id: id)
        XCTAssertTrue(model.toReplan.isEmpty)
        XCTAssertEqual(model.status(of: model.blocks[0], at: clock), .upcoming)
    }

    func testMarkingDoneClearsToReplan() {
        let model = makeModel()
        model.addBlock(title: "a", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        let id = model.blocks[0].id
        model.skipToday(id: id)
        model.toggleDone(id: id)
        XCTAssertTrue(model.toReplan.isEmpty)
        XCTAssertEqual(model.blocks[0].needsReplanning, false)
    }

    func testEditingTimeOfSkippedBlockReplansIt() {
        let model = makeModel()
        model.addBlock(title: "a", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        let id = model.blocks[0].id
        model.skipToday(id: id)
        model.updateBlock(id: id, title: "a", startMinute: T.m(16), duration: 30, icon: .task, color: .blue)
        XCTAssertTrue(model.toReplan.isEmpty)
    }

    // MARK: Replan to tomorrow

    func testMoveReplanListToTomorrowMovesEverythingInOneGo() {
        let model = makeModel()
        model.addBlock(title: "a", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        model.addBlock(title: "b", startMinute: T.m(13, 30), duration: 45, icon: .home, color: .teal)
        model.addBlock(title: "stays", startMinute: T.m(18), duration: 30, icon: .task, color: .blue)
        for block in model.blocks where block.title != "stays" { model.skipToday(id: block.id) }
        XCTAssertEqual(model.toReplan.count, 2)

        XCTAssertTrue(model.moveReplanListToTomorrow())
        XCTAssertTrue(model.toReplan.isEmpty)
        XCTAssertEqual(model.blocks.map(\.title), ["stays"])

        model.showNextDay()
        XCTAssertEqual(model.blocks.map(\.title), ["a", "b"])
        XCTAssertEqual(model.blocks.map(\.startMinute), [T.m(9), T.m(13, 30)]) // same time of day
        XCTAssertEqual(model.blocks.map(\.durationMinutes), [30, 45])
        XCTAssertEqual(model.blocks.map(\.needsReplanning), [false, false])
        XCTAssertEqual(model.blocks[1].icon, .home)
    }

    func testReplanListIncludesEarlierDaysAndTargetsTomorrowOfToday() {
        let model = makeModel()
        model.showPreviousDay() // Thursday
        model.addBlock(title: "yesterday", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        model.skipToday(id: model.blocks[0].id)
        model.showToday()
        XCTAssertEqual(model.toReplan.map(\.title), ["yesterday"])

        model.moveReplanListToTomorrow()
        model.showNextDay() // Saturday
        XCTAssertEqual(model.blocks.map(\.title), ["yesterday"])
    }

    func testReplanListIgnoresFutureDays() {
        let model = makeModel()
        model.showNextDay()
        model.addBlock(title: "later", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        model.skipToday(id: model.blocks[0].id)
        XCTAssertTrue(model.toReplan.isEmpty)
    }

    func testMoveReplanListWithNothingToMoveIsHarmless() {
        let model = makeModel()
        XCTAssertTrue(model.moveReplanListToTomorrow())
    }

    func testDismissReplanListKeepsBlocks() {
        let model = makeModel()
        model.addBlock(title: "a", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        model.skipToday(id: model.blocks[0].id)
        model.dismissReplanList()
        XCTAssertFalse(model.showsReplanList)
        XCTAssertEqual(model.blocks.count, 1)
        XCTAssertEqual(model.toReplan.count, 1)
    }

    func testReplanAcrossSpringForwardKeepsEightOClock() {
        clock = T.date(2024, 3, 30, 21, 0, calendar: T.paris)
        let model = PlannerViewModel(store: store, now: { [unowned self] in self.clock }, calendar: T.paris)
        model.addBlock(title: "tôt", startMinute: T.m(8), duration: 30, icon: .task, color: .blue)
        model.skipToday(id: model.blocks[0].id)
        model.moveReplanListToTomorrow()
        model.showNextDay() // 2024-03-31, 23-hour day
        XCTAssertEqual(model.blocks.first?.startMinute, T.m(8))
        let date = model.date(atMinute: T.m(8))
        XCTAssertEqual(PlannerLogic.minuteOfDay(date, calendar: T.paris), T.m(8))
    }

    // MARK: Deletion with undo

    func testDeleteCanBeUndone() {
        let model = makeModel()
        model.addBlock(title: "a", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        let id = model.blocks[0].id
        model.requestDelete(id: id)
        XCTAssertTrue(model.blocks.isEmpty)
        XCTAssertEqual(model.pendingDeletionID, id)
        model.undoDelete()
        XCTAssertEqual(model.blocks.count, 1)
        XCTAssertNil(model.pendingDeletionID)
    }

    func testDeleteIsCommittedAfterwards() throws {
        let model = makeModel()
        model.addBlock(title: "a", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        model.requestDelete(id: model.blocks[0].id)
        model.commitPendingDeletion()
        XCTAssertTrue(model.blocks.isEmpty)
        XCTAssertNil(model.pendingDeletionID)
        XCTAssertTrue(try store.allTasks().isEmpty)
    }

    func testSecondDeletionCommitsTheFirst() throws {
        let model = makeModel()
        model.addBlock(title: "a", startMinute: T.m(9), duration: 30, icon: .task, color: .blue)
        model.addBlock(title: "b", startMinute: T.m(11), duration: 30, icon: .task, color: .blue)
        let first = model.blocks[0].id
        let second = model.blocks[1].id
        model.requestDelete(id: first)
        model.requestDelete(id: second)
        XCTAssertEqual(try store.allTasks().count, 1)
        XCTAssertEqual(model.pendingDeletionID, second)
        model.undoDelete()
        XCTAssertEqual(model.blocks.map(\.id), [second])
    }

    // MARK: Hours

    func testVisibleRangeWidensForEarlyBlock() {
        let model = makeModel()
        model.addBlock(title: "tôt", startMinute: T.m(5, 30), duration: 30, icon: .task, color: .blue)
        XCTAssertEqual(model.visibleRange.startMinute, T.m(5))
    }

    func testBaseRangeFromProfileIsUsed() {
        let model = makeModel()
        model.baseRange = TimelineRange.fromProfile(wakeMinute: T.m(6), sleepMinute: T.m(23))
        XCTAssertEqual(model.visibleRange, TimelineRange(startMinute: T.m(6), endMinute: T.m(23)))
    }

    // MARK: Clock

    func testMidnightChangesToday() {
        clock = T.date(2024, 3, 15, 23, 59)
        let model = makeModel()
        XCTAssertEqual(model.nowMinute(at: clock), 1_439)
        clock = T.date(2024, 3, 16, 0, 0)
        XCTAssertNil(model.nowMinute(at: clock)) // the model still shows the 15th until the person navigates
        model.showToday()
        XCTAssertEqual(model.nowMinute(at: clock), 0)
    }
}
