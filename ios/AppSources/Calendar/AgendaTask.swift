import SwiftUI
import TaskCore
import PlannerCore

/// What a row shows. A copy: a row that fades away after a deletion never reads a deleted task.
struct AgendaTask: Identifiable, Equatable {
    let id: UUID
    let title: String
    let drawing: String
    let color: String?
    let minutes: Int
    let start: Int?
    let isDone: Bool
    let rule: RepeatRule?
    /// A repeated task changed for this day only.
    let isChanged: Bool

    init(_ task: TaskItem, series: RepeatSeries?) {
        id = task.id
        title = task.title
        drawing = task.drawing
        color = task.blockColorRaw
        minutes = task.estimatedMinutes
        start = task.startMinuteOfDay
        isDone = task.state == .done
        rule = series?.rule
        isChanged = series?.differs(from: task) ?? false
    }

    var period: DayPeriod { DayPeriod(startMinute: start) }
}

/// The colours a task can take. The first one (nil) is the colour of the spirit.
enum TaskColour {
    static let keys = ["clay", "sand", "moss", "teal", "slate", "mauve"]

    static func color(_ key: String?) -> Color {
        switch key {
        case "clay": return Color(hex: 0xB98D86)
        case "sand": return Color(hex: 0xB39A6C)
        case "moss": return Color(hex: 0x8F9D78)
        case "teal": return Color(hex: 0x6F978F)
        case "slate": return Color(hex: 0x7B93A8)
        case "mauve": return Color(hex: 0x968BA6)
        default: return DSColor.flame
        }
    }

    static func name(_ key: String?) -> LocalizedStringKey {
        switch key {
        case "clay": return "colour.clay"
        case "sand": return "colour.sand"
        case "moss": return "colour.moss"
        case "teal": return "colour.teal"
        case "slate": return "colour.slate"
        case "mauve": return "colour.mauve"
        default: return "colour.spirit"
        }
    }
}

extension DayPeriod {
    /// The name of its drawing, in the 32 and the 24 sets.
    var drawing: String {
        switch self {
        case .anytime: return "any"
        case .morning: return "am"
        case .afternoon: return "pm"
        case .evening: return "so"
        }
    }
}

extension RepeatRule {
    /// "Tous les jours", "En semaine", "Chaque lundi", "Lun Mer"...
    var label: String {
        switch frequency {
        case .monthly: return L10n.string("repeat.monthly")
        case .yearly: return L10n.string("repeat.yearly")
        case .weekly, .biweekly:
            if frequency == .weekly {
                if weekdays.count == 7 { return L10n.string("repeat.daily") }
                if weekdays == Set(0...4) { return L10n.string("repeat.workdays") }
                if weekdays == [5, 6] { return L10n.string("repeat.weekend") }
                if weekdays.count == 1, let day = weekdays.first {
                    return String(localized: "repeat.every \(Weekdays.full(day))")
                }
            }
            let days = weekdays.sorted().map(Weekdays.short).joined(separator: " ")
            return frequency == .weekly ? days : String(localized: "repeat.biweekly \(days)")
        }
    }
}

/// Names of the days, 0 = Monday.
enum Weekdays {
    private static func symbol(_ symbols: [String], _ day: Int) -> String {
        symbols.isEmpty ? "" : symbols[(day + 1) % symbols.count]
    }
    static func full(_ day: Int) -> String { symbol(Calendar.current.standaloneWeekdaySymbols, day) }
    static func short(_ day: Int) -> String {
        symbol(Calendar.current.shortStandaloneWeekdaySymbols, day).replacingOccurrences(of: ".", with: "").withCapital
    }
    static func letter(_ day: Int) -> String { symbol(Calendar.current.veryShortStandaloneWeekdaySymbols, day) }
}

/// Seven round letters, to choose the days of a repetition.
struct WeekdayPicker: View {
    let selection: Set<Int>
    let toggle: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { day in
                let isOn = selection.contains(day)
                Button { toggle(day) } label: {
                    Text(verbatim: Weekdays.letter(day))
                        .font(DSFont.footnote.weight(isOn ? .semibold : .regular))
                        .foregroundStyle(isOn ? DSColor.onFlame : DSColor.textSecondary)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(isOn ? DSColor.flame : .clear))
                        .overlay(Circle().strokeBorder(isOn ? .clear : DSColor.separator, lineWidth: 1))
                        .frame(maxWidth: .infinity, minHeight: DSMetrics.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: Weekdays.full(day)))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}
