import SwiftUI
import PlannerCore
import TaskCore

/// How a task is drawn: a small emoji on a pastel disc. The icon and the colour chosen for the task come first, then
/// the words of its title, then its category.
struct TaskAppearance {
    let emoji: String
    let fill: Color

    init(_ task: TaskItem) {
        emoji = task.blockIcon == .default
            ? TitleEmoji.emoji(for: task.title) ?? task.domain.emoji
            : task.blockIcon.emoji
        fill = task.blockColor == .default ? task.domain.tint : task.blockColor.color.opacity(0.18)
    }
}

/// The disc at the start of a line. Decoration only.
struct EmojiDisc: View {
    let emoji: String
    var fill: Color = DSColor.accentSoft
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 40

    var body: some View {
        Text(verbatim: emoji)
            .font(.system(.title3))
            .frame(width: side, height: side)
            .background(Circle().fill(fill))
            .accessibilityHidden(true)
    }
}

/// One line of the day or of a list: the disc, the title, one detail and a round check. Tapping the line opens it.
/// Steps, when there are some, are counted under the line and unfold there.
struct TaskLine: View {
    let emoji: String
    var fill: Color = DSColor.accentSoft
    let title: String
    var detail: String?
    var isDone = false
    var steps: [TaskStep] = []
    let onOpen: () -> Void
    /// Nil = nothing to tick on this line.
    var onToggle: (() -> Void)?
    var onToggleStep: ((TaskStep) -> Void)?

