import Foundation

/// How a program ramps up. Chosen by the program template of the bank (see `TemplateProfiles`).
struct EngineProfile: Sendable, Equatable {
    /// Share of the target weekly load used in the first week, by level (1 to 5).
    var startFactors: [Int: Double]
    /// Every n-th week is a lighter recovery week. Nil = never.
    var recoveryEvery: Int?

    func startFactor(level: Int) -> Double { startFactors[level] ?? 0.7 }

    static let progressive = EngineProfile(
        startFactors: [1: 0.6, 2: 0.7, 3: 0.8, 4: 0.9, 5: 1.0], recoveryEvery: 4)
    static let gentle = EngineProfile(
        startFactors: [1: 0.5, 2: 0.6, 3: 0.7, 4: 0.8, 5: 0.9], recoveryEvery: 3)
    static let flat = EngineProfile(
        startFactors: [1: 1, 2: 1, 3: 1, 4: 1, 5: 1], recoveryEvery: nil)
}

/// The same table for every program template of the banks. An unknown template id uses `.progressive`.
enum TemplateProfiles {
    static func profile(for templateID: String?) -> EngineProfile {
        switch templateID {
        case "t.sport.gentle_restart": return .gentle
        case "t.sport.simple_weekly", "t.study.steady_weekly": return .flat
        default: return .progressive
        }
    }
}

/// One week of sessions: duration and type of each, in day order.
struct WeekPlan: Equatable {
    var index: Int
    var minutes: [Int]
    var typeIDs: [String?]
    var isLighter: Bool

    var total: Int { minutes.reduce(0, +) }
}

struct SessionEngineInput {
    var sessionCount: Int
    /// Plateau of the weekly load, in minutes.
    var targetWeeklyMinutes: Int
    var typeIDs: [String]
    /// Option ids of the session types that exist in the bank (for the fallbacks below).
    var knownTypeIDs: Set<String>
    var level: Int
    var weeks: Int
    var hasTargetDate: Bool
    var profile: EngineProfile
}

/// Deterministic progression of the weekly load. Pure function of its input: same input, same weeks.
///
/// - The first week starts at a share of the target load that depends on the level.
/// - A normal week adds at most 10 % to the last normal week, until the target load.
/// - Every n-th week (template) is a recovery week at 70 % of the week before.
/// - With a target date, the last week is a taper at 60 % of the peak.
enum SessionEngine {
    static let weights: [String: Double] = [
        "long_session": 1.5, "intervals": 0.8, "strength": 0.8, "active_rest": 0.6
    ]

    static func plan(_ input: SessionEngineInput) -> [WeekPlan] {
        let count = max(input.sessionCount, 1)
        let floorLoad = count * Guardrails.minSessionMinutes
        let ceilingLoad = min(Guardrails.maxWeeklySessionMinutes, count * Guardrails.maxSessionMinutes)
        let target = min(max(input.targetWeeklyMinutes, floorLoad), ceilingLoad)
        var weeks: [WeekPlan] = []
        var lastBuild: Int?
        var lastActual: Int?
        var peak = 0

        for index in 0..<max(input.weeks, 0) {
            let isFinal = index == input.weeks - 1
            let isTaper = input.hasTargetDate && isFinal && input.weeks >= 3
            var isRecovery = false
            if let every = input.profile.recoveryEvery, every > 1 { isRecovery = (index + 1) % every == 0 }
            let isLighter = (isTaper || isRecovery) && lastActual != nil

            let desired: Int
            if isLighter, let previous = lastActual {
                let base = isTaper
                    ? Int(Double(peak) * Guardrails.taperFactor)
                    : Int(Double(previous) * Guardrails.recoveryFactor)
                desired = min(base, previous)
            } else if let build = lastBuild {
                desired = min(Guardrails.increaseCeiling(from: build), target)
            } else {
                desired = Int(Double(target) * input.profile.startFactor(level: input.level))
            }

            let types = assignTypes(count: count, input: input)
            let sessionWeights = types.map { type in type.flatMap { weights[$0] } ?? 1.0 }
            var minutes = allocate(total: desired, weights: sessionWeights, quantum: 5)
            if !isLighter, let build = lastBuild, minutes.reduce(0, +) <= build, build < target {
                // Steps of 5 minutes are too coarse here: use single minutes so the load still moves.
                minutes = allocate(total: desired, weights: sessionWeights, quantum: 1)
            }
            let week = WeekPlan(index: index, minutes: minutes, typeIDs: types, isLighter: isLighter)
            weeks.append(week)
            lastActual = week.total
            peak = max(peak, week.total)
            if !isLighter { lastBuild = week.total }
        }
        return weeks
    }

    /// Splits `total` minutes between sessions in proportion to `weights`, in steps of `quantum`,
    /// each session between the guardrail minimum and maximum. The sum never exceeds `total`
    /// unless the minimum length forces it.
    static func allocate(total: Int, weights: [Double], quantum: Int) -> [Int] {
        guard !weights.isEmpty else { return [] }
        let sum = weights.reduce(0, +)
        let step = max(quantum, 1)
        var result = weights.map { weight -> Int in
            let ideal = Double(total) * weight / sum
            let snapped = Int((ideal / Double(step)).rounded(.down)) * step
            return min(max(snapped, Guardrails.minSessionMinutes), Guardrails.maxSessionMinutes)
        }
        var used = result.reduce(0, +)
        // The minimum length may have pushed the sum above the total: take the excess back from the longest sessions.
        while used > total,
              let longest = result.indices
                .filter({ result[$0] > Guardrails.minSessionMinutes })
                .max(by: { (result[$0], -$0) < (result[$1], -$1) }) {
            result[longest] -= 1
            used -= 1
        }
        let order = weights.indices.sorted { a, b in
            weights[a] != weights[b] ? weights[a] > weights[b] : a < b
        }
        var progressed = true
        while progressed {
            progressed = false
            for index in order where used + step <= total && result[index] + step <= Guardrails.maxSessionMinutes {
                result[index] += step
                used += step
                progressed = true
            }
        }
        return result
    }

    /// Type of each session of a week. The long session, if chosen, comes last (end of the week).
    /// Intervals are replaced by plain endurance for the two lowest levels.
    static func assignTypes(count: Int, input: SessionEngineInput) -> [String?] {
        guard !input.typeIDs.isEmpty else { return Array(repeating: nil, count: count) }
        let fallback: String = input.knownTypeIDs.contains("endurance") ? "endurance" : (input.typeIDs.first ?? "endurance")
        var others: [String] = []
        for id in input.typeIDs where id != "long_session" {
            let adjusted = (id == "intervals" && input.level <= 2) ? fallback : id
            if !others.contains(adjusted) { others.append(adjusted) }
        }
        if others.isEmpty { others = [fallback] }
        let hasLong = input.typeIDs.contains("long_session")
        var result: [String?] = []
        var cursor = 0
        for index in 0..<count {
            if hasLong && index == count - 1 {
                result.append("long_session")
            } else {
                result.append(others[cursor % others.count])
                cursor += 1
            }
        }
        return result
    }
}
