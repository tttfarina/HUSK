import SwiftUI
import TaskCore
import PrioritizationCore

// The only place where domain, quadrant and room get an icon, a colour or a label key.
// Colours of the design system and SF Symbols only. Never red: nothing here
// says "late" or "wrong". Colour never carries meaning alone: every use is paired with a
// title and an icon of its own shape.

extension TaskDomain {
    var titleKey: LocalizedStringKey {
        switch self {
        case .shopping: return "domain.shopping"
        case .housework: return "domain.housework"
        case .work: return "domain.work"
        case .other: return "domain.other"
        }
    }

    var systemImage: String {
        switch self {
        case .shopping: return "cart"
        case .housework: return "house"
        case .work: return "briefcase"
        case .other: return "diamond"
        }
    }
}

extension PriorityQuadrant {
    var titleKey: LocalizedStringKey {
        switch self {
        case .now: return "quadrant.now"
        case .plan: return "quadrant.plan"
        case .quick: return "quadrant.quick"
        case .later: return "quadrant.later"
        case .unclassified: return "quadrant.unclassified"
        }
    }

    /// The two questions, in words ("Important and urgent").
    var hintKey: LocalizedStringKey {
        switch self {
        case .now: return "quadrant.now.hint"
        case .plan: return "quadrant.plan.hint"
        case .quick: return "quadrant.quick.hint"
        case .later: return "quadrant.later.hint"
        case .unclassified: return "quadrant.unclassified.hint"
        }
    }

    var systemImage: String {
        switch self {
        case .now: return "circle.fill"
        case .plan: return "calendar"
        case .quick: return "hare"
        case .later: return "leaf"
        case .unclassified: return "questionmark.circle"
        }
    }

    var tint: Color {
        switch self {
        case .now: return DSColor.clayInk
        case .plan: return DSColor.indigoInk
        case .quick: return DSColor.celadonInk
        case .later: return DSColor.otherInk
        case .unclassified: return DSColor.textSecondary
        }
    }
}

extension HouseRoom {
    var titleKey: LocalizedStringKey {
        switch self {
        case .kitchen: return "room.kitchen"
        case .bathroom: return "room.bathroom"
        case .bedroom: return "room.bedroom"
        case .livingRoom: return "room.livingRoom"
        case .laundry: return "room.laundry"
        case .entrance: return "room.entrance"
        case .outdoors: return "room.outdoors"
        }
    }

    var systemImage: String {
        switch self {
        case .kitchen: return "fork.knife"
        case .bathroom: return "shower"
        case .bedroom: return "bed.double"
        case .livingRoom: return "sofa"
        case .laundry: return "washer"
        case .entrance: return "door.left.hand.open"
        case .outdoors: return "tree"
        }
    }
}

extension PriorityLevel {
    var titleKey: LocalizedStringKey {
        switch self {
        case .high: return "priority.high"
        case .medium: return "priority.medium"
        case .low: return "priority.low"
        }
    }

    var systemImage: String {
        switch self {
        case .high: return "circle.fill"
        case .medium: return "circle.lefthalf.filled"
        case .low: return "circle"
        }
    }
}
