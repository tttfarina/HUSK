import XCTest
@testable import PlannerCore

final class PlannerLogicTests: XCTestCase {
    private typealias T = TestSupport

    // MARK: Snapping

    func testSnapRoundsToNearestFive() {
        XCTAssertEqual(PlannerLogic.snapped(0), 0)
        XCTAssertEqual(PlannerLogic.snapped(2), 0)
        XCTAssertEqual(PlannerLogic.snapped(3), 5)
        XCTAssertEqual(PlannerLogic.snapped(7), 5)
        XCTAssertEqual(PlannerLogic.snapped(8), 10)
        XCTAssertEqual(PlannerLogic.snapped(485), 485)
        XCTAssertEqual(PlannerLogic.snapped(1_437), 1_435)
    }

    func testSnapHandlesNegativesAndHalves() {
        XCTAssertEqual(PlannerLogic.snapped(-3), -5)
        XCTAssertEqual(PlannerLogic.snapped(-2), 0)
        XCTAssertEqual(PlannerLogic.snapped(-5), -5)
        // Exactly half a step rounds up.
        XCTAssertEqual(PlannerLogic.snapped(5, step: 10), 10)
        XCTAssertEqual(PlannerLogic.snapped(12, step: 0), 12)
    }

    func testMovedStartSnapsAndClamps() {
        let range = TimelineRange.default // 07:00 - 22:00
        XCTAssertEqual(PlannerLogic.movedStart(from: T.m(9), byMinutes: 13, duration: 30, in: range), T.m(9, 15))
        XCTAssertEqual(PlannerLogic.movedStart(from: T.m(9), byMinutes: -600, duration: 30, in: range), T.m(7))
        // Must keep the whole block inside the range: latest start for 30 min is 21:30.
        XCTAssertEqual(PlannerLogic.movedStart(from: T.m(21), byMinutes: 600, duration: 30, in: range), T.m(21, 30))
    }

    func testLatestStartStaysOnGridAndNeverBeforeRange() {
        let range = TimelineRange.default
        XCTAssertEqual(PlannerLogic.latestStart(duration: 17, in: range), 1_300) // 1320 - 17 = 1303 -> 1300
        // A block longer than the range starts at the beginning.
        XCTAssertEqual(PlannerLogic.latestStart(duration: 1_000, in: range), range.startMinute)
    }

    func testMaxDuration() {
        let range = TimelineRange.default
        XCTAssertEqual(PlannerLogic.maxDuration(startingAt: T.m(21), in: range), 60)
        XCTAssertEqual(PlannerLogic.maxDuration(startingAt: T.m(22), in: range), PlannerLogic.minDuration)
        XCTAssertEqual(PlannerLogic.maxDuration(startingAt: T.m(7), in: TimelineRange(startMinute: 0, endMinute: 1_440)), 600)
    }

    // MARK: Status, now and next

    func testStatusOfBlocks() {
        let b = T.block(start: T.m(10), duration: 60)
        XCTAssertEqual(PlannerLogic.status(of: b, atMinute: T.m(9)), .upcoming)
        XCTAssertEqual(PlannerLogic.status(of: b, atMinute: T.m(10)), .current)
        XCTAssertEqual(PlannerLogic.status(of: b, atMinute: T.m(10, 59)), .current)
        XCTAssertEqual(PlannerLogic.status(of: b, atMinute: T.m(11)), .upcoming) // end is exclusive; never "late"
        XCTAssertEqual(PlannerLogic.status(of: b, atMinute: nil), .upcoming)
        XCTAssertEqual(PlannerLogic.status(of: T.block(start: 0, duration: 30, done: true), atMinute: 10), .done)
        XCTAssertEqual(PlannerLogic.status(of: T.block(start: 0, duration: 30, replan: true), atMinute: 10), .toReplan)
    }

    func testDoneWinsOverToReplan() {
        let b = T.block(start: 0, duration: 30, done: true, replan: true)
        XCTAssertEqual(PlannerLogic.status(of: b, atMinute: 10), .done)
    }

    func testEmptyDayHasNothingNowOrNext() {
        XCTAssertEqual(PlannerLogic.snapshot(of: [], atMinute: T.m(12)), .empty)
    }

    func testSnapshotCurrentAndNext() {
        let a = T.block("a", start: T.m(9), duration: 60)
        let b = T.block("b", start: T.m(11), duration: 30)
        let c = T.block("c", start: T.m(14), duration: 30)
        let snap = PlannerLogic.snapshot(of: [c, b, a], atMinute: T.m(9, 40))
        XCTAssertEqual(snap.current?.title, "a")
        XCTAssertEqual(snap.minutesRemaining, 20)
        XCTAssertEqual(snap.next?.title, "b")
        XCTAssertEqual(snap.minutesUntilNext, 80)
    }

