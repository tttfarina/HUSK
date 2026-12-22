import XCTest
@testable import PlanCore

final class GuardrailsTests: XCTestCase {
    private let start = Fixtures.nextMonday   // a Monday

    private func session(
        _ key: String, dayOffset: Int, minutes: Int, lighter: Bool = false, order: Int = 0
    ) -> PlannedOccurrence {
        PlannedOccurrence(
            key: key, proposalID: "p.test.x", proposalOrder: order, day: start.adding(days: dayOffset),
            durationMinutes: minutes, window: ClockWindow(start: 1020, end: 1320), title: BankText(fr: "S", en: "S"),
            kind: .session, weekIndex: dayOffset / 7, isLighterWeek: lighter)
    }

    private func program(_ occurrences: [PlannedOccurrence]) -> Program {
        Program(occurrences: occurrences, startDay: start, endDay: start.adding(days: 55), weekCount: 8, templateID: nil)
    }

    /// Three 40-minute sessions in each of the given weeks.
    private func regularWeeks(_ weeks: [Int], minutes: Int = 40) -> [PlannedOccurrence] {
        weeks.flatMap { week in
            [1, 3, 5].map { session("w\(week)d\($0)", dayOffset: week * 7 + $0, minutes: minutes) }
        }
    }

    func testASafeProgramIsReturnedUnchanged() {
        let safe = program(regularWeeks([0, 1, 2]))
        XCTAssertTrue(Guardrails.violations(in: safe).isEmpty)
        let outcome = Guardrails.enforce(safe)
        XCTAssertFalse(outcome.changedAnything)
        XCTAssertEqual(outcome.program, safe)
    }

    func testSevenSessionDaysLeaveNoRestDay() {
        let week = (0..<7).map { session("d\($0)", dayOffset: $0, minutes: 30) }
        let wild = program(week)
        XCTAssertTrue(Guardrails.violations(in: wild).contains(.noRestDay(week: 0)))
        let outcome = Guardrails.enforce(wild)
        XCTAssertEqual(outcome.removedKeys, ["d6"])
        XCTAssertTrue(Guardrails.violations(in: outcome.program).isEmpty)
        XCTAssertEqual(Set(outcome.program.occurrences.map(\.day)).count, 6)
    }

    func testMoreThanSixSessionsInAWeekAreCut() {
        var items = (0..<6).map { session("a\($0)", dayOffset: $0, minutes: 30) }
        items.append(session("b0", dayOffset: 0, minutes: 30, order: 1))
        items.append(session("b1", dayOffset: 1, minutes: 30, order: 1))
        let wild = program(items)
        XCTAssertTrue(Guardrails.violations(in: wild).contains(.tooManySessions(week: 0)))
        let outcome = Guardrails.enforce(wild)
        XCTAssertEqual(outcome.program.occurrences.count, 6)
        XCTAssertEqual(outcome.removedKeys.count, 2)
        XCTAssertTrue(Guardrails.violations(in: outcome.program).isEmpty)
    }

    func testTooManyMinutesInAWeekAreShortened() {
        let wild = program((0..<6).map { session("s\($0)", dayOffset: $0, minutes: 180) })
        XCTAssertTrue(Guardrails.violations(in: wild).contains(.weeklyMinutes(week: 0)))
        let outcome = Guardrails.enforce(wild)
        XCTAssertLessThanOrEqual(Guardrails.weeklyMinutes(outcome.program)[0] ?? 0, Guardrails.maxWeeklySessionMinutes)
        XCTAssertTrue(Guardrails.violations(in: outcome.program).isEmpty)
        XCTAssertFalse(outcome.shortenedKeys.isEmpty)
    }

    func testAWeekMoreThanTenPercentAboveTheLastIsShortened() {
        let wild = program(regularWeeks([0], minutes: 40) + regularWeeks([1], minutes: 80))
        XCTAssertTrue(Guardrails.violations(in: wild).contains(.loadJump(week: 1)))
        let outcome = Guardrails.enforce(wild)
        XCTAssertTrue(Guardrails.violations(in: outcome.program).isEmpty)
        let loads = Guardrails.weeklyMinutes(outcome.program)
        XCTAssertEqual(loads[0], 120)
        XCTAssertLessThanOrEqual(loads[1] ?? 0, 132)
        XCTAssertGreaterThan(loads[1] ?? 0, 120, "shortened to the ceiling, not more")
    }

