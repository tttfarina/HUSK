import Foundation

/// Safety rules that apply to every program, whoever chose its content (local rules or, later, an AI).
/// They only concern `.session` occurrences (training or study load). Weeks are 7-day windows from the start day.
/// This is organisation help, not medical advice.
public enum Guardrails {
    /// At most this many sessions in a week.
    public static let maxSessionsPerWeek = 6
    /// At least this many days without any session in a week.
    public static let minRestDaysPerWeek = 1
    public static let minSessionMinutes = 10
    public static let maxSessionMinutes = 180
    public static let maxWeeklySessionMinutes = 900
    /// A normal week may not exceed the previous normal week by more than this share.
    /// A recovery week is not a base: the next normal week is compared with the last normal one.
    public static let maxWeeklyIncrease = 0.10
    public static let recoveryFactor = 0.7
    public static let taperFactor = 0.6
    public static let maxOccurrences = 600

    public enum Violation: Hashable, Sendable {
        case tooManySessions(week: Int)
        case noRestDay(week: Int)
        case sessionLength(key: String)
        case weeklyMinutes(week: Int)
        case loadJump(week: Int)
        case lighterWeekNotLighter(week: Int)
        case tooManyOccurrences
    }

    public struct Outcome: Sendable {
        public let program: Program
        /// Occurrences dropped to respect a rule.
        public let removedKeys: [String]
        /// Sessions shortened to respect a rule.
        public let shortenedKeys: [String]

        public var changedAnything: Bool { !removedKeys.isEmpty || !shortenedKeys.isEmpty }
    }

    // MARK: Reading

    /// Minutes of session per week, by week index.
    public static func weeklyMinutes(_ program: Program) -> [Int: Int] {
        var result: [Int: Int] = [:]
        for occurrence in program.occurrences where occurrence.kind == .session {
            result[program.weekIndex(of: occurrence.day), default: 0] += occurrence.durationMinutes
        }
        return result
    }

    /// Every rule broken by the program. Empty = the program is safe.
    public static func violations(in program: Program) -> Set<Violation> {
        var found = Set<Violation>()
        if program.occurrences.count > maxOccurrences { found.insert(.tooManyOccurrences) }
        let sessions = program.occurrences.filter { $0.kind == .session }
        var byWeek: [Int: [PlannedOccurrence]] = [:]
        for session in sessions {
            if !(minSessionMinutes...maxSessionMinutes).contains(session.durationMinutes) {
                found.insert(.sessionLength(key: session.key))
            }
            byWeek[program.weekIndex(of: session.day), default: []].append(session)
        }
        var previousLoad: Int?
        var lastNormalLoad: Int?
        for week in byWeek.keys.sorted() {
            let items = byWeek[week] ?? []
            let load = items.reduce(0) { $0 + $1.durationMinutes }
            if items.count > maxSessionsPerWeek { found.insert(.tooManySessions(week: week)) }
            if Set(items.map(\.day)).count > 7 - minRestDaysPerWeek { found.insert(.noRestDay(week: week)) }
            if load > maxWeeklySessionMinutes { found.insert(.weeklyMinutes(week: week)) }
            let isLighter = items.contains { $0.isLighterWeek }
            if isLighter {
                if let previousLoad, load > previousLoad { found.insert(.lighterWeekNotLighter(week: week)) }
            } else {
                if let lastNormalLoad, load > increaseCeiling(from: lastNormalLoad) { found.insert(.loadJump(week: week)) }
                lastNormalLoad = load
            }
            previousLoad = load
        }
        return found
    }

    /// Largest load allowed after a normal week of `load` minutes.
    public static func increaseCeiling(from load: Int) -> Int {
        Int((Double(load) * (1 + maxWeeklyIncrease) + 1e-9).rounded(.down))
    }

    // MARK: Repairing

    /// Brings a program back inside the rules by shortening, then dropping, the last sessions.
    /// A safe program comes back unchanged.
    public static func enforce(_ program: Program) -> Outcome {
        var items = program.occurrences
        var removed: [String] = []
        var shortened = Set<String>()

        // Session lengths.
        for index in items.indices where items[index].kind == .session {
            let clamped = Swift.min(Swift.max(items[index].durationMinutes, minSessionMinutes), maxSessionMinutes)
            if clamped != items[index].durationMinutes {
                items[index].durationMinutes = clamped
                shortened.insert(items[index].key)
            }
        }

        // Too many occurrences: keep the earliest.
        if items.count > maxOccurrences {
            let kept = Program.ordered(items).prefix(maxOccurrences)
            let keptKeys = Set(kept.map(\.key))
            removed += items.filter { !keptKeys.contains($0.key) }.map(\.key)
            items = items.filter { keptKeys.contains($0.key) }
        }

        func drop(_ keys: [String]) {
            guard !keys.isEmpty else { return }
            let set = Set(keys)
            removed += keys
            items.removeAll { set.contains($0.key) }
        }

        func weekSessions(_ week: Int) -> [PlannedOccurrence] {
            Program.ordered(items.filter { $0.kind == .session && program.weekIndex(of: $0.day) == week })
        }

        func shorten(_ week: Int, toTotal cap: Int) {
            let sessions = weekSessions(week)
            let load = sessions.reduce(0) { $0 + $1.durationMinutes }
            guard load > cap, load > 0 else { return }
            for session in sessions {
                let scaled = Swift.max(minSessionMinutes, session.durationMinutes * cap / load)
                if let index = items.firstIndex(where: { $0.key == session.key }), scaled < items[index].durationMinutes {
                    items[index].durationMinutes = scaled
                    shortened.insert(session.key)
                }
            }
            // Minimum lengths may still leave too much: drop the last sessions.
            var current = weekSessions(week)
            while current.reduce(0, { $0 + $1.durationMinutes }) > cap, let last = current.last {
                drop([last.key])
                current.removeLast()
            }
        }

        let weeks = Set(items.filter { $0.kind == .session }.map { program.weekIndex(of: $0.day) }).sorted()

        // Per week: rest day, session count, total minutes.
        for week in weeks {
            var sessions = weekSessions(week)
            let allowedDays = 7 - minRestDaysPerWeek
            let days = Array(Set(sessions.map(\.day))).sorted()
            if days.count > allowedDays {
                let extra = Set(days.dropFirst(allowedDays))
                drop(sessions.filter { extra.contains($0.day) }.map(\.key))
                sessions = weekSessions(week)
            }
            if sessions.count > maxSessionsPerWeek {
                drop(sessions.dropFirst(maxSessionsPerWeek).map(\.key))
            }
            shorten(week, toTotal: maxWeeklySessionMinutes)
        }

        // Across weeks: no jump above the ceiling, and a lighter week is lighter.
        var previousLoad: Int?
        var lastNormalLoad: Int?
        for week in weeks {
            let sessions = weekSessions(week)
            if sessions.isEmpty { continue }
            let isLighter = sessions.contains { $0.isLighterWeek }
            if isLighter {
                if let previousLoad { shorten(week, toTotal: previousLoad) }
            } else if let lastNormalLoad {
                shorten(week, toTotal: increaseCeiling(from: lastNormalLoad))
            }
            let load = weekSessions(week).reduce(0) { $0 + $1.durationMinutes }
            previousLoad = load
            if !isLighter { lastNormalLoad = load }
        }

        var safe = program
        safe.occurrences = items
        return Outcome(program: safe, removedKeys: removed, shortenedKeys: shortened.sorted())
    }
}
