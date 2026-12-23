import XCTest
import TaskCore
@testable import PlannerCore

final class DaySectionsTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        c.firstWeekday = 2 // Monday
        return c
    }()

    /// Wednesday 2024-03-13 10:00 UTC.
    private let wednesday = Date(timeIntervalSince1970: 1_710_324_000)

    private func task(_ title: String, start: Int?, on day: Date?, created: TimeInterval = 0) -> TaskItem {
        let item = TaskItem(title: title, plannedDate: day, createdAt: Date(timeIntervalSince1970: created))
        item.startMinuteOfDay = start
        return item
    }

    func testPeriodBoundaries() {
        XCTAssertEqual(DayPeriod(startMinute: nil), .anytime)
        XCTAssertEqual(DayPeriod(startMinute: 0), .morning)
        XCTAssertEqual(DayPeriod(startMinute: 719), .morning)
        XCTAssertEqual(DayPeriod(startMinute: 720), .afternoon)
        XCTAssertEqual(DayPeriod(startMinute: 1079), .afternoon)
        XCTAssertEqual(DayPeriod(startMinute: 1080), .evening)
        XCTAssertEqual(DayPeriod(startMinute: 1439), .evening)
    }

    func testTasksLandInTheirPeriodAndEveryPeriodIsPresent() {
        let tasks = [
            task("free", start: nil, on: wednesday),
            task("coffee", start: 8 * 60, on: wednesday),
            task("lunch", start: 12 * 60, on: wednesday),
            task("dinner", start: 19 * 60, on: wednesday)
        ]
        let sections = DaySections.sections(for: tasks, on: wednesday, calendar: calendar)
        XCTAssertEqual(sections[.anytime]?.map(\.title), ["free"])
        XCTAssertEqual(sections[.morning]?.map(\.title), ["coffee"])
        XCTAssertEqual(sections[.afternoon]?.map(\.title), ["lunch"])
        XCTAssertEqual(sections[.evening]?.map(\.title), ["dinner"])
        XCTAssertEqual(Set(sections.keys), Set(DayPeriod.allCases))
    }

    func testOtherDaysAndUnplannedTasksAreLeftOut() {
        let tomorrow = wednesday.addingTimeInterval(86_400)
        let tasks = [task("later", start: nil, on: tomorrow), task("nowhere", start: nil, on: nil)]
        let sections = DaySections.sections(for: tasks, on: wednesday, calendar: calendar)
        XCTAssertTrue(sections.values.allSatisfy(\.isEmpty))
    }

    func testSortedByStartThenCreationThenTitle() {
        let tasks = [
            task("b", start: 9 * 60, on: wednesday, created: 5),
            task("a", start: 9 * 60, on: wednesday, created: 5),
            task("early", start: 7 * 60, on: wednesday, created: 9),
            task("first", start: 9 * 60, on: wednesday, created: 1)
        ]
        let sections = DaySections.sections(for: tasks, on: wednesday, calendar: calendar)
        XCTAssertEqual(sections[.morning]?.map(\.title), ["early", "first", "a", "b"])
    }

    func testWeekStartsOnTheFirstWeekdayAndHasSevenDays() {
        let week = DaySections.week(containing: wednesday, calendar: calendar)
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(calendar.component(.weekday, from: week[0]), 2)
        XCTAssertTrue(week.contains(calendar.startOfDay(for: wednesday)))
        XCTAssertEqual(week[2], calendar.startOfDay(for: wednesday))
    }

    func testWeekWithSundayAsFirstDay() {
        var us = calendar
        us.firstWeekday = 1
        let week = DaySections.week(containing: wednesday, calendar: us)
        XCTAssertEqual(us.component(.weekday, from: week[0]), 1)
        XCTAssertEqual(week[3], us.startOfDay(for: wednesday))
    }

    func testWeekOfASundayWithMondayFirstEndsOnThatSunday() {
        let sunday = wednesday.addingTimeInterval(4 * 86_400)
        let week = DaySections.week(containing: sunday, calendar: calendar)
        XCTAssertEqual(week[6], calendar.startOfDay(for: sunday))
    }

    func testSuggestedStartStaysInThePartOfTheDay() {
        XCTAssertNil(DayPeriod.anytime.suggestedStart(notBefore: 600))
        XCTAssertEqual(DayPeriod.allCases.map { $0.suggestedStart() }, [nil, 540, 840, 1140])
        XCTAssertEqual(DayPeriod.morning.suggestedStart(notBefore: 601), 615)
        XCTAssertEqual(DayPeriod.morning.suggestedStart(notBefore: 480), 540)
        XCTAssertEqual(DayPeriod.morning.suggestedStart(notBefore: 715), 540, "The part is over: the usual time")
        XCTAssertEqual(DayPeriod.afternoon.suggestedStart(notBefore: 900), 900)
        XCTAssertEqual(DayPeriod.evening.suggestedStart(notBefore: 1439), 1140)
        for period in DayPeriod.allCases {
            for minute in stride(from: 0, to: 1440, by: 7) {
                XCTAssertEqual(DayPeriod(startMinute: period.suggestedStart(notBefore: minute)), period)
            }
        }
    }
}
