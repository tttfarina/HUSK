import Foundation

/// Day of the week, ISO 8601 (Monday = 1). Option ids match the answers of the banks ("mon", "tue"...).
public enum Weekday: Int, CaseIterable, Codable, Comparable, Sendable {
    case mon = 1, tue, wed, thu, fri, sat, sun

    public var optionID: String {
        switch self {
        case .mon: return "mon"
        case .tue: return "tue"
        case .wed: return "wed"
        case .thu: return "thu"
        case .fri: return "fri"
        case .sat: return "sat"
        case .sun: return "sun"
        }
    }

    public init?(optionID: String) {
        guard let match = Weekday.allCases.first(where: { $0.optionID == optionID }) else { return nil }
        self = match
    }

    public static func < (a: Weekday, b: Weekday) -> Bool { a.rawValue < b.rawValue }
}

/// A calendar day without any time zone: year, month, day.
/// All the plan arithmetic uses this type, so a clock change can never move a session by a day.
/// A `Calendar` is only needed at the edges (from or to a `Date`).
public struct CalendarDay: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    /// Not checked: use `init(ordinal:)` or `init(iso:)` for a value that must be a real day.
    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Days since 1970-01-01 (proleptic Gregorian calendar).
    public var ordinal: Int {
        var y = year
        let m = month
        if m <= 2 { y -= 1 }
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let shifted = m > 2 ? m - 3 : m + 9
        let doy = (153 * shifted + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    public init(ordinal: Int) {
        let z = ordinal + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        self.init(year: y, month: m, day: d)
    }

    /// "2027-03-28". Nil when the text is not a real day.
    public init?(iso: String) {
        let parts = iso.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        let candidate = CalendarDay(year: y, month: m, day: d)
        guard CalendarDay(ordinal: candidate.ordinal) == candidate else { return nil }
        self = candidate
    }

    public var isoString: String {
        let y = String(format: "%04d", year)
        let m = String(format: "%02d", month)
        let d = String(format: "%02d", day)
        return "\(y)-\(m)-\(d)"
    }

    public var description: String { isoString }

    public var weekday: Weekday {
        let index = ((ordinal + 3) % 7 + 7) % 7 + 1   // 1970-01-01 was a Thursday (4)
        return Weekday(rawValue: index) ?? .mon
    }

    public func adding(days: Int) -> CalendarDay { CalendarDay(ordinal: ordinal + days) }

    /// Days from `self` to `other` (negative when `other` is earlier).
    public func days(until other: CalendarDay) -> Int { other.ordinal - ordinal }

    public static func < (a: CalendarDay, b: CalendarDay) -> Bool { a.ordinal < b.ordinal }

    /// The next given weekday strictly after this day (a Monday asks for the Monday a week later).
    public func next(_ weekday: Weekday) -> CalendarDay {
        let delta = (weekday.rawValue - self.weekday.rawValue + 7) % 7
        return adding(days: delta == 0 ? 7 : delta)
    }

    // MARK: Edges

    public init(date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// Start of the day in `calendar`, which is what planner blocks store as their planned date.
    public func startOfDay(calendar: Calendar) -> Date {
        let components = DateComponents(year: year, month: month, day: day)
        let date = calendar.date(from: components) ?? Date(timeIntervalSince1970: TimeInterval(ordinal) * 86_400)
        return calendar.startOfDay(for: date)
    }

    // MARK: Codable (as "yyyy-MM-dd")

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let value = CalendarDay(iso: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a day")
        }
        self = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(isoString)
    }
}
