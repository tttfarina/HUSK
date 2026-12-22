import Foundation

/// The three screens of the welcome. Raw values are stored to resume after an interruption.
public enum OnboardingStep: String, CaseIterable, Sendable {
    case introduction
    case goal
    case firstAction

    public var next: OnboardingStep? {
        switch self {
        case .introduction: return .goal
        case .goal: return .firstAction
        case .firstAction: return nil
        }
    }

    public var previous: OnboardingStep? {
        switch self {
        case .introduction: return nil
        case .goal: return .introduction
        case .firstAction: return .goal
        }
    }

    /// 0-based position, for the three discreet dots.
    public var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}
