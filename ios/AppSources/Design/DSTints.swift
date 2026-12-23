import SwiftUI
import PlannerCore
import TaskCore

// The soft tint and the symbol of the moments of the day and of the life domains. Colour never carries meaning
// alone: each use is next to a title and a symbol of its own shape.

extension DayPeriod {
    /// Soft fill of the section (text on it stays `DSColor.textPrimary`).
    var tint: Color {
        switch self {
        case .anytime: return DSColor.anytime
        case .morning: return DSColor.morning
        case .afternoon: return DSColor.afternoon
        case .evening: return DSColor.evening
        }
    }

    var systemImage: String {
        switch self {
        case .anytime: return "clock"
        case .morning: return "sunrise"
        case .afternoon: return "sun.max"
        case .evening: return "moon.stars"
        }
    }
}

extension TaskDomain {
    /// The colour of the line, the symbol and the word of a category.
    var ink: Color {
        switch self {
        case .shopping: return DSColor.shoppingInk
        case .housework: return DSColor.houseworkInk
        case .work: return DSColor.workInk
        case .other: return DSColor.otherInk
        }
    }

    /// The soft fill behind text.
    var tint: Color {
        switch self {
        case .shopping: return DSColor.shopping
        case .housework: return DSColor.housework
        case .work: return DSColor.work
        case .other: return DSColor.other
        }
    }
}
