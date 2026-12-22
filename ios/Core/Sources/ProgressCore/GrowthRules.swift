import Foundation

// The growth rules, in one place. Everything here is a plain constant or a pure function: no clock, no storage,
// no iOS API. The one rule that never changes: growth only goes up. Nothing in this module removes energy, lowers a
// stage or counts a missed day.

/// The eight stages of the growing element, from the seed to the full bloom.
/// The raw value is the position (0...7) and is used by the drawing.
public enum GrowthStage: Int, CaseIterable, Comparable, Codable, Sendable {
    case seed = 0
    case sprout       // germe
    case shoot        // pousse
    case youngPlant   // jeune plante
    case buds         // bourgeons
    case flowers      // fleurs
    case shrub        // arbuste
    case fullBloom    // floraison complete

    public static func < (lhs: GrowthStage, rhs: GrowthStage) -> Bool { lhs.rawValue < rhs.rawValue }

    /// The stage after this one, nil for the last.
    public var next: GrowthStage? { GrowthStage(rawValue: rawValue + 1) }
    public static let last = GrowthStage.fullBloom
}

/// What the person grows. The three drawings are original and made in code.
public enum GrowingElement: String, CaseIterable, Codable, Sendable, Identifiable {
    /// A small plant that shoots up.
    case sprout
    /// A little tree.
    case tree
    /// A corner of garden.
    case garden

    public var id: String { rawValue }
}

/// Small extras drawn once the last stage is reached. They never end the game: they simply add life.
public enum GrowthCosmetic: Int, CaseIterable, Codable, Sendable {
    case butterfly = 0
    case fruit
    case sparkles
}

/// How far the element is from its next stage.
public struct StageProgress: Equatable, Sendable {
    public let stage: GrowthStage
    /// Nil on the last stage.
    public let next: GrowthStage?
    /// 0...1 toward the next stage. 1 on the last stage.
    public let fraction: Double
    /// Energy still needed for the next stage, nil on the last stage.
    public let energyToNext: Int?
    /// Active days still needed for the next stage, rounded up (at least 1), nil on the last stage.
    public var activeDaysToNext: Int? {
        energyToNext.map { max(1, ($0 + GrowthRules.energyPerActiveDay - 1) / GrowthRules.energyPerActiveDay) }
    }
}

public enum GrowthRules {
    /// Energy given by an active day. Given once per calendar day, whatever the number of actions that day.
    public static let energyPerActiveDay = 10

    /// Energy at which each stage starts. Index = stage raw value. Strictly increasing.
    /// With 10 energy per active day, the stages come after 1, 3, 6, 10, 15, 21 and 30 active days:
    /// quick at the beginning (a first reward on day one), slower later, and never out of reach.
    public static let stageThresholds: [Int] = [0, 10, 30, 60, 100, 150, 210, 300]

    /// After the last stage, each `cosmeticStep` of energy adds one cosmetic (3 at most).
    public static let cosmeticStep = 150

    /// Number of days without any action after which the element "rests" (a calm pose, nothing is lost).
    public static let restingAfterDays = 2

    /// Longest focus time counted for one run (one day): a forgotten timer must not distort the total.
    public static let maxMinutesPerRun = 24 * 60

    /// Upper bound of every counter, so that nothing can overflow.
    public static let maxCounter = 1_000_000

    /// The stage of an energy value: the highest stage whose threshold is reached.
    public static func stage(forEnergy energy: Int) -> GrowthStage {
        var result = GrowthStage.seed
        for stage in GrowthStage.allCases where energy >= stageThresholds[stage.rawValue] { result = stage }
        return result
    }

    /// Progress toward the next stage, for the ring. `stage` may be higher than the one of `energy` (a stage
    /// already reached is never given back): the ring is then full for the next one it compares to.
    public static func progress(energy: Int, stage: GrowthStage? = nil) -> StageProgress {
        let current = max(stage ?? .seed, self.stage(forEnergy: energy))
        guard let next = current.next else {
            return StageProgress(stage: current, next: nil, fraction: 1, energyToNext: nil)
        }
        let start = stageThresholds[current.rawValue]
        let end = stageThresholds[next.rawValue]
        let fraction = min(1, max(0, Double(energy - start) / Double(end - start)))
        return StageProgress(stage: current, next: next, fraction: fraction, energyToNext: max(0, end - energy))
    }

    /// The cosmetics unlocked by an energy value (none before the last stage).
    public static func cosmetics(forEnergy energy: Int) -> [GrowthCosmetic] {
        let last = stageThresholds[GrowthStage.last.rawValue]
        guard energy >= last else { return [] }
        let count = min(GrowthCosmetic.allCases.count, (energy - last) / cosmeticStep)
        return Array(GrowthCosmetic.allCases.prefix(count))
    }
}
