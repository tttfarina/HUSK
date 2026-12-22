import XCTest
@testable import PlanCore

final class AnswersTests: XCTestCase {
    private func question(_ id: String) throws -> Question {
        try XCTUnwrap(try Fixtures.bank().question(id), id)
    }

    func testNumberIsClampedAndSnappedToItsStep() throws {
        let minutes = try question("q.session_minutes")   // 15...120 by 5
        XCTAssertEqual(minutes.normalized(.number(200)), .number(120))
        XCTAssertEqual(minutes.normalized(.number(1)), .number(15))
        XCTAssertEqual(minutes.normalized(.number(47)), .number(45))
        XCTAssertEqual(minutes.normalized(.number(48)), .number(50))
        XCTAssertNil(minutes.normalized(.number(.nan)))
        XCTAssertNil(minutes.normalized(.choice("x")))
    }

    func testChoiceAndMultiChoiceKeepOnlyKnownOptions() throws {
        let rhythm = try question("q.time_of_day")
        XCTAssertEqual(rhythm.normalized(.choice("morning")), .choice("morning"))
        XCTAssertNil(rhythm.normalized(.choice("midnight")))
        let days = try question("q.days")
        XCTAssertEqual(days.normalized(.multi(["sat", "mon", "zzz", "mon"])), .multi(["mon", "sat"]))
        XCTAssertEqual(days.normalized(.multi([])), .multi([]))
    }

    func testTimeIsSnappedAndRangesAreOrdered() throws {
        let bed = try question("q.bedtime")   // 20:00...23:59 by 15
        XCTAssertEqual(bed.normalized(.time(22 * 60 + 40)), .time(22 * 60 + 45))
        XCTAssertEqual(bed.normalized(.time(60)), .time(20 * 60))
        XCTAssertNil(bed.normalized(.range(start: 1, end: 2)))
    }

    func testBankDefaultsOfDates() throws {
        let start = try question("q.start_date")
        XCTAssertEqual(start.bankDefault(today: Fixtures.today), .day(Fixtures.nextMonday))
        XCTAssertNil(try question("q.target_date").bankDefault(today: Fixtures.today))
    }

    func testAcceptsOnlyValuesAlreadyInsideTheBounds() throws {
        let sessions = try question("q.sessions_per_week")
        XCTAssertTrue(sessions.accepts(.number(3)))
        XCTAssertFalse(sessions.accepts(.number(9)))
        XCTAssertFalse(sessions.accepts(.number(2.5)))
    }

    func testLocalDefaultsFollowTheLevelForTraining() throws {
        let bank = try Fixtures.bank()
        let sessions = try XCTUnwrap(bank.question("q.sessions_per_week"))
        let minutes = try XCTUnwrap(bank.question("q.session_minutes"))
        let beginner = LocalDefaults.value(for: sessions, familyID: "sport_endurance", answers: ["q.level": .number(1)], today: Fixtures.today)
        let expert = LocalDefaults.value(for: sessions, familyID: "sport_endurance", answers: ["q.level": .number(5)], today: Fixtures.today)
        XCTAssertEqual(beginner, .number(2))
        XCTAssertEqual(expert, .number(5))
        XCTAssertEqual(
            LocalDefaults.value(for: minutes, familyID: "sport_endurance", answers: ["q.level": .number(5)], today: Fixtures.today),
            .number(60))
        // Another family keeps the bank's default.
        XCTAssertEqual(
            LocalDefaults.value(for: sessions, familyID: "study_exam", answers: ["q.level": .number(5)], today: Fixtures.today),
            .number(3))
    }

    func testDefaultDaysMatchTheSessionCount() throws {
        let days = try XCTUnwrap(try Fixtures.bank().question("q.days"))
        let value = LocalDefaults.value(
            for: days, familyID: "sport_endurance", answers: ["q.sessions_per_week": .number(4)], today: Fixtures.today)
        XCTAssertEqual(value, .multi(["mon", "tue", "thu", "sat"]))
        let routine = LocalDefaults.value(for: days, familyID: "routine_morning", answers: [:], today: Fixtures.today)
        XCTAssertEqual(routine, .multi(["mon", "tue", "wed", "thu", "fri", "sat", "sun"]))
    }

    func testResolvedAnswersRepairInvalidAndFallBackWhenMissing() throws {
        let bank = try Fixtures.bank()
        let answers = PlanAnswers(values: [
            "q.sessions_per_week": .number(99),       // out of bounds: repaired to 6
            "q.time_of_day": .choice("midnight"),     // unknown option: ignored
            "q.unknown": .number(1)                   // not in the bank: ignored
        ])
        let resolved = ResolvedAnswers(bank: bank, familyID: "sport_endurance", answers: answers, today: Fixtures.today)
        XCTAssertEqual(resolved.int("q.sessions_per_week"), 6)
        XCTAssertEqual(resolved.choice("q.time_of_day"), "flexible")
        XCTAssertNil(resolved.explicit("q.unknown"))
        XCTAssertEqual(resolved.day("q.start_date"), Fixtures.nextMonday)
    }

    func testAnswersSettledState() {
        var answers = PlanAnswers()
        XCTAssertFalse(answers.isSettled("q.level"))
        answers.skipped.insert("q.level")
        XCTAssertTrue(answers.isSettled("q.level"))
        answers.known.insert("q.bedtime")
        XCTAssertTrue(answers.isSettled("q.bedtime"))
    }

    func testAnswersRoundTripThroughJSON() throws {
        let answers = PlanAnswers(
            values: ["q.start_date": .day(Fixtures.nextMonday), "q.days": .multi(["mon"]), "q.bedtime": .time(1350),
                     "q.level": .number(3), "q.time_of_day": .choice("evening")],
            skipped: ["q.target_date"], known: ["q.bedtime"])
        let data = try JSONEncoder().encode(answers)
        XCTAssertEqual(try JSONDecoder().decode(PlanAnswers.self, from: data), answers)
    }
}