    func testALighterWeekThatIsNotLighterIsShortened() {
        let heavy = regularWeeks([1], minutes: 80).map { occurrence -> PlannedOccurrence in
            var copy = occurrence
            copy = PlannedOccurrence(
                key: copy.key, proposalID: copy.proposalID, proposalOrder: 0, day: copy.day, durationMinutes: copy.durationMinutes,
                window: copy.window, title: copy.title, kind: .session, weekIndex: 1, isLighterWeek: true)
            return copy
        }
        let wild = program(regularWeeks([0]) + heavy)
        XCTAssertTrue(Guardrails.violations(in: wild).contains(.lighterWeekNotLighter(week: 1)))
        let outcome = Guardrails.enforce(wild)
        XCTAssertTrue(Guardrails.violations(in: outcome.program).isEmpty)
        XCTAssertLessThanOrEqual(Guardrails.weeklyMinutes(outcome.program)[1] ?? 0, 120)
    }

    func testRecoveryWeeksAreNotABaseForTheNextIncrease() {
        // 120, then a recovery week at 84, then 132: allowed, because 132 is 10 % above 120, the last normal week.
        let recovery = regularWeeks([1], minutes: 28).map { item in
            PlannedOccurrence(
                key: item.key, proposalID: item.proposalID, proposalOrder: 0, day: item.day, durationMinutes: 28,
                window: item.window, title: item.title, kind: .session, weekIndex: 1, isLighterWeek: true)
        }
        let safe = program(regularWeeks([0]) + recovery + regularWeeks([2], minutes: 44))
        XCTAssertEqual(Guardrails.weeklyMinutes(safe)[2], 132)
        XCTAssertTrue(Guardrails.violations(in: safe).isEmpty)
    }

    func testSessionLengthsAreClamped() {
        let wild = program([session("short", dayOffset: 1, minutes: 3), session("long", dayOffset: 3, minutes: 400)])
        XCTAssertEqual(Guardrails.violations(in: wild), [.sessionLength(key: "short"), .sessionLength(key: "long")])
        let outcome = Guardrails.enforce(wild)
        XCTAssertEqual(outcome.program.occurrences.map(\.durationMinutes), [10, 180])
        XCTAssertTrue(Guardrails.violations(in: outcome.program).isEmpty)
    }

    func testTooManyOccurrencesKeepTheEarliest() {
        let tasks = (0..<700).map { index in
            PlannedOccurrence(
                key: "t\(String(format: "%03d", index))", proposalID: "p.test.x", proposalOrder: 0,
                day: start.adding(days: index % 50), durationMinutes: 10, window: nil, title: BankText(fr: "T", en: "T"),
                kind: .task, weekIndex: 0)
        }
        let outcome = Guardrails.enforce(program(tasks))
        XCTAssertEqual(outcome.program.occurrences.count, Guardrails.maxOccurrences)
        XCTAssertEqual(outcome.removedKeys.count, 100)
        XCTAssertTrue(Guardrails.violations(in: outcome.program).isEmpty)
    }

    func testTasksAndRoutinesAreNeverCountedAsLoad() {
        let tasks = (0..<7).map { index in
            PlannedOccurrence(
                key: "r\(index)", proposalID: "p.test.x", proposalOrder: 0, day: start.adding(days: index),
                durationMinutes: 200, window: nil, title: BankText(fr: "R", en: "R"), kind: .routine, weekIndex: 0)
        }
        XCTAssertTrue(Guardrails.violations(in: program(tasks)).isEmpty)
    }

    /// A program that did not come from our generator (an AI-chosen one would be built the same way)
    /// is repaired by the same rules.
    func testAnyProgramEndsInsideTheRules() {
        var items: [PlannedOccurrence] = []
        for week in 0..<6 {
            for day in 0..<7 {
                items.append(session("w\(week)d\(day)", dayOffset: week * 7 + day, minutes: 20 + week * 40))
            }
        }
        let outcome = Guardrails.enforce(program(items))
        XCTAssertTrue(Guardrails.violations(in: outcome.program).isEmpty)
        XCTAssertTrue(outcome.changedAnything)
    }
}
