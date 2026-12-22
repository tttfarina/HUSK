import Foundation
import IntentCore

/// When "something came up" starts.
public enum UnexpectedStart: String, CaseIterable, Equatable, Sendable {
    case now
    /// A little later (`AdaptationLimits.laterOffsetMinutes` from now).
    case later
}

/// What the person asked for, with every answer of the closed questions.
public enum QuickActionRequest: Equatable, Sendable {
    case tired
    /// Time left, in minutes. Nil = the rest of the day.
    case shortOnTime(availableMinutes: Int?)
    case unexpected(minutes: Int, start: UnexpectedStart)
    /// From the gauge of a heavy day: move one flexible task.
    case lighten
}

/// The closed questions of a quick action. A pure value: the screen shows `step` and sends the answer back.
/// Tired: no question. Short on time: how much time is left (1 h, 2 h, 3 h, the rest of the day).
/// Something came up: how long (30 min, 1 h, 2 h), then when (now, later).
public struct QuickActionFlow: Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        case askTimeLeft
        case askDuration
        case askStart(minutes: Int)
        case ready(QuickActionRequest)
    }

    /// Closed answers of "how much time is left?". Nil = the rest of the day.
    public static let timeLeftChoices: [Int?] = [60, 120, 180, nil]
    /// Closed answers of "how long will it last?".
    public static let unexpectedDurations = [30, 60, 120]
    /// A duration read in the sentence is accepted in these ranges (the questions are skipped).
    public static let acceptedTimeLeft = 15...720
    public static let acceptedDuration = 5...480

    public let kind: QuickActionKind
    public private(set) var step: Step

    /// `minutes`: a duration already read in the sentence ("I have 2 hours"), if any.
    public init(kind: QuickActionKind, minutes: Int? = nil) {
        self.kind = kind
        switch kind {
        case .tired:
            step = .ready(.tired)
        case .shortOnTime:
            if let minutes, Self.acceptedTimeLeft.contains(minutes) {
                step = .ready(.shortOnTime(availableMinutes: minutes))
            } else {
                step = .askTimeLeft
            }
        case .unexpected:
            if let minutes, Self.acceptedDuration.contains(minutes) {
                step = .askStart(minutes: minutes)
            } else {
                step = .askDuration
            }
        }
    }

    public var request: QuickActionRequest? {
        if case .ready(let request) = step { return request }
        return nil
    }

    /// Answers "how much time is left?". An answer outside the closed list is ignored.
    public mutating func chooseTimeLeft(_ minutes: Int?) {
        guard step == .askTimeLeft, Self.timeLeftChoices.contains(where: { $0 == minutes }) else { return }
        step = .ready(.shortOnTime(availableMinutes: minutes))
    }

    /// Answers "how long will it last?". An answer outside the closed list is ignored.
    public mutating func chooseDuration(_ minutes: Int) {
        guard step == .askDuration, Self.unexpectedDurations.contains(minutes) else { return }
        step = .askStart(minutes: minutes)
    }

    public mutating func chooseStart(_ start: UnexpectedStart) {
        guard case .askStart(let minutes) = step else { return }
        step = .ready(.unexpected(minutes: minutes, start: start))
    }

    /// Id of the sentence of the bank that asks the current question; nil once ready.
    public var questionMessageID: String? {
        switch step {
        case .askTimeLeft: return AdaptationMessage.askTimeLeft
        case .askDuration: return AdaptationMessage.askDuration
        case .askStart: return AdaptationMessage.askStart
        case .ready: return nil
        }
    }

    /// Key of the String Catalog for the label of a duration answer ("1 h", "30 min", "the rest of the day").
    public static func durationLabelKey(_ minutes: Int?) -> String {
        guard let minutes else { return "adaptation.duration.restOfDay" }
        return "adaptation.duration.\(minutes)"
    }

    /// Key of the String Catalog for the label of a start answer.
    public static func startLabelKey(_ start: UnexpectedStart) -> String { "adaptation.start.\(start.rawValue)" }
}
