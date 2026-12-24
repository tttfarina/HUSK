import XCTest
@testable import TaskCore

final class RepetitionTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris")!
        return c
    }()

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d))!
    }

    private func days(_ rule: RepeatRule, from anchor: Date, count: Int) -> [Int] {
        (0..<count).filter {
            rule.occurs(on: calendar.date(byAdding: .day, value: $0, to: anchor)!, anchor: anchor, calendar: calendar)
        }
    }

    func testWeekly() {
        // Wednesday 20 March 2024. The clocks change on the 31st.
        let anchor = day(2024, 3, 20)
        XCTAssertEqual(days(RepeatRule(.weekly, weekdays: [2, 4]), from: anchor, count: 15), [0, 2, 7, 9, 14])
        XCTAssertFalse(RepeatRule(.weekly, weekdays: [2]).occurs(on: day(2024, 3, 13), anchor: anchor, calendar: calendar))
    }

    func testBiweeklyCountsCalendarWeeks() {
        let anchor = day(2024, 3, 20)
        XCTAssertEqual(days(RepeatRule(.biweekly, weekdays: [0, 2]), from: anchor, count: 30), [0, 12, 14, 26, 28])
    }

    func testMonthlyUsesTheLastDayOfShortMonths() {
        let rule = RepeatRule(.monthly)
        let anchor = day(2024, 1, 31)
        XCTAssertTrue(rule.occurs(on: day(2024, 2, 29), anchor: anchor, calendar: calendar))
        XCTAssertTrue(rule.occurs(on: day(2024, 4, 30), anchor: anchor, calendar: calendar))
        XCTAssertFalse(rule.occurs(on: day(2024, 3, 30), anchor: anchor, calendar: calendar))
    }

    func testYearly() {
        let rule = RepeatRule(.yearly)
        XCTAssertTrue(rule.occurs(on: day(2025, 2, 28), anchor: day(2024, 2, 29), calendar: calendar))
        XCTAssertFalse(rule.occurs(on: day(2024, 3, 29), anchor: day(2024, 2, 29), calendar: calendar))
    }

    func testRuleWithoutDayIsNotValid() {
        XCTAssertNil(RepeatRule(.weekly).valid)
        XCTAssertNotNil(RepeatRule(.monthly).valid)
        XCTAssertEqual(RepeatRule(.weekly, weekdays: [9, 1]).weekdays, [1])
    }

    func testRoutineTicksOnlyCountForTheirDay() {
        let steps = [RoutineStep(title: "Eau", minutes: 2), RoutineStep(title: "Étirements", minutes: 8)]
        let routine = Routine(name: "Matin", steps: steps)
        let monday = day(2024, 3, 18)
        XCTAssertEqual(routine.totalMinutes, 10)
        routine.toggle(steps[0], on: monday, calendar: calendar)
        XCTAssertTrue(routine.isDone(steps[0], on: monday, calendar: calendar))
        XCTAssertFalse(routine.isDone(steps[0], on: day(2024, 3, 19), calendar: calendar))
        routine.toggle(steps[1], on: day(2024, 3, 19), calendar: calendar)
        XCTAssertEqual(routine.doneRaw, [steps[1].id.uuidString])
        routine.toggle(steps[1], on: day(2024, 3, 19), calendar: calendar)
        XCTAssertTrue(routine.doneRaw.isEmpty)
    }

    func testDrawingIsGuessedFromTheTitle() {
        let expected = [
            "Appeler maman": "tel", "Sortir les poubelles": "bin", "Rendez-vous dentiste": "tooth", "Buy groceries": "bag",
            "Réunion": "note", "xyz": "star", "Il fait lourd": "star"
        ]
        for (title, drawing) in expected { XCTAssertEqual(TaskDrawing.guess(title), drawing, title) }
    }

    func testRepeatedTasksOnlyCountOnTheirDay() {
        let yesterday = TaskItem(title: "Yoga", plannedDate: day(2024, 3, 17))
        let today = TaskItem(title: "Yoga", plannedDate: day(2024, 3, 18))
        yesterday.seriesID = UUID()
        today.seriesID = yesterday.seriesID
        let once = TaskItem(title: "Courrier", plannedDate: day(2024, 3, 17))
        let all = [yesterday, today, once]
        XCTAssertEqual(all.withoutRepeats.map(\.title), ["Courrier"])
        XCTAssertEqual(all.repeatsOnly(on: day(2024, 3, 18), calendar: calendar).map(\.id), [today.id, once.id])
        let plan = TaskPlanner.plan(for: all, now: day(2024, 3, 18), calendar: calendar)
        XCTAssertEqual(Set(plan.today.map(\.id)), [today.id, once.id])
    }
}