    @State private var showsSteps = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button(action: onOpen) { label }
                    .buttonStyle(.plain)
                if let onToggle {
                    Button(action: onToggle) {
                        CheckMark(isDone: isDone)
                            .frame(width: 56)
                            .frame(minHeight: 64)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(isDone ? "task.undone" : "task.done"))
                    .accessibilityValue(Text(verbatim: title))
                }
            }
            if !steps.isEmpty { stepsFooter }
        }
        .dsPaper(radius: DSRadius.xl)
        .clipShape(RoundedRectangle(cornerRadius: DSRadius.xl, style: .continuous))
        .sensoryFeedback(.success, trigger: isDone) { _, new in new }
    }

    private var label: some View {
        HStack(spacing: DSSpace.m) {
            if !typeSize.isAccessibilitySize { EmojiDisc(emoji: emoji, fill: fill) }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(DSFont.bodyEmphasis)
                    .strikethrough(isDone, color: DSColor.textSecondary)
                    .foregroundStyle(isDone ? DSColor.textSecondary : DSColor.textPrimary)
                if let detail {
                    Text(verbatim: detail)
                        .font(DSFont.footnote.monospacedDigit())
                        .foregroundStyle(DSColor.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.leading, DSSpace.m)
        .padding(.trailing, onToggle == nil ? DSSpace.m : 0)
        .padding(.vertical, DSSpace.m)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
    }

    private var stepsFooter: some View {
        let done = steps.filter(\.isDone).count
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : DSMotion.calm) { showsSteps.toggle() }
            } label: {
                HStack(spacing: DSSpace.s) {
                    Capsule()
                        .fill(DSColor.separator)
                        .overlay(alignment: .leading) {
                            Capsule().fill(DSColor.accentText)
                                .frame(width: 40 * CGFloat(done) / CGFloat(max(steps.count, 1)))
                        }
                        .frame(width: 40, height: 8)
                        .accessibilityHidden(true)
                    Text(verbatim: "\(done)/\(steps.count)")
                        .font(DSFont.footnote.monospacedDigit())
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(DSFont.footnote)
                        .rotationEffect(.degrees(showsSteps ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(DSColor.textSecondary)
                .padding(.horizontal, DSSpace.l)
                .frame(minHeight: DSMetrics.minTap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("task.form.steps"))
            .accessibilityValue(Text(verbatim: "\(done)/\(steps.count)"))
            if showsSteps {
                ForEach(steps) { step in stepRow(step) }
            }
        }
        .background(DSColor.surfaceMuted)
    }

    private func stepRow(_ step: TaskStep) -> some View {
        Button { onToggleStep?(step) } label: {
            HStack(spacing: DSSpace.m) {
                CheckMark(isDone: step.isDone)
                Text(verbatim: step.title)
                    .font(DSFont.body)
                    .foregroundStyle(step.isDone ? DSColor.textSecondary : DSColor.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DSSpace.l)
            .frame(minHeight: DSMetrics.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(step.isDone ? "task.undone" : "task.done"))
        .accessibilityAddTraits(step.isDone ? .isSelected : [])
    }
}

// MARK: - Pieces shared by the day and the lists

/// The name of a part of the screen, in a tinted capsule. Tapping it folds that part.
struct FoldHeader: View {
    let title: Text
    var systemImage: String?
    var count: Int?
    var fill: Color = DSColor.surfaceMuted
    @Binding var isOpen: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : DSMotion.calm) { isOpen.toggle() }
        } label: {
            HStack(spacing: DSSpace.s) {
                if let systemImage {
                    Image(systemName: systemImage).font(DSFont.footnote).accessibilityHidden(true)
                }
                (title + Text(verbatim: count.map { " (\($0))" } ?? ""))
                    .font(.system(.footnote, weight: .medium))
                    .kerning(1.2)
                    .textCase(.uppercase)
                    .multilineTextAlignment(.leading)
                Image(systemName: "chevron.down")
                    .font(.system(.caption2, weight: .semibold))
                    .rotationEffect(.degrees(isOpen ? 0 : -90))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(DSColor.textPrimary)
            .padding(.horizontal, DSSpace.l - 2)
            .padding(.vertical, DSSpace.s)
            .background(Capsule().fill(fill))
            .frame(minHeight: DSMetrics.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(Text(isOpen ? "fold.open" : "fold.closed"))
    }
}

/// The small round "+" of a line or of a part of the day.
struct PlusDisc: View {
    var body: some View {
        Image(systemName: "plus")
            .font(.system(.footnote, weight: .bold))
            .foregroundStyle(DSColor.accentText)
            .frame(width: 28, height: 28)
            .background(Circle().fill(DSColor.accentSoft))
            .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
            .contentShape(Rectangle())
    }
}

extension View {
    /// The dashed outline of a place that waits for something.
    func dsDashed() -> some View {
        overlay(
            RoundedRectangle(cornerRadius: DSRadius.l, style: .continuous)
                .strokeBorder(DSColor.control.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [7, 6])))
    }
}

/// Two controls at the head of the lists and of the day: the personal space on the left, "add" on the right.
struct TopBar<Center: View>: View {
    let onOpenSpace: () -> Void
    let addLabel: LocalizedStringKey
    /// Nil = no "add" here.
    let onAdd: (() -> Void)?
    @ViewBuilder let center: () -> Center

    var body: some View {
        HStack(spacing: DSSpace.s) {
            Button(action: onOpenSpace) {
                Image(systemName: "ellipsis")
                    .font(.system(.title3, weight: .semibold))
                    .foregroundStyle(DSColor.textPrimary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("space.title"))
            .accessibilityShowsLargeContentViewer { Label("space.title", systemImage: "ellipsis") }
            Spacer(minLength: 0)
            center()
            Spacer(minLength: 0)
            if let onAdd {
                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(.system(.title3, weight: .semibold))
                        .foregroundStyle(DSColor.onAccent)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(DSColor.accent))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(addLabel))
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

// MARK: - Emoji of the closed lists

extension BlockIcon {
    var emoji: String {
        switch self {
        case .task: return "📝"
        case .home: return "🏠"
        case .shopping: return "🛒"
        case .work: return "💼"
        case .meal: return "🍽️"
        case .sport: return "🏃"
        case .rest: return "🛋️"
        case .health: return "🩺"
        case .study: return "📚"
        case .call: return "📞"
        case .travel: return "🚗"
        case .other: return "⭐️"
        }
    }
}

extension TaskDomain {
    var emoji: String {
        switch self {
        case .shopping: return "🛒"
        case .housework: return "🏠"
        case .work: return "💼"
        case .other: return "📝"
        }
    }
}
