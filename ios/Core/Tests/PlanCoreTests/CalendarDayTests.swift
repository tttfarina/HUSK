import XCTest
@testable import PlanCore

final class CalendarDayTests: XCTestCase {
    func testWeekdaysOfKnownDays() {
        XCTAssertEqual(CalendarDay(year: 1970, month: 1, day: 1).weekday, .thu)
        XCTAssertEqual(CalendarDay(year: 2026, month: 12, day: 22).weekday, .tue)
        XCTAssertEqual(CalendarDay(year: 2027, month: 3, day: 28).weekday, .sun)
        XCTAssertEqual(CalendarDay(year: 2000, month: 2, day: 29).weekday, .tue)
    }

    func testOrdinalRoundTripAndArithmetic() {
        let day = CalendarDay(year: 2027, month: 3, day: 28)
        XCTAssertEqual(CalendarDay(ordinal: day.ordinal), day)
        XCTAssertEqual(day.adding(days: 1), CalendarDay(year: 2027, month: 3, day: 29))
        XCTAssertEqual(day.adding(days: 4), CalendarDay(year: 2027, month: 4, day: 1))
        XCTAssertEqual(CalendarDay(year: 2026, month: 12, day: 28).days(until: CalendarDay(year: 2027, month: 4, day: 25)), 118)
        XCTAssertEqual(CalendarDay(year: 2028, month: 2, day: 28).adding(days: 1), CalendarDay(year: 2028, month: 2, day: 29))
        XCTAssertEqual(CalendarDay(year: 2028, month: 12, day: 31).adding(days: 1), CalendarDay(year: 2029, month: 1, day: 1))
    }

    func testNextWeekdayIsStrictlyAfter() {
        let tuesday = Fixtures.today
        XCTAssertEqual(tuesday.next(.mon), Fixtures.nextMonday)
        XCTAssertEqual(Fixtures.nextMonday.next(.mon), Fixtures.nextMonday.adding(days: 7))
        XCTAssertEqual(tuesday.next(.tue), tuesday.adding(days: 7))
        XCTAssertEqual(tuesday.next(.wed), tuesday.adding(days: 1))
    }

    func testIsoStringAndParsing() {
        XCTAssertEqual(CalendarDay(year: 2027, month: 3, day: 5).isoString, "2027-03-05")
        XCTAssertEqual(CalendarDay(iso: "2027-03-05"), CalendarDay(year: 2027, month: 3, day: 5))
        XCTAssertNil(CalendarDay(iso: "2027-02-30"))
        XCTAssertNil(CalendarDay(iso: "nope"))
        XCTAssertNil(CalendarDay(iso: "2027-13-01"))
    }

    func testCodableUsesTheIsoText() throws {
        let data = try JSONEncoder().encode([CalendarDay(year: 2027, month: 3, day: 5)])
        XCTAssertEqual(String(data: data, encoding: .utf8), "[\"2027-03-05\"]")
        XCTAssertEqual(try JSONDecoder().decode([CalendarDay].self, from: data).first, CalendarDay(year: 2027, month: 3, day: 5))
        XCTAssertThrowsError(try JSONDecoder().decode([CalendarDay].self, from: Data("[\"x\"]".utf8)))
    }

    func testConversionWithACalendarAcrossTheSpringClockChange() {
        // Paris: 2027-03-28 has 23 hours. Day arithmetic must not care.
        let day = CalendarDay(year: 2027, month: 3, day: 28)
        let start = day.startOfDay(calendar: Fixtures.paris)
        XCTAssertEqual(CalendarDay(date: start, calendar: Fixtures.paris), day)
        let next = day.adding(days: 1).startOfDay(calendar: Fixtures.paris)
        XCTAssertEqual(next.timeIntervalSince(start), 23 * 3600, accuracy: 1)
        XCTAssertEqual(CalendarDay(date: next, calendar: Fixtures.paris), CalendarDay(year: 2027, month: 3, day: 29))
        // And the autumn change (25 hours).
        let autumn = CalendarDay(year: 2027, month: 10, day: 31)
        XCTAssertEqual(
            autumn.adding(days: 1).startOfDay(calendar: Fixtures.paris)
                .timeIntervalSince(autumn.startOfDay(calendar: Fixtures.paris)), 25 * 3600, accuracy: 1)
    }
}