    func testSnapshotBetweenBlocksHasOnlyNext() {
        let a = T.block("a", start: T.m(9), duration: 60)
        let b = T.block("b", start: T.m(11), duration: 30)
        let snap = PlannerLogic.snapshot(of: [a, b], atMinute: T.m(10, 30))
        XCTAssertNil(snap.current)
        XCTAssertNil(snap.minutesRemaining)
        XCTAssertEqual(snap.next?.title, "b")
        XCTAssertEqual(snap.minutesUntilNext, 30)
    }

    func testSnapshotAfterLastBlockIsEmpty() {
        let a = T.block("a", start: T.m(9), duration: 60)
        XCTAssertEqual(PlannerLogic.snapshot(of: [a], atMinute: T.m(23)), .empty)
    }

    func testSnapshotIgnoresDoneAndToReplan() {
        let done = T.block("done", start: T.m(9), duration: 60, done: true)
        let skipped = T.block("skipped", start: T.m(9), duration: 60, replan: true)
        let later = T.block("later", start: T.m(15), duration: 30)
        let snap = PlannerLogic.snapshot(of: [done, skipped, later], atMinute: T.m(9, 30))
        XCTAssertNil(snap.current)
        XCTAssertEqual(snap.next?.title, "later")
    }

    func testSnapshotAtExactStartAndEnd() {
        let a = T.block("a", start: T.m(9), duration: 30)
        let b = T.block("b", start: T.m(9, 30), duration: 30)
        let atStart = PlannerLogic.snapshot(of: [a, b], atMinute: T.m(9))
        XCTAssertEqual(atStart.current?.title, "a")
        XCTAssertEqual(atStart.minutesRemaining, 30)
        let atBoundary = PlannerLogic.snapshot(of: [a, b], atMinute: T.m(9, 30))
        XCTAssertEqual(atBoundary.current?.title, "b") // back-to-back blocks: the next one takes over
        XCTAssertNil(atBoundary.next)
    }

    func testSnapshotWithOverlapPicksEarliestStartAsCurrent() {
        let a = T.block("a", start: T.m(9), duration: 60)
        let b = T.block("b", start: T.m(9, 30), duration: 60)
        let snap = PlannerLogic.snapshot(of: [b, a], atMinute: T.m(9, 45))
        XCTAssertEqual(snap.current?.title, "a")
        XCTAssertNil(snap.next)
    }

    func testSnapshotAtMidnight() {
        let late = T.block("late", start: T.m(23), duration: 60)
        let early = T.block("early", start: 0, duration: 30)
        XCTAssertEqual(PlannerLogic.snapshot(of: [late, early], atMinute: 0).current?.title, "early")
        XCTAssertEqual(PlannerLogic.snapshot(of: [late, early], atMinute: T.m(23, 59)).current?.title, "late")
        XCTAssertEqual(PlannerLogic.snapshot(of: [late], atMinute: 0).next?.title, "late")
    }

    func testClockGoingBackwardsFollowsTheClock() {
        // Stateless: asking at an earlier minute after a later one gives the earlier answer (clock set back, DST fall back).
        let a = T.block("a", start: T.m(2), duration: 60)
        let b = T.block("b", start: T.m(3), duration: 60)
        XCTAssertEqual(PlannerLogic.snapshot(of: [a, b], atMinute: T.m(3, 10)).current?.title, "b")
        let back = PlannerLogic.snapshot(of: [a, b], atMinute: T.m(2, 10))
        XCTAssertEqual(back.current?.title, "a")
        XCTAssertEqual(back.next?.title, "b")
        XCTAssertEqual(back.minutesUntilNext, 50)
    }

    // MARK: Midnight

    func testBlockAcrossMidnight() {
        let b = T.block("late", start: T.m(23, 30), duration: 60)
        XCTAssertEqual(b.endMinute, T.m(24, 30))
        XCTAssertEqual(b.visibleEndMinute, 1_440)
        XCTAssertEqual(b.spillMinutes, 30)
        let cont = PlannerLogic.continuation(of: b)
        XCTAssertEqual(cont?.startMinute, 0)
        XCTAssertEqual(cont?.durationMinutes, 30)
        XCTAssertEqual(cont?.id, b.id)
    }

    func testContinuationOfNormalBlockIsNil() {
        XCTAssertNil(PlannerLogic.continuation(of: T.block(start: T.m(23), duration: 60))) // ends exactly at midnight
        XCTAssertNil(PlannerLogic.continuation(of: T.block(start: T.m(9), duration: 30)))
    }

    func testContinuationIsCurrentJustAfterMidnight() {
        let b = T.block("late", start: T.m(23, 30), duration: 60)
        let cont = PlannerLogic.continuation(of: b)!
        let snap = PlannerLogic.snapshot(of: [cont], atMinute: 10)
        XCTAssertEqual(snap.current?.title, "late")
        XCTAssertEqual(snap.minutesRemaining, 20)
    }

