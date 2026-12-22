import Foundation
import TaskCore

/// A simple way to present the four boxes of the priority square: high, medium, low.
/// Only a presentation of `PriorityQuadrant`: nothing is stored, the quadrant stays the single source of truth.
public enum PriorityLevel: String, CaseIterable, Sendable, Identifiable {
    case high
    case medium
    case low

    public var id: String { rawValue }

    /// Display order: high, medium, low.
    public static let displayOrder: [PriorityLevel] = [.high, .medium, .low]

    /// The boxes shown under this level, in display order.
    /// High = important and urgent; medium = important not urgent, and urgent not important; low = neither.
    public var quadrants: [PriorityQuadrant] {
        switch self {
        case .high: return [.now]
        case .medium: return [.plan, .quick]
        case .low: return [.later]
        }
    }

    /// The level of a box. "Not sorted yet" has no level.
    public init?(quadrant: PriorityQuadrant) {
        switch quadrant {
        case .now: self = .high
        case .plan, .quick: self = .medium
        case .later: self = .low
        case .unclassified: return nil
        }
    }

    /// The box a task lands in when it is dropped on this level.
    public var defaultQuadrant: PriorityQuadrant {
        switch self {
        case .high: return .now
        case .medium: return .plan
        case .low: return .later
        }
    }
}
