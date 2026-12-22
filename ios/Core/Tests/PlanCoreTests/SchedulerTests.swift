import XCTest
import PlannerCore
@testable import PlanCore

final class SchedulerTests: XCTestCase {
    private let day = Fixtures.nextMonday

    private func block(_ key: String, on day: CalendarDay, minutes: Int, window: ClockWindow? = ClockWindow(start: 17 * 60, end: 21 * 60), order: Int = 0) -> PlannedOccurrence {
        PlannedOccurrence(
            key: key, proposalID: "p.test.x", proposalOrder: order, day: day, durationMinutes: minutes, window: window,
            title: BankText(fr: "B", en: "B"), kind: window == nil ? .task : .session, weekIndex: 0)
    }

    private func overlaps(_ items: [PlannedOccurrence]) -> Bool {
        for (index, a) in items.enumerated() {
            for b in items[(index + 1)...] where a.day == b.day {
                guard let sa = a.startMinute, let sb = b.startMinute else { continue }
                if sa < sb + b.durationMinutes && sb < sa + a.durationMinutes { return true }
            }
        }
        return false
    }

    func testABlockIsPlacedAtTheStartOfItsWindowOnTheQuarterHour() {
        let result = PlanScheduler.place([block("a", on: day, minutes: 45)], existing: [:])
        XCTAssertEqual(result.placed.first?.startMinute, 17 * 60)
        XCTAssertTrue(result.unplaced.isEmpty)
    }

    func testItNeverOverlapsAnExistingBlock() {
        let existing = [day: [Fixtures.block(start: 17 * 60, minutes: 120)]]
        let result = PlanScheduler.place([block("a", on: day, minutes: 45)], existing: existing)
        XCTAssertEqual(result.placed.first?.startMinute, 19 * 60, "right after the existing block, no overlap")
    }

    func testABlockEndingWhenAnotherStartsDoesNotOverlap() {
        let existing = [day: [Fixtures.block(start: 17 * 60 + 45, minutes: 60)]]
        let result = PlanScheduler.place([block("a", on: day, minutes: 45)], existing: existing)
        XCTAssertEqual(result.placed.first?.startMinute, 17 * 60)
    }

    func testBlocksOfTheSameProgramDoNotOverlapEachOther() {
        let items = (0..<4).map { block("k\($0)", on: day, minutes: 50, order: $0) }
        let result = PlanScheduler.place(items, existing: [day: [Fixtures.block(start: 18 * 60, minutes: 30)]])
        XCTAssertEqual(result.placed.count, 4)
        XCTAssertFalse(overlaps(result.placed))
        XCTAssertTrue(result.unplaced.isEmpty)
        // The first proposal gets the first slot.
        XCTAssertEqual(result.placed.first { $0.key == "k0" }?.startMinute, 17 * 60)
    }

    func testDoneAndToReplanBlocksDoNotTakeRoom() {
        let done = PlannerBlock(title: "d", startMinute: 17 * 60, durationMinutes: 120, isDone: true)
        let replan = PlannerBlock(title: "r", startMinute: 17 * 60, durationMinutes: 120, needsReplanning: true)
        let result = PlanScheduler.place([block("a", on: day, minutes: 45)], existing: [day: [done, replan]])
        XCTAssertEqual(result.placed.first?.startMinute, 17 * 60)
    }

    func testWhenTheWindowIsFullTheRestOfTheDayIsTried() {
        let existing = [day: [Fixtures.block(start: 17 * 60, minutes: 4 * 60)]]
        let result = PlanScheduler.place([block("a", on: day, minutes: 45)], existing: existing)
        XCTAssertEqual(result.placed.first?.startMinute, 7 * 60)
    }

    func testABlockThatFitsNowhereIsReportedWithAnotherDay() {
        let busy = Fixtures.block(start: 7 * 60, minutes: 15 * 60)
        let result = PlanScheduler.place([block("a", on: day, minutes: 45)], existing: [day: [busy]])
        XCTAssertTrue(result.placed.isEmpty)
        XCTAssertEqual(result.unplaced.count, 1)
        XCTAssertEqual(result.unplaced.first?.suggestedDay, day.adding(days: 1))
        XCTAssertNil(result.unplaced.first?.occurrence.startMinute)
    }

    func testNoSuggestionWhenTheNextDaysAreFullToo() {
        var existing: [CalendarDay: [PlannerBlock]] = [:]
        for offset in 0...PlanScheduler.suggestionDays { existing[day.adding(days: offset)] = [Fixtures.block(start: 7 * 60, minutes: 15 * 60)] }
        let result = PlanScheduler.place([block("a", on: day, minutes: 45)], existing: existing)
        XCTAssertEqual(result.unplaced.count, 1)
        XCTAssertNil(result.unplaced.first?.suggestedDay)
    }

    func testPlainTasksAreKeptWithoutATime() {
        let result = PlanScheduler.place([block("t", on: day, minutes: 15, window: nil)], existing: [:])
        XCTAssertEqual(result.placed.count, 1)
        XCTAssertNil(result.placed.first?.startMinute)
    }

    func testPlacementIsDeterministicAndIgnoresInputOrder() {
        let items = (0..<6).map { block("k\($0)", on: day.adding(days: $0 % 2), minutes: 40, order: $0 % 3) }
        let existing = [day: [Fixtures.block(start: 17 * 60 + 30, minutes: 40)]]
        let first = PlanScheduler.place(items, existing: existing)
        let second = PlanScheduler.place(items.reversed(), existing: existing)
        XCTAssertEqual(first, second)
        XCTAssertFalse(overlaps(first.placed))
    }

    func testAWholeGeneratedProgramNeverOverlapsWhatIsAlreadyThere() throws {
        let bank = try Fixtures.bank()
        let input = Fixtures.input(bank, proposals: ["p.sport.training", "p.sport.strength", "p.sport.sleep", "p.sport.weekly_review"])
        let program = ProgramGenerator.generate(input)
        var existing: [CalendarDay: [PlannerBlock]] = [:]
        for offset in 0..<56 {   // an evening meeting every day
            existing[Fixtures.nextMonday.adding(days: offset)] = [Fixtures.block(start: 18 * 60, minutes: 90)]
        }
        let result = PlanScheduler.place(program.occurrences, existing: existing)
        XCTAssertFalse(overlaps(result.placed))
        for item in result.placed {
            guard let start = item.startMinute else { continue }
            let probe = PlannerBlock(title: "", startMinute: start, durationMinutes: item.durationMinutes)
            XCTAssertFalse(existing[item.day, default: []].contains { $0.overlaps(probe) }, item.key)
        }
        XCTAssertEqual(result.placed.count + result.unplaced.count, program.occurrences.count)
    }

    func testPlacedTimesAreWallClockMinutesAcrossTheClockChange() {
        let before = CalendarDay(year: 2027, month: 3, day: 27)
        let after = CalendarDay(year: 2027, month: 3, day: 29)
        let result = PlanScheduler.place(
            [block("a", on: before, minutes: 60), block("b", on: after, minutes: 60)], existing: [:])
        XCTAssertEqual(result.placed.map(\.startMinute), [17 * 60, 17 * 60])
    }
}
