import XCTest
@testable import PlannerCore

final class TimelineTests: XCTestCase {
    private typealias T = TestSupport

    // MARK: Range

    func testRangeAlignsToWholeHours() {
        let r = TimelineRange(startMinute: T.m(7, 30), endMinute: T.m(21, 10))
        XCTAssertEqual(r.startMinute, T.m(7))
        XCTAssertEqual(r.endMinute, T.m(22))
        XCTAssertEqual(r.hourStarts.first, T.m(7))
        XCTAssertEqual(r.hourStarts.last, T.m(21))
        XCTAssertEqual(r.hourStarts.count, 15)
    }

    func testRangeIsSanitised() {
        let backwards = TimelineRange(startMinute: T.m(20), endMinute: T.m(8))
        XCTAssertEqual(backwards.durationMinutes, 60)
        let outside = TimelineRange(startMinute: -50, endMinute: 5_000)
        XCTAssertEqual(outside.startMinute, 0)
        XCTAssertEqual(outside.endMinute, 1_440)
        let late = TimelineRange(startMinute: 1_439, endMinute: 1_440)
        XCTAssertEqual(late.startMinute, 1_380)
        XCTAssertEqual(late.endMinute, 1_440)
    }

    func testProfileRangeUsedWhenValid() {
        let r = TimelineRange.fromProfile(wakeMinute: T.m(6, 30), sleepMinute: T.m(23))
        XCTAssertEqual(r, TimelineRange(startMinute: T.m(6), endMinute: T.m(23)))
    }

    func testProfileRangeDefaultsWhenEmpty() {
        XCTAssertEqual(TimelineRange.fromProfile(wakeMinute: nil, sleepMinute: nil), .default)
        XCTAssertEqual(TimelineRange.default.startMinute, T.m(7))
        XCTAssertEqual(TimelineRange.default.endMinute, T.m(22))
    }

    func testProfileRangeWithOnlyOneValue() {
        XCTAssertEqual(TimelineRange.fromProfile(wakeMinute: T.m(9), sleepMinute: nil),
                       TimelineRange(startMinute: T.m(9), endMinute: T.m(22)))
        XCTAssertEqual(TimelineRange.fromProfile(wakeMinute: nil, sleepMinute: T.m(23)),
                       TimelineRange(startMinute: T.m(7), endMinute: T.m(23)))
    }

    func testBedtimeAfterMidnightEndsTimelineAtMidnight() {
        let r = TimelineRange.fromProfile(wakeMinute: T.m(8), sleepMinute: T.m(0, 30))
        XCTAssertEqual(r, TimelineRange(startMinute: T.m(8), endMinute: 1_440))
    }

    func testProfileRangeTooShortOrInvalidFallsBackToDefault() {
        XCTAssertEqual(TimelineRange.fromProfile(wakeMinute: T.m(10), sleepMinute: T.m(11)), .default)
        XCTAssertEqual(TimelineRange.fromProfile(wakeMinute: 5_000, sleepMinute: nil), .default)
        XCTAssertEqual(TimelineRange.fromProfile(wakeMinute: T.m(23), sleepMinute: nil), .default)
    }

    func testCoveringWidensForEarlyAndLateBlocks() {
        let early = T.block(start: T.m(5, 30), duration: 30)
        let late = T.block(start: T.m(22, 30), duration: 45)
        let r = TimelineRange.default.covering([early, late])
        XCTAssertEqual(r.startMinute, T.m(5))
        XCTAssertEqual(r.endMinute, T.m(24))
    }

    func testCoveringWithoutBlocksKeepsRange() {
        XCTAssertEqual(TimelineRange.default.covering([]), .default)
    }

    func testCoveringBlockAcrossMidnightIsCutAtMidnight() {
        let b = T.block(start: T.m(23, 30), duration: 120)
        XCTAssertEqual(TimelineRange.default.covering([b]).endMinute, 1_440)
    }

    // MARK: Geometry

    private func geometry(ppm: Double = 1) -> TimelineGeometry {
        TimelineGeometry(range: TimelineRange(startMinute: T.m(8), endMinute: T.m(20)), pointsPerMinute: ppm)
    }

    func testPositionIsRelativeToRangeStart() {
        let g = geometry(ppm: 1.5)
        XCTAssertEqual(g.y(forMinute: T.m(8)), 0)
        XCTAssertEqual(g.y(forMinute: T.m(9)), 90)
        XCTAssertEqual(g.y(forMinute: T.m(20)), g.totalHeight)
        XCTAssertEqual(g.totalHeight, 12 * 60 * 1.5)
    }

    func testPositionIsClamped() {
        let g = geometry()
        XCTAssertEqual(g.y(forMinute: 0), 0)
        XCTAssertEqual(g.y(forMinute: 1_400), g.totalHeight)
    }

    func testHeightIsProportionalToDuration() {
        let g = geometry(ppm: 2)
        XCTAssertEqual(g.proportionalHeight(forMinutes: 30), 60)
        XCTAssertEqual(g.proportionalHeight(forMinutes: 60), 2 * g.proportionalHeight(forMinutes: 30))
        XCTAssertEqual(g.proportionalHeight(forMinutes: -5), 0)
    }

    func testDisplayHeightHasTouchTargetMinimum() {
        let g = geometry(ppm: 1)
        XCTAssertEqual(g.displayHeight(forMinutes: 10), 44)
        XCTAssertEqual(g.displayHeight(forMinutes: 15), 44)
        XCTAssertEqual(g.displayHeight(forMinutes: 90), 90)
    }

