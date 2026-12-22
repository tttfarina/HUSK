import Foundation

/// The four screens of the welcome (introduction, assistant name, goal, first action). Raw values are stored to resume after an interruption.
public enum OnboardingStep: String, CaseIterable, Sendable {
    case introduction
    /// "What do you want to call your assistant?" (can be skipped).
    case assistantName
    case goal
    case firstAction

    public var next: OnboardingStep? {
        switch self {
        case .introduction: return .assistantName
        case .assistantName: return .goal
        case .goal: return .firstAction
        case .firstAction: return nil
        }
    }

    public var previous: OnboardingStep? {
        switch self {
        case .introduction: return nil
        case .assistantName: return .introduction
        case .goal: return .assistantName
        case .firstAction: return .goal
        }
    }

    /// 0-based position, for the discreet dots.
    public var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}
