import XCTest
@testable import PlannerCore

final class NowNextFocusTests: XCTestCase {
    private func block(_ start: Int, _ minutes: Int, done: Bool = false, replan: Bool = false) -> PlannerBlock {
        PlannerBlock(
            title: "b\(start)", startMinute: start, durationMinutes: minutes, isDone: done, needsReplanning: replan)
    }

    func testRunningBlockIsNowAndTheRestIsNext() {
        let current = block(600, 45)
        let next = block(660, 20)
        let last = block(720, 40)
        let focus = NowNextFocus(blocks: [last, current, next], untimed: [UUID()], atMinute: 620)
        XCTAssertEqual(focus.nowID, current.id)
        XCTAssertEqual(focus.block, current)
        XCTAssertEqual(focus.minutesRemaining, 25)
        XCTAssertEqual(focus.upcoming, [next, last])
        XCTAssertEqual(focus.minutesUntilNext, 40)
        XCTAssertEqual(focus.transitionMinutes, 15)
    }

    func testWithoutRunningBlockTheFirstUntimedTaskIsNow() {
        let task = UUID()
        let focus = NowNextFocus(blocks: [block(660, 20)], untimed: [task, UUID()], atMinute: 620)
        XCTAssertEqual(focus.nowID, task)
        XCTAssertNil(focus.block)
        XCTAssertNil(focus.minutesRemaining)
        XCTAssertNil(focus.transitionMinutes)
        XCTAssertEqual(focus.minutesUntilNext, 40)
    }

    func testDoneAndPostponedBlocksAreNeitherNowNorNext() {
        let focus = NowNextFocus(
            blocks: [block(600, 45, done: true), block(610, 45, replan: true), block(660, 20, done: true)],
            untimed: [], atMinute: 620)
        XCTAssertNil(focus.nowID)
        XCTAssertTrue(focus.upcoming.isEmpty)
    }

    func testTransitionIsOnlyAShortFreeGap() {
        XCTAssertNil(NowNextFocus(blocks: [block(600, 60), block(660, 20)], untimed: [], atMinute: 620).transitionMinutes)
        XCTAssertNil(NowNextFocus(blocks: [block(600, 60), block(650, 20)], untimed: [], atMinute: 620).transitionMinutes)
        XCTAssertEqual(
            NowNextFocus(blocks: [block(600, 60), block(690, 20)], untimed: [], atMinute: 620).transitionMinutes, 30)
        XCTAssertNil(NowNextFocus(blocks: [block(600, 60), block(691, 20)], untimed: [], atMinute: 620).transitionMinutes)
    }

    func testAdjustedDurationNeverEndsInThePast() {
        let running = block(600, 45)
        XCTAssertEqual(NowNextFocus.adjustedDuration(of: running, by: 5, atMinute: 620), 50)
        XCTAssertEqual(NowNextFocus.adjustedDuration(of: running, by: -5, atMinute: 620), 40)
        // 40 minutes gone out of 45: shortening keeps the block as it is.
        XCTAssertEqual(NowNextFocus.adjustedDuration(of: running, by: -5, atMinute: 640), 45)
        XCTAssertEqual(NowNextFocus.adjustedDuration(of: block(600, 5), by: -5, atMinute: 590), 5)
    }

    func testLevelsShowMoreAndMore() {
        XCTAssertEqual(FocusLevel.allCases.map(\.dayLimit), [1, 6, nil])
    }

    func testVisibleIDsStartWithWhatComesNext() {
        let past = block(500, 30), running = block(600, 45), next = block(700, 30)
        let done = block(650, 10, done: true), aside = block(660, 10, replan: true)
        let untimed = UUID()
        let blocks = [next, past, running, done, aside]
        XCTAssertEqual(FocusLevel.low.visibleIDs(blocks: blocks, untimed: [untimed], atMinute: 620), [running.id])
        XCTAssertEqual(FocusLevel.low.visibleIDs(blocks: [past], untimed: [untimed], atMinute: 620), [untimed])
        XCTAssertEqual(
            FocusLevel.full.visibleIDs(blocks: blocks, untimed: [untimed], atMinute: 620),
            [past.id, running.id, next.id, untimed])
        let many = (0..<8).map { block(700 + $0 * 30, 20) }
        XCTAssertEqual(
            FocusLevel.gentle.visibleIDs(blocks: [past] + many, untimed: [untimed], atMinute: 620),
            Set(many.prefix(6).map(\.id)))
    }

    func testLowEnergyShowsOnlyTheFirstStepLeft() {
        XCTAssertEqual(FocusLevel.low.visibleSteps(isDone: [true, false, false]), [1])
        XCTAssertEqual(FocusLevel.low.visibleSteps(isDone: [true, true]), [])
        XCTAssertEqual(FocusLevel.gentle.visibleSteps(isDone: [true, false, false]), [0, 1, 2])
        XCTAssertEqual(FocusLevel.full.visibleSteps(isDone: []), [])
    }
}