    func testMinuteForYRoundTripsAndClamps() {
        let g = geometry(ppm: 1.2)
        XCTAssertEqual(g.minute(forY: g.y(forMinute: T.m(13, 25))), T.m(13, 25))
        XCTAssertEqual(g.minute(forY: -100), T.m(8))
        XCTAssertEqual(g.minute(forY: 100_000), T.m(20))
    }

    func testDragTranslationToMinutes() {
        let g = geometry(ppm: 2)
        XCTAssertEqual(g.minutes(forPoints: 60), 30)
        XCTAssertEqual(g.minutes(forPoints: -61), -31)
        XCTAssertEqual(g.minutes(forPoints: 0), 0)
    }

    func testMarkerOnlyInsideRange() {
        let g = geometry()
        XCTAssertNil(g.markerY(atMinute: T.m(7, 59)))
        XCTAssertEqual(g.markerY(atMinute: T.m(8)), 0)
        XCTAssertNotNil(g.markerY(atMinute: T.m(19, 59)))
        XCTAssertNil(g.markerY(atMinute: T.m(21)))
        XCTAssertNil(g.markerY(atMinute: 0)) // midnight when the day starts at 08:00
    }

    func testZeroScaleDoesNotDivideByZero() {
        let g = TimelineGeometry(range: .default, pointsPerMinute: 0)
        XCTAssertGreaterThan(g.pointsPerMinute, 0)
        _ = g.minute(forY: 10)
    }

    // MARK: Columns

    private func placement(_ blocks: [PlannerBlock]) -> [UUID: ColumnPlacement] { ColumnLayout.place(blocks) }

    func testNoOverlapMeansFullWidth() {
        let a = T.block(start: T.m(9), duration: 60)
        let b = T.block(start: T.m(10), duration: 60) // touches a, does not overlap
        let p = placement([a, b])
        XCTAssertEqual(p[a.id], ColumnPlacement(column: 0, columnCount: 1, sharesColumn: false))
        XCTAssertEqual(p[b.id], ColumnPlacement(column: 0, columnCount: 1, sharesColumn: false))
    }

    func testTwoOverlappingBlocksGoSideBySide() {
        let a = T.block("a", start: T.m(9), duration: 60)
        let b = T.block("b", start: T.m(9, 30), duration: 60)
        let p = placement([b, a])
        XCTAssertEqual(p[a.id]?.column, 0)
        XCTAssertEqual(p[b.id]?.column, 1)
        XCTAssertEqual(p[a.id]?.columnCount, 2)
        XCTAssertEqual(p[b.id]?.columnCount, 2)
    }

    func testSameStartSameDurationStillSideBySide() {
        let a = T.block("a", start: T.m(9), duration: 30)
        let b = T.block("b", start: T.m(9), duration: 30)
        let p = placement([a, b])
        XCTAssertEqual(Set([p[a.id]!.column, p[b.id]!.column]), [0, 1])
    }

    func testLaterBlockReusesFreedColumn() {
        let long = T.block("long", start: T.m(9), duration: 180)
        let s1 = T.block("s1", start: T.m(9), duration: 60)
        let s2 = T.block("s2", start: T.m(10), duration: 60)
        let p = placement([long, s1, s2])
        // s1 ends first so it is placed first; s2 reuses its column once it is free.
        XCTAssertNotEqual(p[long.id]?.column, p[s1.id]?.column)
        XCTAssertEqual(p[s2.id]?.column, p[s1.id]?.column)
        XCTAssertEqual(p[s2.id]?.columnCount, 2)
        XCTAssertEqual(p[s2.id]?.sharesColumn, false)
    }

    func testSeparateGroupsHaveTheirOwnColumnCount() {
        let a = T.block("a", start: T.m(9), duration: 60)
        let b = T.block("b", start: T.m(9, 30), duration: 60)
        let c = T.block("c", start: T.m(14), duration: 60)
        let p = placement([a, b, c])
        XCTAssertEqual(p[a.id]?.columnCount, 2)
        XCTAssertEqual(p[c.id]?.columnCount, 1)
    }

    func testThreeAtOnceUseTwoColumnsAndNoneIsLost() {
        let a = T.block("a", start: T.m(9), duration: 60)
        let b = T.block("b", start: T.m(9), duration: 60)
        let c = T.block("c", start: T.m(9), duration: 60)
        let p = placement([a, b, c])
        XCTAssertEqual(p.count, 3)
        for value in p.values {
            XCTAssertEqual(value.columnCount, 2)
            XCTAssertTrue((0...1).contains(value.column))
        }
        XCTAssertEqual(p.values.filter(\.sharesColumn).count, 1)
    }

    func testEmptyInput() {
        XCTAssertTrue(placement([]).isEmpty)
    }

    func testPlacementIsDeterministic() {
        let blocks = (0..<6).map { T.block("b\($0)", start: T.m(9) + $0 * 10, duration: 60) }
        XCTAssertEqual(placement(blocks), placement(Array(blocks.reversed())))
    }

    func testOverlappingIDsIgnoreDoneAndSkipped() {
        let a = T.block("a", start: T.m(9), duration: 60)
        let b = T.block("b", start: T.m(9, 30), duration: 60)
        let done = T.block("done", start: T.m(9), duration: 60, done: true)
        let skipped = T.block("skipped", start: T.m(9), duration: 60, replan: true)
        let alone = T.block("alone", start: T.m(15), duration: 30)
        XCTAssertEqual(ColumnLayout.overlappingIDs([a, b, done, skipped, alone]), [a.id, b.id])
        XCTAssertTrue(ColumnLayout.overlappingIDs([a, alone]).isEmpty)
        XCTAssertTrue(ColumnLayout.overlappingIDs([]).isEmpty)
    }
}
