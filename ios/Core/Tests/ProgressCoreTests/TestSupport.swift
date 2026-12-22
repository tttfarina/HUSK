import Foundation
@testable import ProgressCore

/// UTC calendar, so the tests give the same result on every machine.
let testCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

/// Noon UTC of the day `offset` days after 2025-03-03 (a Monday).
func noon(_ offset: Int) -> Date {
    let base = Date(timeIntervalSince1970: 1_741_003_200) // 2025-03-03 12:00 UTC
    return testCalendar.date(byAdding: .day, value: offset, to: base)!
}

/// A state that did one task on each of the given days.
func state(afterTasksOnDays days: [Int]) -> ProgressState {
    var value = ProgressState()
    for day in days { value.record(.taskCompleted, on: noon(day), calendar: testCalendar) }
    return value
}

/// A small deterministic generator (no randomness: the same numbers on every run).
struct SeededGenerator {
    private var seed: UInt64
    init(_ seed: UInt64) { self.seed = seed }
    mutating func next(_ bound: Int) -> Int {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int((seed >> 33) % UInt64(bound))
    }
}
