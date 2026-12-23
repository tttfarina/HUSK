import SwiftUI
import PlannerCore

// The only place that maps planner icons and colours to SF Symbols and design system colours.
// Changing the look of blocks later means editing this file only.

extension BlockIcon {
    var systemName: String {
        switch self {
        case .task: return "checklist"
        case .home: return "house"
        case .shopping: return "cart"
        case .work: return "briefcase"
        case .meal: return "fork.knife"
        case .sport: return "figure.run"
        case .rest: return "bed.double"
        case .health: return "heart"
        case .study: return "book"
        case .call: return "phone"
        case .travel: return "car"
        case .other: return "star"
        }
    }

    /// Name read by VoiceOver and shown in the picker (keys `planner.icon.<raw>` in the String Catalog).
    var label: LocalizedStringKey { LocalizedStringKey("planner.icon." + rawValue) }
}

extension BlockColor {
    var color: Color {
        switch self {
        case .blue: return DSColor.slateInk
        case .teal: return DSColor.celadonInk
        case .green: return DSColor.houseworkInk
        case .orange: return DSColor.shoppingInk
        case .pink: return DSColor.otherInk
        case .purple: return DSColor.workInk
        case .indigo: return DSColor.indigoInk
        case .gray: return DSColor.stoneInk
        }
    }

    /// Keys `planner.color.<raw>` in the String Catalog.
    var label: LocalizedStringKey { LocalizedStringKey("planner.color." + rawValue) }
}

/// Time and duration formatting shared by the planner views.
enum PlannerFormat {
    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// "1 h 20 min", "45 min" (localised by the system).
    static func minutes(_ minutes: Int) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute]
        formatter.unitsStyle = .abbreviated
        formatter.zeroFormattingBehavior = .dropAll
        return formatter.string(from: TimeInterval(max(minutes, 0) * 60)) ?? "\(minutes) min"
    }
}
