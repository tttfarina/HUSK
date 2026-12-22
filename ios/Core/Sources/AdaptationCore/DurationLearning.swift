import Foundation
import TaskCore

/// How a finished task felt. Optional, and only kept on the device.
public enum TaskFeeling: String, CaseIterable, Codable, Sendable {
    case easier
    case asPlanned
    case harder
}

/// One finished task: what was planned and what the timer measured.
public struct DurationObservation: Equatable, Sendable {
    public let estimatedMinutes: Int
    public let actualMinutes: Int

    public init(estimatedMinutes: Int, actualMinutes: Int) {
        self.estimatedMinutes = estimatedMinutes
        self.actualMinutes = actualMinutes
    }
}

/// A duration the app can propose, never applies by itself.
public struct LearnedDuration: Equatable, Sendable {
    /// Proposed estimate, in minutes.
    public let minutes: Int
    /// Learned ratio actual / estimated, in thousandths (1500 = one and a half times longer).
    public let ratioMilli: Int
}

/// Learning of the usual duration of a kind of task (a domain). Integers only: the same history always gives the
/// same answer. See docs/specs/adaptation-quotidienne.md.
public enum DurationLearning {
    /// Ratio actual / estimated in thousandths, rounded to the nearest. A zero estimate never happens (1 minute minimum).
    public static func ratioMilli(_ observation: DurationObservation) -> Int {
        let estimated = max(observation.estimatedMinutes, 1)
        return (max(observation.actualMinutes, 0) * 1000 + estimated / 2) / estimated
    }

    /// Median of a list (the mean of the two middle values, rounded down, when the count is even).
    static func median(_ values: [Int]) -> Int {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let middle = sorted.count / 2
        if sorted.count % 2 == 1 { return sorted[middle] }
        return (sorted[middle - 1] + sorted[middle]) / 2
    }

    /// The ratios that count: the most recent ones, without the atypical ones (farther from the median than
    /// `outlierFactor` times the spread, itself never under `minToleranceMilli`).
    static func keptRatios(_ observations: [DurationObservation]) -> [Int] {
        let recent = observations.suffix(AdaptationLimits.maxObservations).map(ratioMilli)
        guard !recent.isEmpty else { return [] }
        let center = median(recent)
        let spread = median(recent.map { abs($0 - center) })
        let tolerance = max(spread * AdaptationLimits.outlierFactor, AdaptationLimits.minToleranceMilli)
        return recent.filter { abs($0 - center) <= tolerance }
    }

    /// The learned ratio of a kind of task (observations from the oldest to the newest), in thousandths bounded to
    /// 0.5...3; nil while fewer than 3 usable observations exist.
    public static func learnedRatioMilli(_ observations: [DurationObservation]) -> Int? {
        let kept = keptRatios(observations)
        guard kept.count >= AdaptationLimits.minObservations else { return nil }
        return min(max(median(kept), AdaptationLimits.minRatioMilli), AdaptationLimits.maxRatioMilli)
    }

    /// The estimate scaled by the ratio: rounded to 5 minutes from 10 minutes up, kept in the valid range.
    public static func suggestedMinutes(forEstimated estimated: Int, ratioMilli: Int) -> Int {
        let raw = (max(estimated, 1) * ratioMilli + 500) / 1000
        let rounded = raw >= 10 ? (raw + 2) / 5 * 5 : raw
        return min(max(rounded, TaskLimits.minMinutes), TaskLimits.maxMinutes)
    }

    /// What to propose for a task of `estimated` minutes, or nil: not enough history, or a gap too small to matter
    /// (under 5 minutes or under 20 % of the estimate).
    public static func proposal(forEstimated estimated: Int, observations: [DurationObservation]) -> LearnedDuration? {
        guard let ratio = learnedRatioMilli(observations) else { return nil }
        let suggested = suggestedMinutes(forEstimated: estimated, ratioMilli: ratio)
        let gap = abs(suggested - estimated)
        guard gap >= AdaptationLimits.proposalMinGapMinutes,
              gap * 100 >= AdaptationLimits.proposalMinGapPercent * max(estimated, 1) else { return nil }
        return LearnedDuration(minutes: suggested, ratioMilli: ratio)
    }
}
