import Foundation
@testable import PlannerCore

/// Fixed calendars and block builders. No real clock anywhere in these tests.
enum TestSupport {
    static func calendar(_ zone: String) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: zone)!
        return c
    }

    static let utc = calendar("UTC")
    static let paris = calendar("Europe/Paris")

    static func day(_ year: Int, _ month: Int, _ day: Int, calendar: Calendar = utc) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, calendar: Calendar = utc) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    static func block(
        _ title: String = "b", start: Int, duration: Int,
        done: Bool = false, replan: Bool = false
    ) -> PlannerBlock {
        PlannerBlock(title: title, startMinute: start, durationMinutes: duration, isDone: done, needsReplanning: replan)
    }

    /// Minutes from "HH:mm".
    static func m(_ hour: Int, _ minute: Int = 0) -> Int { hour * 60 + minute }
}
