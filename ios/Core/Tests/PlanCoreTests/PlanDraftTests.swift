import XCTest
import PlannerCore
@testable import PlanCore

final class PlanDraftTests: XCTestCase {
    private var bank: Bank!

    override func setUpWithError() throws {
        bank = try Fixtures.bank()
    }

    private func draft(_ answers: [String: AnswerValue] = [:], proposals: [String] = ["p.sport.training"]) -> PlanDraft {
        PlanDraft(input: Fixtures.input(bank, proposals: proposals, answers: answers))
    }

    func testPreviewGroupsPlacedItemsByWeek() {
        let preview = draft().preview(existing: [:])
        XCTAssertEqual(preview.weeks.count, 8)
        XCTAssertEqual(preview.weeks.first?.startDay, Fixtures.nextMonday)
        XCTAssertEqual(preview.weeks.first?.endDay, Fixtures.nextMonday.adding(days: 6))
        XCTAssertTrue(preview.weeks.allSatisfy { $0.sessionCount == 3 })
        XCTAssertEqual(preview.weeks.filter(\.isLighter).map(\.index), [3, 7])
        XCTAssertTrue(preview.unplaced.isEmpty)
        XCTAssertFalse(preview.guardrailsAdjusted)
        XCTAssertTrue(preview.program.occurrences.allSatisfy { $0.startMinute != nil })
        XCTAssertGreaterThan(preview.weeks[2].sessionMinutes, preview.weeks[0].sessionMinutes)
    }

    func testRemovingAnOccurrenceKeepsTheOthers() throws {
        var current = draft()
        let all = current.preview(existing: [:]).program.occurrences
        let key = try XCTUnwrap(all.first).key
        current.remove(key: key)
        let after = current.preview(existing: [:]).program.occurrences
        XCTAssertEqual(after.count, all.count - 1)
        XCTAssertFalse(after.contains { $0.key == key })
    }

    func testMovingAnOccurrenceToAnotherDay() throws {
        var current = draft()
        let first = try XCTUnwrap(current.preview(existing: [:]).program.occurrences.first)   // Tuesday 29 Dec
        let wednesday = first.day.adding(days: 1)
        XCTAssertEqual(current.move(key: first.key, to: wednesday), .allowed)
        let moved = try XCTUnwrap(current.preview(existing: [:]).program.occurrences.first { $0.key == first.key })
        XCTAssertEqual(moved.day, wednesday)
    }

    func testMovesBeforeTheStartOrOfUnknownItemsAreRefused() throws {
        var current = draft()
        let first = try XCTUnwrap(current.preview(existing: [:]).program.occurrences.first)
        XCTAssertEqual(current.move(key: first.key, to: Fixtures.nextMonday.adding(days: -3)), .beforeStart)
        XCTAssertEqual(current.move(key: "nope", to: Fixtures.nextMonday), .unknownOccurrence)
        XCTAssertEqual(current.edits, ProgramEdits())
    }

    func testAMoveThatBreaksAWeeklyLimitIsRefused() throws {
        var current = draft(["q.sessions_per_week": .number(6), "q.days": .multi(["mon", "tue", "wed", "thu", "fri", "sat"])])
        let program = current.preview(existing: [:]).program
        let mondayWeek0 = try XCTUnwrap(program.occurrences.first { $0.day == Fixtures.nextMonday })
        // Week 1 already has its six sessions: a seventh one is refused.
        XCTAssertEqual(current.move(key: mondayWeek0.key, to: Fixtures.nextMonday.adding(days: 7)), .breaksWeeklyLimit)
        XCTAssertEqual(current.edits.moved, [:])
    }

    func testMovingAWholeDayOntoAnotherDayOfTheSameWeekIsAllowedWhenItKeepsTheRestDay() throws {
        var current = draft(["q.sessions_per_week": .number(3)])
        let program = current.preview(existing: [:]).program
        let first = try XCTUnwrap(program.occurrences.first)
        XCTAssertEqual(current.move(key: first.key, to: first.day.adding(days: 3)), .allowed)
    }

    func testEditsSurviveAnAdjustment() throws {
        var current = draft()
        let key = try XCTUnwrap(current.preview(existing: [:]).program.occurrences.first).key
        current.remove(key: key)
        current.input.adjustments = PlanAdjustments(lighter: 1)
        XCTAssertFalse(current.preview(existing: [:]).program.occurrences.contains { $0.key == key })
    }

    func testBusyDaysProduceAnUnplacedListWithASuggestion() throws {
        let busyDay = CalendarDay(year: 2026, month: 12, day: 29)
        let existing = [busyDay: [Fixtures.block(start: 7 * 60, minutes: 15 * 60)]]
        let preview = draft().preview(existing: existing)
        XCTAssertEqual(preview.unplaced.count, 1)
        XCTAssertEqual(preview.unplaced.first?.occurrence.day, busyDay)
        XCTAssertEqual(preview.unplaced.first?.suggestedDay, busyDay.adding(days: 1))
        XCTAssertFalse(preview.program.occurrences.contains { $0.day == busyDay })
    }

    func testPreviewIsDeterministic() {
        XCTAssertEqual(draft().preview(existing: [:]), draft().preview(existing: [:]))
    }

    func testTrimmedPlansAreFlagged() {
        // Everything at once: the safety rules have to drop a session.
        let wide = draft(
            ["q.sessions_per_week": .number(5), "q.days": .multi(["mon", "tue", "wed", "thu", "fri", "sat"])],
            proposals: ["p.sport.training", "p.sport.long_session", "p.sport.strength"])
        XCTAssertTrue(wide.preview(existing: [:]).guardrailsAdjusted)
    }
}
