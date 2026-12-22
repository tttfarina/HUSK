import Foundation

/// Closed list of life areas. Raw values are stored on disk: never rename them.
public enum TaskDomain: String, CaseIterable, Codable, Sendable, Identifiable {
    case shopping
    case housework
    case work
    case other

    public var id: String { rawValue }
}

/// The four boxes of the Eisenhower matrix, plus "not sorted yet".
/// Raw values are stored on disk: never rename them.
public enum PriorityQuadrant: String, CaseIterable, Codable, Sendable, Identifiable {
    /// Important and urgent.
    case now
    /// Important, not urgent.
    case plan
    /// Urgent, not important: quick or hand over.
    case quick
    /// Neither: later, or let go.
    case later
    case unclassified

    public var id: String { rawValue }

    /// The four real boxes, in display order.
    public static let classified: [PriorityQuadrant] = [.now, .plan, .quick, .later]

    public var isClassified: Bool { self != .unclassified }

    /// Display order: now, plan, quick, later, then unclassified.
    public var rank: Int {
        switch self {
        case .now: return 0
        case .plan: return 1
        case .quick: return 2
        case .later: return 3
        case .unclassified: return 4
        }
    }
}

/// Optional room for housework. Closed, simple list (v1). Raw values are stored on disk.
public enum HouseRoom: String, CaseIterable, Codable, Sendable, Identifiable {
    case kitchen
    case bathroom
    case bedroom
    case livingRoom
    case laundry
    case entrance
    case outdoors

    public var id: String { rawValue }
}
