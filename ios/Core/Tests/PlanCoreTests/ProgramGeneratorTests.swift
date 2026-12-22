import XCTest
import PlannerCore
@testable import PlanCore

final class ProgramGeneratorTests: XCTestCase {
    private var bank: Bank!

    override func setUpWithError() throws {
        bank = try Fixtures.bank()
    }

    private func program(
        proposals: [String] = ["p.sport.training"], family: String = "sport_endurance",
        _ answers: [String: AnswerValue] = [:], template: String? = nil, adjustments: PlanAdjustments = .none
    ) -> Program {
        ProgramGenerator.generate(Fixtures.input(
            bank, family: family, proposals: proposals, answers: answers, template: template, adjustments: adjustments))
    }

    private func weekdays(_ occurrences: [PlannedOccurrence]) -> Set<Weekday> {
        Set(occurrences.map { $0.day.weekday })
    }

    private func lighterWeeks(_ program: Program) -> [Int] {
        Array(Set(Fixtures.sessions(program).filter(\.isLighterWeek).map { program.weekIndex(of: $0.day) })).sorted()
    }

    // MARK: Determinism

    func testSameAnswersGiveExactlyTheSameProgram() {
        let answers: [String: AnswerValue] = [
            "q.level": .number(3), "q.sessions_per_week": .number(4), "q.target_date": .day(Fixtures.nextMonday.adding(days: 100))
        ]
        let ids = ["p.sport.training", "p.sport.strength", "p.sport.rest", "p.sport.meals", "p.sport.weekly_review"]
        let first = program(proposals: ids, answers)
        let second = program(proposals: ids, answers)
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.occurrences.map(\.key), second.occurrences.map(\.key))
        XCTAssertFalse(first.occurrences.isEmpty)
    }

    func testKeysAreUnique() {
        let result = program(proposals: ["p.sport.training", "p.sport.long_session", "p.sport.strength", "p.sport.rest", "p.sport.sleep"])
        XCTAssertEqual(Set(result.occurrences.map(\.key)).count, result.occurrences.count)
    }

    // MARK: Defaults, start date, horizon

    func testNoAnswerAtAllStillGivesAPlanStartingNextMonday() {
        let result = program()
        XCTAssertEqual(result.startDay, Fixtures.nextMonday)
        XCTAssertEqual(result.weekCount, 8)
        XCTAssertEqual(result.endDay, Fixtures.nextMonday.adding(days: 55))
        let sessions = Fixtures.sessions(result)
        XCTAssertEqual(sessions.count, 24)           // 3 sessions a week for 8 weeks
        XCTAssertEqual(weekdays(sessions), [.tue, .thu, .sat])
        XCTAssertEqual(sessions.first?.day, CalendarDay(year: 2026, month: 12, day: 29))
        XCTAssertTrue(sessions.allSatisfy { (10...180).contains($0.durationMinutes) })
    }

    func testAStartDateInThePastStartsToday() {
        let result = program(["q.start_date": .day(CalendarDay(year: 2026, month: 12, day: 1))])
        XCTAssertEqual(result.startDay, Fixtures.today)
        XCTAssertEqual(Fixtures.sessions(result).first?.day, Fixtures.today)   // a Tuesday, one of the days
    }

    func testAStartDateInTheFutureIsKept() {
        let start = CalendarDay(year: 2027, month: 2, day: 10)
        let result = program(["q.start_date": .day(start)])
        XCTAssertEqual(result.startDay, start)
        XCTAssertTrue(result.occurrences.allSatisfy { $0.day >= start })
    }

    func testAnUnreasonableTargetDateIsIgnored() {
        let before = program(["q.target_date": .day(Fixtures.today.adding(days: -5))])
        XCTAssertEqual(before.weekCount, 8)
        let same = program(["q.target_date": .day(Fixtures.nextMonday)])
        XCTAssertEqual(same.weekCount, 8)
    }

    func testHorizonFollowsTheTargetDateAndNothingIsPlannedFromThatDay() {
        let target = CalendarDay(year: 2027, month: 4, day: 25)   // 118 days after the start
        let result = program(["q.target_date": .day(target)])
        XCTAssertEqual(result.weekCount, 17)
        XCTAssertTrue(result.occurrences.allSatisfy { $0.day < target })
        XCTAssertEqual(result.endDay, target.adding(days: -1))
    }

    func testAFarTargetDateIsCoveredByItsFirstWeeksOnly() {
        let result = program(["q.target_date": .day(Fixtures.nextMonday.adding(days: 700))])
        XCTAssertEqual(result.weekCount, ProgramGenerator.maxWeeks)
        XCTAssertLessThanOrEqual(result.occurrences.count, Guardrails.maxOccurrences)
    }

    func testATargetDateTomorrowGivesOneShortWeek() {
        let start = Fixtures.nextMonday
        let result = program(["q.start_date": .day(start), "q.target_date": .day(start.adding(days: 3)), "q.days": .multi(["mon", "tue", "sat"])])
        XCTAssertEqual(result.weekCount, 1)
        XCTAssertTrue(result.occurrences.allSatisfy { $0.day < start.adding(days: 3) })
    }

    // MARK: Answers are respected

    func testDaysSessionCountAndDurationAreRespected() {
        let result = program([
            "q.sessions_per_week": .number(4), "q.days": .multi(["mon", "wed", "fri", "sun"]),
            "q.session_minutes": .number(30), "q.session_types": .multi(["endurance"])
        ])
        let sessions = Fixtures.sessions(result)
        XCTAssertEqual(sessions.count, 32)
        XCTAssertEqual(weekdays(sessions), [.mon, .wed, .fri, .sun])
        XCTAssertLessThanOrEqual(Fixtures.weeklyLoads(result).max() ?? 0, 4 * 30)
        XCTAssertTrue(sessions.allSatisfy { $0.durationMinutes <= 30 })
    }

    func testMoreSessionsThanChosenDaysGivesOneSessionPerDay() {
        let result = program(["q.sessions_per_week": .number(5), "q.days": .multi(["tue", "thu"])])
        XCTAssertEqual(Fixtures.sessions(result).count, 16)
        XCTAssertEqual(weekdays(Fixtures.sessions(result)), [.tue, .thu])
    }

    func testFewerSessionsThanChosenDaysAreSpreadOut() {
        let result = program(["q.sessions_per_week": .number(3), "q.days": .multi(Weekday.allCases.map(\.optionID))])
        XCTAssertEqual(weekdays(Fixtures.sessions(result)), [.mon, .wed, .fri])
        let perWeek = Dictionary(grouping: Fixtures.sessions(result), by: { result.weekIndex(of: $0.day) }).mapValues(\.count)
        XCTAssertTrue(perWeek.values.allSatisfy { $0 == 3 })
        XCTAssertEqual(weekdays(Fixtures.sessions(result)).count, 3)
    }

    func testTheLongSessionComesLastInTheWeekWithItsBankLabel() {
        let result = program(["q.session_types": .multi(["endurance", "long_session"])])
        let saturdays = Fixtures.sessions(result).filter { $0.day.weekday == .sat }
        XCTAssertFalse(saturdays.isEmpty)
        XCTAssertTrue(saturdays.allSatisfy { $0.title.fr == "Sortie longue" && $0.title.en == "Long session" })
        let others = Fixtures.sessions(result).filter { $0.day.weekday != .sat }
        XCTAssertTrue(others.allSatisfy { $0.title.fr == "Endurance" })
    }

    func testIntervalsAreReplacedByEnduranceForTheLowestLevels() {
        let beginner = program(["q.level": .number(1), "q.session_types": .multi(["intervals"])])
        XCTAssertTrue(Fixtures.sessions(beginner).allSatisfy { $0.title.fr == "Endurance" })
        let expert = program(["q.level": .number(5), "q.session_types": .multi(["intervals"])])
        XCTAssertTrue(Fixtures.sessions(expert).allSatisfy { $0.title.fr == "Fractionné" })
    }

    func testTheTimeOfDayWindowFollowsTheAnswer() {
        let morning = program(["q.time_of_day": .choice("morning")])
        XCTAssertTrue(Fixtures.sessions(morning).allSatisfy { ($0.window?.start ?? 0) >= 7 * 60 && ($0.window?.end ?? 0) <= 12 * 60 })
        let evening = program(["q.time_of_day": .choice("evening")])
        XCTAssertTrue(Fixtures.sessions(evening).allSatisfy { ($0.window?.start ?? 0) >= 18 * 60 })
    }

    // MARK: Load progression and safety rules

    func testWeeklyLoadRisesByAtMostTenPercentAndRecoveryWeeksAreLighter() {
        let result = program(["q.level": .number(2)], template: "t.sport.progressive_endurance")
        let loads = Fixtures.weeklyLoads(result)
        XCTAssertEqual(loads.count, 8)
        XCTAssertEqual(lighterWeeks(result), [3, 7])
        XCTAssertLessThan(loads[3], loads[2])
        XCTAssertLessThan(loads[7], loads[6])
        var lastNormal: Int?
        for (index, load) in loads.enumerated() where !lighterWeeks(result).contains(index) {
            if let lastNormal { XCTAssertLessThanOrEqual(load, Guardrails.increaseCeiling(from: lastNormal), "week \(index)") }
            lastNormal = load
        }
        XCTAssertGreaterThan(loads[2], loads[0], "the load really progresses")
        XCTAssertTrue(Guardrails.violations(in: result).isEmpty)
    }

    func testTheNormalWeekAfterARecoveryWeekIsComparedWithTheLastNormalWeek() {
        let result = program(template: "t.sport.progressive_endurance")
        let loads = Fixtures.weeklyLoads(result)
        XCTAssertLessThanOrEqual(loads[4], Guardrails.increaseCeiling(from: loads[2]))
        XCTAssertGreaterThan(loads[4], loads[3])
    }

    func testTheGentleTemplateHasARecoveryWeekEveryThirdWeek() {
        let result = program(["q.level": .number(1)], template: "t.sport.gentle_restart")
        XCTAssertEqual(lighterWeeks(result), [2, 5])
    }

    func testTheFlatTemplateRepeatsTheSameWeek() {
        let result = program(["q.level": .number(4)], template: "t.sport.simple_weekly")
        XCTAssertEqual(Set(Fixtures.weeklyLoads(result)).count, 1)
        XCTAssertTrue(lighterWeeks(result).isEmpty)
    }

    func testWithATargetDateTheLastWeekIsLighter() {
        let result = program(["q.target_date": .day(Fixtures.nextMonday.adding(days: 84))], template: "t.sport.progressive_endurance")
        XCTAssertEqual(result.weekCount, 12)
        let loads = Fixtures.weeklyLoads(result)
        XCTAssertTrue(lighterWeeks(result).contains(11))
        XCTAssertLessThan(loads[11], loads.max() ?? 0)
        XCTAssertTrue(Guardrails.violations(in: result).isEmpty)
    }

    func testEveryGeneratedProgramRespectsTheSafetyRulesWithoutRepair() {
        let templates: [String?] = [nil, "t.sport.progressive_endurance", "t.sport.gentle_restart", "t.sport.simple_weekly"]
        for level in 1...5 {
            for sessions in [1, 2, 3, 4, 5, 6] {
                for minutes in [15, 45, 120] {
                    for template in templates {
                        for target in [nil, Fixtures.nextMonday.adding(days: 30), Fixtures.nextMonday.adding(days: 120)] {
                            var answers: [String: AnswerValue] = [
                                "q.level": .number(Double(level)), "q.sessions_per_week": .number(Double(sessions)),
                                "q.session_minutes": .number(Double(minutes)),
                                "q.session_types": .multi(["endurance", "intervals", "long_session"])
                            ]
                            if let target { answers["q.target_date"] = .day(target) }
                            let raw = ProgramGenerator.generateUnchecked(Fixtures.input(
                                bank, proposals: ["p.sport.training"], answers: answers, template: template))
                            XCTAssertTrue(
                                Guardrails.violations(in: raw).isEmpty,
                                "level \(level), \(sessions) sessions, \(minutes) min, \(String(describing: template)), \(String(describing: target)): \(Guardrails.violations(in: raw))")
                        }
                    }
                }
            }
        }
    }

    func testAtLeastOneRestDayEveryWeekEvenWithSixSessions() {
        let result = program(["q.sessions_per_week": .number(6), "q.days": .multi(Weekday.allCases.map(\.optionID))])
        let byWeek = Dictionary(grouping: Fixtures.sessions(result), by: { result.weekIndex(of: $0.day) })
        XCTAssertFalse(byWeek.isEmpty)
        for (_, sessions) in byWeek {
            XCTAssertLessThanOrEqual(Set(sessions.map(\.day)).count, 6)
            XCTAssertLessThanOrEqual(sessions.count, Guardrails.maxSessionsPerWeek)
        }
    }

    func testRestProposalCapsTheSessionsAndAddsRestMarkersOnFreeDays() {
        let result = program(
            proposals: ["p.sport.training", "p.sport.rest"],
            ["q.sessions_per_week": .number(6), "q.days": .multi(Weekday.allCases.map(\.optionID)), "q.rest_days_per_week": .number(2)])
        let sessions = Fixtures.sessions(result)
        let rest = result.occurrences.filter { $0.kind == .rest }
        let perWeek = Dictionary(grouping: sessions, by: { result.weekIndex(of: $0.day) }).mapValues(\.count)
        XCTAssertTrue(perWeek.values.allSatisfy { $0 <= 5 }, "7 days minus 2 rest days")
        XCTAssertEqual(rest.count, 16)
        XCTAssertTrue(rest.allSatisfy { marker in !sessions.contains { $0.day == marker.day } })
        XCTAssertTrue(rest.allSatisfy { $0.window == nil })
    }

    func testGuardrailsApplyWhenSeveralProposalsAddUp() {
        let everything = [
            "p.sport.training", "p.sport.long_session", "p.sport.strength", "p.sport.rest", "p.sport.meals",
            "p.sport.sleep", "p.sport.gear", "p.sport.registration", "p.sport.weekly_review"
        ]
        let result = program(proposals: everything, [
            "q.sessions_per_week": .number(5), "q.days": .multi(["mon", "tue", "wed", "thu", "fri", "sat"])
        ])
        XCTAssertTrue(Guardrails.violations(in: result).isEmpty)
        XCTAssertTrue(result.occurrences.count <= Guardrails.maxOccurrences)
    }

    // MARK: Other recipes

    func testLongSessionProposalReplacesTheLongTypeOfTheTraining() {
        let result = program(proposals: ["p.sport.training", "p.sport.long_session"], ["q.session_types": .multi(["endurance", "long_session"])])
        let training = Fixtures.sessions(result).filter { $0.proposalID == "p.sport.training" }
        let long = Fixtures.sessions(result).filter { $0.proposalID == "p.sport.long_session" }
        XCTAssertTrue(training.allSatisfy { $0.title.fr == "Endurance" })
        XCTAssertEqual(long.count, 8)
        XCTAssertTrue(long.allSatisfy { $0.title.fr == "Sortie longue" })
        // The long session is on a day without a training session.
        XCTAssertTrue(Set(long.map { $0.day.weekday }).isDisjoint(with: Set(training.map { $0.day.weekday })))
    }

    func testRegistrationAndGearAndMealsAndReview() {
        let result = program(
            proposals: ["p.sport.gear", "p.sport.registration", "p.sport.meals", "p.sport.weekly_review"],
            ["q.equipment": .multi(["shoes", "bag"])])
        let gear = result.occurrences.filter { $0.proposalID == "p.sport.gear" }
        XCTAssertEqual(gear.count, 2)
        XCTAssertTrue(gear.contains { $0.title.fr.contains("Chaussures") })
        XCTAssertTrue(gear.allSatisfy { $0.window == nil && $0.kind == .task })
        XCTAssertEqual(result.occurrences.filter { $0.proposalID == "p.sport.registration" }.count, 1)
        let meals = result.occurrences.filter { $0.proposalID == "p.sport.meals" }
        XCTAssertEqual(meals.count, 8)
        XCTAssertTrue(meals.allSatisfy { $0.day.weekday == .sat })
        let review = result.occurrences.filter { $0.proposalID == "p.sport.weekly_review" }
        XCTAssertTrue(review.allSatisfy { $0.day.weekday == .sun && $0.kind == .review })
        let done = program(proposals: ["p.sport.registration"], ["q.registration_status": .choice("done")])
        XCTAssertTrue(done.occurrences.isEmpty)
    }

    func testStudySessionsFollowTheHoursAndDaysAndUseTheirOwnTitle() {
        let result = program(
            proposals: ["p.study.sessions"], family: "study_exam",
            ["q.days": .multi(["mon", "wed", "fri"]), "q.sessions_per_week": .number(3), "q.weekly_hours": .number(3)])
        let sessions = Fixtures.sessions(result)
        XCTAssertEqual(weekdays(sessions), [.mon, .wed, .fri])
        XCTAssertLessThanOrEqual(Fixtures.weeklyLoads(result).max() ?? 0, 180)
        XCTAssertTrue(sessions.allSatisfy { $0.title.fr == "Séance de révision" })
        XCTAssertTrue(Guardrails.violations(in: result).isEmpty)
    }

    func testMockExamsAreBeforeTheTargetDate() {
        let target = Fixtures.nextMonday.adding(days: 60)
        let result = program(proposals: ["p.study.mock_exams"], family: "study_exam", ["q.target_date": .day(target)])
        XCTAssertEqual(result.occurrences.map(\.day), [target.adding(days: -14), target.adding(days: -7)])
    }

    func testRoomsRotateOnTheChosenDays() {
        let result = program(
            proposals: ["p.home.room_by_room"], family: "home_cleaning",
            ["q.rooms": .multi(["kitchen", "bedroom"]), "q.days": .multi(["sat", "sun"])])
        let titles = result.occurrences.map(\.title.fr)
        XCTAssertEqual(titles.count, 16)
        XCTAssertNotEqual(titles[0], titles[1])
        XCTAssertEqual(titles[0], titles[2])
        XCTAssertTrue(result.occurrences.allSatisfy { $0.window != nil })
    }

    func testGradualWakeMovesEarlierByQuarterHoursDownToTheWantedTime() {
        let result = program(proposals: ["p.routine.gradual"], family: "routine_morning", ["q.wake_time": .time(7 * 60)])
        let startByWeek = Dictionary(grouping: result.occurrences, by: \.weekIndex).mapValues { Set($0.compactMap { $0.window?.start }) }
        XCTAssertEqual(startByWeek[0], [7 * 60 + 45])
        XCTAssertEqual(startByWeek[1], [7 * 60 + 30])
        XCTAssertEqual(startByWeek[2], [7 * 60 + 15])
        XCTAssertEqual(startByWeek[3], [7 * 60])
        XCTAssertEqual(startByWeek[7], [7 * 60])
    }

    func testDailyBedtimeIsPlacedBeforeTheAnsweredBedtime() {
        let result = program(proposals: ["p.routine.bedtime"], family: "routine_morning", ["q.bedtime": .time(22 * 60 + 30)])
        XCTAssertEqual(result.occurrences.count, 56)
        XCTAssertTrue(result.occurrences.allSatisfy { ($0.window?.end ?? 0) <= 22 * 60 + 30 })
    }

    // MARK: Missing, invalid, unknown

    func testGarbageAnswersAndUnknownIdsNeverBreakGeneration() {
        let result = program(proposals: ["p.sport.training", "p.invented.thing"], [
            "q.sessions_per_week": .choice("many"), "q.days": .multi(["funday"]), "q.session_minutes": .number(-50),
            "q.level": .number(99), "q.start_date": .number(3)
        ])
        XCTAssertFalse(result.occurrences.isEmpty)
        XCTAssertTrue(Guardrails.violations(in: result).isEmpty)
        let unknownFamily = ProgramGenerator.generate(Fixtures.input(bank, family: "nope", proposals: ["p.sport.training"]))
        XCTAssertTrue(unknownFamily.occurrences.isEmpty)
        let nothing = program(proposals: [])
        XCTAssertTrue(nothing.occurrences.isEmpty)
    }

    func testAProposalWithoutARecipeGetsAGenericWeeklyBlock() throws {
        // A bank that gained a proposal this table does not know yet.
        let questions = Fixtures.miniQuestions()
        let family = Fixtures.miniFamily()
        let mini = try Bank(questionsData: Fixtures.data(questions), familyData: [Fixtures.data(family)])
        let result = ProgramGenerator.generate(ProgramInput(
            bank: mini, familyID: "fam", proposalIDs: ["p.fam.p0"], answers: PlanAnswers(), today: Fixtures.today))
        XCTAssertEqual(result.occurrences.count, 8)
        XCTAssertTrue(result.occurrences.allSatisfy { $0.day.weekday == .sat })
    }

    // MARK: Adjustments

    func testLighterReducesTheLoadAndMoreSessionsAddsOnePerWeek() {
        let base = program(["q.session_minutes": .number(45)])
        let lighter = program(["q.session_minutes": .number(45)], adjustments: PlanAdjustments(lighter: 1))
        XCTAssertLessThan(Fixtures.weeklyLoads(lighter).max() ?? 0, Fixtures.weeklyLoads(base).max() ?? 0)
        let more = program(adjustments: PlanAdjustments(extraSessions: 1))
        XCTAssertEqual(Fixtures.sessions(more).count, 32)
        XCTAssertTrue(Guardrails.violations(in: more).isEmpty)
        let capped = program(["q.sessions_per_week": .number(5)], adjustments: PlanAdjustments(extraSessions: 2))
        let perWeek = Dictionary(grouping: Fixtures.sessions(capped), by: { capped.weekIndex(of: $0.day) }).mapValues(\.count)
        XCTAssertTrue(perWeek.values.allSatisfy { $0 == 6 })
        XCTAssertEqual(PlanAdjustments(lighter: 99, extraSessions: -4), PlanAdjustments(lighter: 3, extraSessions: 0))
    }

    // MARK: Clock change

    func testSessionsKeepTheirWeekdayAndWallClockTimeAcrossTheSpringClockChange() throws {
        let target = CalendarDay(year: 2027, month: 4, day: 25)
        let draft = PlanDraft(input: Fixtures.input(bank, answers: [
            "q.target_date": .day(target), "q.days": .multi(["wed", "sun"]), "q.sessions_per_week": .number(2),
            "q.time_of_day": .choice("evening")
        ]))
        let preview = draft.preview(existing: [:])
        let calendar = Fixtures.paris
        let clockChange = CalendarDay(year: 2027, month: 3, day: 28)
        let onClockChangeDay = preview.program.occurrences.filter { $0.day == clockChange }
        XCTAssertEqual(onClockChangeDay.count, 1, "Sunday 28 March 2027 holds a session")
        for item in preview.program.occurrences {
            let minute = try XCTUnwrap(item.startMinute)
            let start = item.day.startOfDay(calendar: calendar)
            // Calendar weekdays start on Sunday = 1.
            XCTAssertEqual(calendar.component(.weekday, from: start), item.day.weekday == .sun ? 1 : item.day.weekday.rawValue + 1)
            let date = PlannerLogic.date(on: start, atMinute: minute, calendar: calendar)
            XCTAssertEqual(calendar.component(.hour, from: date), minute / 60, "\(item.day)")
            XCTAssertEqual(calendar.component(.minute, from: date), minute % 60)
            XCTAssertEqual(CalendarDay(date: date, calendar: calendar), item.day)
        }
        // The same start time before and after the change.
        let sundays = preview.program.occurrences.filter { $0.day.weekday == .sun }.compactMap(\.startMinute)
        XCTAssertEqual(Set(sundays).count, 1)
    }
}