    // MARK: Dates, time zones, clock changes

    func testMinuteOfDay() {
        XCTAssertEqual(PlannerLogic.minuteOfDay(T.date(2024, 3, 15, 0, 0), calendar: T.utc), 0)
        XCTAssertEqual(PlannerLogic.minuteOfDay(T.date(2024, 3, 15, 23, 59), calendar: T.utc), 1_439)
        XCTAssertEqual(PlannerLogic.minuteOfDay(T.date(2024, 3, 15, 8, 5, calendar: T.paris), calendar: T.paris), 485)
    }

    func testDateOnDayAtMinuteRoundTrips() {
        let day = T.day(2024, 3, 15, calendar: T.paris)
        let d = PlannerLogic.date(on: day, atMinute: T.m(8, 30), calendar: T.paris)
        XCTAssertEqual(PlannerLogic.minuteOfDay(d, calendar: T.paris), T.m(8, 30))
        XCTAssertEqual(T.paris.startOfDay(for: d), day)
    }

    func testMinute1440IsNextMidnight() {
        let day = T.day(2024, 3, 15)
        XCTAssertEqual(PlannerLogic.date(on: day, atMinute: 1_440, calendar: T.utc), T.day(2024, 3, 16))
    }

    func testBlockAtEightStaysAtEightOnSpringForwardDay() {
        // Paris: 2024-03-31 has 23 hours (02:00 -> 03:00).
        for dayNumber in [30, 31] {
            let day = T.day(2024, 3, dayNumber, calendar: T.paris)
            let d = PlannerLogic.date(on: day, atMinute: T.m(8), calendar: T.paris)
            XCTAssertEqual(PlannerLogic.minuteOfDay(d, calendar: T.paris), T.m(8), "day \(dayNumber)")
        }
    }

    func testBlockAtEightStaysAtEightOnFallBackDay() {
        // Paris: 2024-10-27 has 25 hours (03:00 -> 02:00).
        let day = T.day(2024, 10, 27, calendar: T.paris)
        let d = PlannerLogic.date(on: day, atMinute: T.m(8), calendar: T.paris)
        XCTAssertEqual(PlannerLogic.minuteOfDay(d, calendar: T.paris), T.m(8))
    }

    func testSkippedTimeMovesForwardNotBackward() {
        // 02:30 does not exist on 2024-03-31 in Paris.
        let day = T.day(2024, 3, 31, calendar: T.paris)
        let d = PlannerLogic.date(on: day, atMinute: T.m(2, 30), calendar: T.paris)
        XCTAssertGreaterThanOrEqual(PlannerLogic.minuteOfDay(d, calendar: T.paris), T.m(3))
        XCTAssertEqual(T.paris.startOfDay(for: d), day)
    }

    func testNextDayAcrossClockChanges() {
        let spring = T.day(2024, 3, 30, calendar: T.paris)
        XCTAssertEqual(PlannerLogic.nextDay(after: spring, calendar: T.paris), T.day(2024, 3, 31, calendar: T.paris))
        let beforeFall = T.day(2024, 10, 26, calendar: T.paris)
        XCTAssertEqual(PlannerLogic.nextDay(after: beforeFall, calendar: T.paris), T.day(2024, 10, 27, calendar: T.paris))
        XCTAssertEqual(PlannerLogic.nextDay(after: T.day(2024, 10, 27, calendar: T.paris), calendar: T.paris),
                       T.day(2024, 10, 28, calendar: T.paris))
    }

    func testNextDayFromLateEveningAndMonthEnd() {
        XCTAssertEqual(PlannerLogic.nextDay(after: T.date(2024, 12, 31, 23, 59), calendar: T.utc), T.day(2025, 1, 1))
        XCTAssertEqual(PlannerLogic.previousDay(before: T.date(2025, 1, 1, 0, 0), calendar: T.utc), T.day(2024, 12, 31))
    }

    func testReplanTargetIsTomorrowOfNow() {
        let now = T.date(2024, 3, 15, 22, 45)
        XCTAssertEqual(PlannerLogic.replanTargetDay(now: now, calendar: T.utc), T.day(2024, 3, 16))
        let justAfterMidnight = T.date(2024, 3, 16, 0, 5)
        XCTAssertEqual(PlannerLogic.replanTargetDay(now: justAfterMidnight, calendar: T.utc), T.day(2024, 3, 17))
    }

