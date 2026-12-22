import XCTest
import SwiftData
import TaskCore
@testable import AdaptationCore

final class DayEndRulesTests: XCTestCase {
    private let evening = friday(hoursAfter10: 10).addingTimeInterval(30 * 60) // 20:30
    private func pending(
        _ tasks: [TaskSnapshot], now: Date, trigger: Int = 20 * 60, memory: DayEndMemory = DayEndMemory()
    ) -> [String] {
        DayEndRules.pending(tasks: tasks, now: now, calendar: testCalendar, triggerMinute: trigger, memory: memory)
            .map(\.title)
    }

    // MARK: When

    func testTheEndOfDayIsTheProfileOneOrTwentyHundred() {
        XCTAssertEqual(DayEndRules.triggerMinute(bedtimeMinute: nil), 20 * 60)
        XCTAssertEqual(DayEndRules.triggerMinute(bedtimeMinute: 23 * 60), 22 * 60, "an hour before bed")
        XCTAssertEqual(DayEndRules.triggerMinute(bedtimeMinute: 23 * 60 + 50), 22 * 60 + 30, "not later than 22:30")
        XCTAssertEqual(DayEndRules.triggerMinute(bedtimeMinute: 19 * 60), 18 * 60)
        XCTAssertEqual(DayEndRules.triggerMinute(bedtimeMinute: 18 * 60 + 30), 18 * 60, "not earlier than 18:00")
        XCTAssertEqual(DayEndRules.triggerMinute(bedtimeMinute: 2 * 60), 20 * 60, "a bedtime after midnight is not read")
    }

    func testTodaysTasksAreOnlyAskedOnceTheEndOfDayHasCome() {
        let tasks = [snap("A")]
        XCTAssertEqual(pending(tasks, now: friday10), [], "10:00: the day is not over")
        XCTAssertEqual(pending(tasks, now: evening), ["A"], "20:30: end of day passed")
        XCTAssertEqual(pending(tasks, now: evening, trigger: 22 * 60), [], "the profile says later")
    }

    func testEarlierDaysAreAskedAtTheNextOpening() {
        let tasks = [snap("Yesterday", dayOffset: -1)]
        XCTAssertEqual(pending(tasks, now: friday10), ["Yesterday"])
    }

    func testTomorrowAndUnplannedTasksAreNeverAsked() {
        XCTAssertEqual(pending([snap("T", dayOffset: 1), snap("U", dayOffset: nil)], now: evening), [])
    }

    // MARK: Which

    func testDoneAndPutAsideTasksAreNotAsked() {
        let tasks = [snap("Done", state: .done), snap("Aside", replan: true), snap("Open")]
        XCTAssertEqual(pending(tasks, now: evening), ["Open"])
    }

    func testOldestDayFirstThenTheDayOrder() {
        let tasks = [
            snap("Today late", start: 18 * 60), snap("Today early", start: 9 * 60),
            snap("Old", dayOffset: -3), snap("Yesterday", dayOffset: -1)
        ]
        XCTAssertEqual(pending(tasks, now: evening), ["Old", "Yesterday", "Today early", "Today late"])
    }

    // MARK: Leave as it is

    func testALeftTaskStaysQuietUntilItsDayChanges() throws {
        let task = snap("A", dayOffset: -1)
        var memory = DayEndMemory()
        memory.leave(taskID: task.id, plannedDate: try XCTUnwrap(task.plannedDate))
        XCTAssertEqual(pending([task], now: evening, memory: memory), [])

        var moved = task
        moved.plannedDate = day(-2)
        XCTAssertEqual(pending([moved], now: evening, memory: memory), ["A"], "its day changed: it can come back")
    }

    func testTheMemorySurvivesEncodingAndForgetsGoneTasks() throws {
        var memory = DayEndMemory()
        let id = UUID()
        memory.leave(taskID: id, plannedDate: day(-1))
        memory.leave(taskID: UUID(), plannedDate: day(-1))
        let back = DayEndMemory.decode(memory.encoded())
        XCTAssertEqual(back, memory)
        XCTAssertTrue(back.isLeftAsIs(taskID: id, plannedDate: day(-1)))
        XCTAssertFalse(back.isLeftAsIs(taskID: id, plannedDate: day(0)))
        var pruned = back
        pruned.keepOnly([id])
        XCTAssertEqual(pruned.count, 1)
        XCTAssertEqual(DayEndMemory.decode(nil), DayEndMemory())
        XCTAssertEqual(DayEndMemory.decode(Data("garbage".utf8)), DayEndMemory())
    }

    // MARK: How many cards: 0, 1, more than 3

    func testTheLayoutForZeroOneAndManyTasks() {
        XCTAssertEqual(DayEndRules.layout(count: 0), .none)
        XCTAssertEqual(DayEndRules.layout(count: 1), .individual)
        XCTAssertEqual(DayEndRules.layout(count: 3), .individual)
        XCTAssertEqual(DayEndRules.layout(count: 4), .grouped)
        XCTAssertEqual(DayEndRules.layout(count: 12), .grouped)
    }
}

