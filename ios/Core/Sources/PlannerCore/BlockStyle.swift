import Foundation

/// Closed list of block icons. The raw value is what is stored on the task.
/// The matching SF Symbol names live in the app target (`AppSources/BlockStyle.swift`).
public enum BlockIcon: String, CaseIterable, Sendable, Codable {
    case task, home, shopping, work, meal, sport, rest, health, study, call, travel, other

    public static let `default`: BlockIcon = .task
}

/// Closed list of block colours (system colours only, no red: nothing here means "late").
/// The matching `Color` values live in the app target.
public enum BlockColor: String, CaseIterable, Sendable, Codable {
    case blue, teal, green, orange, pink, purple, indigo, gray

    public static let `default`: BlockColor = .blue
}