    func testFallBackDayHasTwoTwoThirtyButSameMinuteOfDay() {
        // 02:30 happens twice on 2024-10-27 in Paris; both read as minute 150 (the marker jumps back by an hour).
        let first = Date(timeIntervalSince1970: 1_729_989_000)  // 2024-10-27 00:30 UTC = 02:30 CEST
        let second = first.addingTimeInterval(3_600)            // 01:30 UTC = 02:30 CET
        XCTAssertEqual(PlannerLogic.minuteOfDay(first, calendar: T.paris), 150)
        XCTAssertEqual(PlannerLogic.minuteOfDay(second, calendar: T.paris), 150)
    }

    // MARK: Default start

    func testDefaultStartRoundsUpToQuarter() {
        XCTAssertEqual(PlannerLogic.roundedUpToQuarter(0), 0)
        XCTAssertEqual(PlannerLogic.roundedUpToQuarter(1), 15)
        XCTAssertEqual(PlannerLogic.roundedUpToQuarter(15), 15)
        XCTAssertEqual(PlannerLogic.roundedUpToQuarter(T.m(9, 46)), T.m(10))
    }

    func testDefaultStartOnEmptyDayToday() {
        let start = PlannerLogic.defaultStart(existing: [], nowMinute: T.m(9, 7), duration: 30, in: .default)
        XCTAssertEqual(start, T.m(9, 15))
    }

    func testDefaultStartOnOtherDayUsesRangeStart() {
        XCTAssertEqual(PlannerLogic.defaultStart(existing: [], nowMinute: nil, duration: 30, in: .default), T.m(7))
    }

    func testDefaultStartBeforeRangeUsesRangeStart() {
        XCTAssertEqual(PlannerLogic.defaultStart(existing: [], nowMinute: T.m(5), duration: 30, in: .default), T.m(7))
    }

    func testDefaultStartSkipsBusyTime() {
        let busy = T.block(start: T.m(9), duration: 60)
        let start = PlannerLogic.defaultStart(existing: [busy], nowMinute: T.m(9, 5), duration: 30, in: .default)
        XCTAssertEqual(start, T.m(10))
    }

    func testDefaultStartIgnoresDoneAndSkippedBlocks() {
        let done = T.block(start: T.m(9), duration: 60, done: true)
        let skipped = T.block(start: T.m(9), duration: 60, replan: true)
        XCTAssertEqual(PlannerLogic.defaultStart(existing: [done, skipped], nowMinute: T.m(9), duration: 30, in: .default), T.m(9))
    }

    func testDefaultStartFitsBetweenBlocks() {
        let a = T.block(start: T.m(9), duration: 30)
        let b = T.block(start: T.m(10), duration: 30)
        XCTAssertEqual(PlannerLogic.defaultStart(existing: [a, b], nowMinute: T.m(9), duration: 30, in: .default), T.m(9, 30))
    }

    func testDefaultStartLateInTheDayStaysInsideRangeAndNeverBlocks() {
        let start = PlannerLogic.defaultStart(existing: [], nowMinute: T.m(21, 50), duration: 30, in: .default)
        XCTAssertEqual(start, T.m(21, 30)) // clamped so the block ends at 22:00
    }

    func testDefaultStartWhenEverythingIsBusyStillReturnsAStart() {
        let wall = T.block(start: T.m(7), duration: 900)
        let start = PlannerLogic.defaultStart(existing: [wall], nowMinute: T.m(9), duration: 30, in: .default)
        XCTAssertTrue(TimelineRange.default.contains(start))
    }

    // MARK: Day progress

    func testDayProgress() {
        let range = TimelineRange.default
        XCTAssertEqual(PlannerLogic.dayProgress(atMinute: 0, in: range), 0)
        XCTAssertEqual(PlannerLogic.dayProgress(atMinute: T.m(7), in: range), 0)
        XCTAssertEqual(PlannerLogic.dayProgress(atMinute: T.m(14, 30), in: range), 0.5, accuracy: 0.0001)
        XCTAssertEqual(PlannerLogic.dayProgress(atMinute: T.m(23), in: range), 1)
    }

    // MARK: Order

    func testSortedIsChronologicalAndStable() {
        let x = T.block("b", start: T.m(9), duration: 30)
        let y = T.block("a", start: T.m(9), duration: 30)
        let z = T.block("z", start: T.m(8), duration: 30)
        let long = T.block("long", start: T.m(9), duration: 90)
        XCTAssertEqual(PlannerLogic.sorted([x, long, y, z]).map(\.title), ["z", "a", "b", "long"])
    }

    func testOverlapRules() {
        let a = T.block(start: T.m(9), duration: 60)
        XCTAssertTrue(a.overlaps(T.block(start: T.m(9, 30), duration: 60)))
        XCTAssertFalse(a.overlaps(T.block(start: T.m(10), duration: 60))) // touching is not overlapping
        XCTAssertFalse(a.overlaps(T.block(start: T.m(8), duration: 60)))
        XCTAssertTrue(a.overlaps(T.block(start: T.m(9, 10), duration: 10))) // contained
    }
}
