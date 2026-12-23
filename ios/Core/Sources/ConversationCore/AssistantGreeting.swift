import Foundation

/// Which greeting the empty assistant screen shows. A short festive period wins over the weekend, which wins over the
/// time of day. The app layer turns the case into a sentence of its String Catalog (`assistant.hello.<raw value>`,
/// and `assistant.hello.<raw value>.name` when the person gave their name).
public enum AssistantGreeting: String, CaseIterable, Sendable {
    /// 1 to 7 January.
    case newYear
    /// 31 October.
    case halloween
    /// 20 to 31 December.
    case holidays
    /// Saturday and Sunday (as the calendar of the person defines them), during the day.
    case weekend
    case morning, afternoon, evening

    public static func current(at date: Date, calendar: Calendar) -> AssistantGreeting {
        // Months and days are read in the Gregorian calendar, whatever calendar the iPhone displays.
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.month, .day, .hour], from: date)
        switch (parts.month ?? 0, parts.day ?? 0) {
        case (1, 1...7): return .newYear
        case (10, 31): return .halloween
        case (12, 20...31): return .holidays
        default: break
        }
        let hour = parts.hour ?? 12
        let isDaytime = (5..<18).contains(hour)
        if isDaytime && calendar.isDateInWeekend(date) { return .weekend }
        switch hour {
        case 5..<12: return .morning
        case 12..<18: return .afternoon
        default: return .evening
        }
    }
}
