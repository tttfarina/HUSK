import XCTest
@testable import ConversationCore

final class AssistantGreetingTests: XCTestCase {
    private let calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.locale = Locale(identifier: "fr_FR")
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }()

    private func greeting(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) throws -> AssistantGreeting {
        let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        return AssistantGreeting.current(at: try XCTUnwrap(calendar.date(from: parts)), calendar: calendar)
    }

    /// 10 to 12 March 2026: Tuesday to Thursday.
    func testTheTimeOfDayOnAnOrdinaryDay() throws {
        XCTAssertEqual(try greeting(2026, 3, 10, 5), .morning)
        XCTAssertEqual(try greeting(2026, 3, 10, 11, 59), .morning)
        XCTAssertEqual(try greeting(2026, 3, 10, 12), .afternoon)
        XCTAssertEqual(try greeting(2026, 3, 10, 17, 59), .afternoon)
        XCTAssertEqual(try greeting(2026, 3, 10, 18), .evening)
        XCTAssertEqual(try greeting(2026, 3, 11, 0), .evening)
        XCTAssertEqual(try greeting(2026, 3, 11, 4, 59), .evening)
    }

    func testTheWeekendDuringTheDayOnly() throws {
        XCTAssertEqual(try greeting(2026, 3, 14, 10), .weekend)
        XCTAssertEqual(try greeting(2026, 3, 15, 15), .weekend)
        XCTAssertEqual(try greeting(2026, 3, 14, 20), .evening)
        XCTAssertEqual(try greeting(2026, 3, 13, 10), .morning)
    }

    func testFestivePeriodsWinAndHaveExactEdges() throws {
        XCTAssertNotEqual(try greeting(2026, 12, 19, 10), .holidays)
        XCTAssertEqual(try greeting(2026, 12, 20, 0), .holidays)
        XCTAssertEqual(try greeting(2026, 12, 31, 23, 59), .holidays)
        XCTAssertEqual(try greeting(2027, 1, 1, 0), .newYear)
        XCTAssertEqual(try greeting(2027, 1, 7, 23), .newYear)
        XCTAssertNotEqual(try greeting(2027, 1, 8, 10), .newYear)
        XCTAssertEqual(try greeting(2026, 10, 31, 10), .halloween)
        XCTAssertNotEqual(try greeting(2026, 11, 1, 10), .halloween)
    }

    func testTheDayIsTheOneOfThePersonsTimeZone() throws {
        var tokyo = calendar
        tokyo.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 9 * 3600))
        let lastEveningInLondon = try XCTUnwrap(
            calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 20)))
        XCTAssertEqual(AssistantGreeting.current(at: lastEveningInLondon, calendar: calendar), .holidays)
        XCTAssertEqual(AssistantGreeting.current(at: lastEveningInLondon, calendar: tokyo), .newYear)
    }
}
