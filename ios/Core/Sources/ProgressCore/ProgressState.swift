import Foundation

/// An action that counts for the day. Only useful actions: nothing is ever counted against the person.
public enum ProgressActivity: Equatable, Sendable {
    case taskCompleted
    /// A finished timer, with the minutes it measured.
    case timerCompleted(minutes: Int)
    /// A day planned or an approved plan.
    case planningDone
}

/// What a recorded action changed.
public struct ProgressUpdate: Equatable, Sendable {
    /// True when this action made the day active (the first one of the day).
    public let becameActiveDay: Bool
    public let previousStage: GrowthStage
    public let stage: GrowthStage
    public var didAdvance: Bool { stage > previousStage }
}

/// The calm pose of the element. "Resting" is a pose only: it never costs anything.
public enum GrowthPose: Equatable, Sendable {
    case awake
    case resting
}

/// The local counter of the Progression screen. Pure value: no storage, no clock (dates are passed in).
///
/// Guarantees (tested):
/// - `energy`, `activeDays`, `tasksCompleted`, `focusMinutes` and the stage only ever go up;
/// - a day without action changes nothing ("days of forgiveness", unlimited);
/// - the same actions on the same dates always give the same state (deterministic).
public struct ProgressState: Codable, Equatable, Sendable {
    public private(set) var energy: Int
    public private(set) var activeDays: Int
    public private(set) var tasksCompleted: Int
    public private(set) var focusMinutes: Int
    /// Start of the last active day. Nil until the first action.
    public private(set) var lastActiveDay: Date?
    /// Highest stage ever reached. Kept next to the energy so that a later change of the thresholds can never lower
    /// the stage of an existing element.
    public private(set) var highestStage: GrowthStage
    /// What the person chose to grow. Nil until chosen (the energy is already counted meanwhile).
    public var element: GrowingElement?
    /// False when the person turned the element and the counting off: nothing is recorded, nothing shown.
    public var isEnabled: Bool
    /// False when the growth animation is turned off in the app (in addition to "Reduce motion").
    public var animatesGrowth: Bool

    public init(
        energy: Int = 0, activeDays: Int = 0, tasksCompleted: Int = 0, focusMinutes: Int = 0,
        lastActiveDay: Date? = nil, highestStage: GrowthStage = .seed, element: GrowingElement? = nil,
        isEnabled: Bool = true, animatesGrowth: Bool = true
    ) {
        let safeEnergy = min(max(0, energy), GrowthRules.maxCounter)
        self.energy = safeEnergy
        self.activeDays = min(max(0, activeDays), GrowthRules.maxCounter)
        self.tasksCompleted = min(max(0, tasksCompleted), GrowthRules.maxCounter)
        self.focusMinutes = min(max(0, focusMinutes), GrowthRules.maxCounter)
        self.lastActiveDay = lastActiveDay
        self.highestStage = max(highestStage, GrowthRules.stage(forEnergy: safeEnergy))
        self.element = element
        self.isEnabled = isEnabled
        self.animatesGrowth = animatesGrowth
    }

    /// The current stage. Never lower than a stage already reached.
    public var stage: GrowthStage { max(highestStage, GrowthRules.stage(forEnergy: energy)) }

    /// Progress toward the next stage (for the ring).
    public var progress: StageProgress { GrowthRules.progress(energy: energy, stage: stage) }

    public var cosmetics: [GrowthCosmetic] { GrowthRules.cosmetics(forEnergy: energy) }

    /// "Resting" after `restingAfterDays` days without action, once at least one day was active. Pose only.
    public func pose(now: Date, calendar: Calendar = .current) -> GrowthPose {
        guard let last = lastActiveDay else { return .awake }
        let days = calendar.dateComponents([.day], from: last, to: calendar.startOfDay(for: now)).day ?? 0
        return days >= GrowthRules.restingAfterDays ? .resting : .awake
    }

    /// Records one action done at `date`.
    /// - The first action of a calendar day makes it an active day: +1 active day, + `energyPerActiveDay`.
    /// - A date on or before the last active day adds no energy (the clock may have moved back: never counted twice).
    /// - Does nothing while the element is turned off.
    @discardableResult
    public mutating func record(_ activity: ProgressActivity, on date: Date, calendar: Calendar = .current) -> ProgressUpdate {
        let before = stage
        guard isEnabled else { return ProgressUpdate(becameActiveDay: false, previousStage: before, stage: before) }

        switch activity {
        case .taskCompleted:
            tasksCompleted = min(tasksCompleted + 1, GrowthRules.maxCounter)
        case .timerCompleted(let minutes):
            let counted = min(max(0, minutes), GrowthRules.maxMinutesPerRun)
            focusMinutes = min(focusMinutes + counted, GrowthRules.maxCounter)
        case .planningDone:
            break
        }

        let day = calendar.startOfDay(for: date)
        var becameActive = false
        if lastActiveDay == nil || day > lastActiveDay! {
            lastActiveDay = day
            activeDays = min(activeDays + 1, GrowthRules.maxCounter)
            energy = min(energy + GrowthRules.energyPerActiveDay, GrowthRules.maxCounter)
            becameActive = true
        }
        highestStage = max(highestStage, GrowthRules.stage(forEnergy: energy))
        return ProgressUpdate(becameActiveDay: becameActive, previousStage: before, stage: stage)
    }
}