/// The controller: answers go through `TaskStore`, the last rescheduling can be undone, nothing counts "missed" tasks.
@MainActor
final class DayEndReviewTests: XCTestCase {
    private var saved: Data?

    private func makeReview(_ stores: Stores, now: Date) -> DayEndReview {
        DayEndReview(
            store: stores.tasks, loadMemory: { [unowned self] in self.saved }, saveMemory: { [unowned self] in self.saved = $0 },
            now: { now }, calendar: testCalendar)
    }

    private func add(_ stores: Stores, _ title: String, dayOffset: Int = -1) throws -> TaskItem {
        try stores.tasks.createOrganized(title: title, domain: .other, plannedDate: day(dayOffset))
    }

    func testNoTaskNoCard() throws {
        let stores = try Stores()
        let review = makeReview(stores, now: friday10)
        review.refresh(bedtimeMinute: nil)
        XCTAssertEqual(review.layout, .none)
        XCTAssertTrue(review.pending.isEmpty)
    }

    func testOneTaskOneCardThreeTasksThreeCardsFourTasksOneGroupedCard() throws {
        let stores = try Stores()
        let review = makeReview(stores, now: friday10)
        _ = try add(stores, "A")
        review.refresh(bedtimeMinute: nil)
        XCTAssertEqual(review.layout, .individual)
        XCTAssertEqual(review.pending.count, 1)
        _ = try add(stores, "B")
        _ = try add(stores, "C")
        review.refresh(bedtimeMinute: nil)
        XCTAssertEqual(review.layout, .individual)
        XCTAssertEqual(review.pending.count, 3)
        _ = try add(stores, "D")
        review.refresh(bedtimeMinute: nil)
        XCTAssertEqual(review.layout, .grouped)
        XCTAssertEqual(review.pending.count, 4)
    }

    func testPostponeMovesTheTaskAndCanBeUndone() throws {
        let stores = try Stores()
        let task = try add(stores, "A")
        let review = makeReview(stores, now: friday10)
        review.refresh(bedtimeMinute: nil)
        review.postpone(task, to: review.tomorrow())
        XCTAssertEqual(task.plannedDate, day(1))
        XCTAssertTrue(review.pending.isEmpty)
        XCTAssertTrue(review.canUndo)

        review.undoLastPostpone()
        XCTAssertEqual(task.plannedDate, day(-1))
        XCTAssertFalse(review.canUndo)
        review.refresh(bedtimeMinute: nil)
        XCTAssertEqual(review.pending.count, 1, "back as it was")
    }

    func testAPickedDayIsKeptAsTheStartOfThatDay() throws {
        let stores = try Stores()
        let task = try add(stores, "A")
        let review = makeReview(stores, now: friday10)
        review.refresh(bedtimeMinute: nil)
        review.postpone(task, to: day(4).addingTimeInterval(15 * 3600))
        XCTAssertEqual(task.plannedDate, day(4))
    }

    func testDeleteRemovesTheTask() throws {
        let stores = try Stores()
        let task = try add(stores, "A")
        let review = makeReview(stores, now: friday10)
        review.refresh(bedtimeMinute: nil)
        review.delete(task)
        XCTAssertTrue(try stores.tasks.allTasks().isEmpty)
        XCTAssertTrue(review.pending.isEmpty)
    }

    func testLeaveAsIsKeepsTheTaskAndDoesNotAskAgainEvenAfterARestart() throws {
        let stores = try Stores()
        let task = try add(stores, "A")
        let review = makeReview(stores, now: friday10)
        review.refresh(bedtimeMinute: nil)
        review.leaveAsIs(task)
        XCTAssertEqual(task.plannedDate, day(-1), "left exactly as it was")
        XCTAssertTrue(review.pending.isEmpty)

        let restarted = makeReview(stores, now: friday10.addingTimeInterval(86_400))
        restarted.refresh(bedtimeMinute: nil)
        XCTAssertTrue(restarted.pending.isEmpty)
        restarted.clearMemory()
        restarted.refresh(bedtimeMinute: nil)
        XCTAssertEqual(restarted.pending.count, 1)
    }

    func testTodaysTasksWaitForTheEndOfTheDay() throws {
        let stores = try Stores()
        _ = try add(stores, "A", dayOffset: 0)
        let morning = makeReview(stores, now: friday10)
        morning.refresh(bedtimeMinute: nil)
        XCTAssertTrue(morning.pending.isEmpty)
        let evening = makeReview(stores, now: friday(hoursAfter10: 11))
        evening.refresh(bedtimeMinute: nil)
        XCTAssertEqual(evening.pending.count, 1)
    }
}
