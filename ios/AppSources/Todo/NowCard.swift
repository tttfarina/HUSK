import SwiftUI
import PlannerCore
import TaskCore

/// One task, opened: its category, its small steps, one main action. The other choices stay under "Adjust".
struct NowCard: View {
    struct Actions {
        let start: () -> Void
        let done: () -> Void
        let toggleStep: (TaskStep) -> Void
        let adjustMinutes: (Int) -> Void
        let shiftNext: () -> Void
        let notToday: () -> Void
        let restore: () -> Void
    }

    let task: TaskItem
    /// Set while the block is running.
    let minutesRemaining: Int?
    let level: FocusLevel
    /// A next block exists and can be moved a little later.
    let canShiftNext: Bool
    let actions: Actions

    @State private var showsAdjust = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var steps: [TaskStep] {
        let all = task.orderedSteps
        return level.visibleSteps(isDone: all.map(\.isDone)).map { all[$0] }
    }

    var body: some View {
        Card(padding: DSSpace.xl) {
            VStack(alignment: .leading, spacing: DSSpace.m) {
                TitleAndDetail(title: minutesRemaining == nil ? "todo.detail.title" : "planner.now") { timeText }
                CategoryLabel(domain: task.domain)
                Text(task.title)
                    .font(DSFont.title2)
                    .foregroundStyle(DSColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let minutesRemaining {
                    ThinBar(fraction: 1 - Double(minutesRemaining) / Double(max(task.estimatedMinutes, 1)))
                }
                if !steps.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(steps) { step in stepRow(step) }
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: DSSpace.s) { mainButtons }
                    VStack(spacing: DSSpace.s) { mainButtons }
                }
                if task.state != .done && !task.needsReplanning { adjust }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var timeText: Text {
        if let minutesRemaining {
            return Text("planner.now.remaining \(PlannerFormat.minutes(minutesRemaining))")
        }
        let minutes = PlannerFormat.minutes(task.estimatedMinutes)
        guard let start = task.startMinuteOfDay else { return Text(verbatim: minutes) }
        let time = PlannerFormat.time(PlannerLogic.date(on: Date(), atMinute: start, calendar: .current))
        return Text(verbatim: "\(time) · \(minutes)")
    }

    private func stepRow(_ step: TaskStep) -> some View {
        Button { actions.toggleStep(step) } label: {
            HStack(alignment: .firstTextBaseline, spacing: DSSpace.m) {
                CheckMark(isDone: step.isDone)
                Text(step.title)
                    .font(DSFont.body)
                    .foregroundStyle(step.isDone ? DSColor.textSecondary : DSColor.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.vertical, DSSpace.xs)
            .frame(minHeight: DSMetrics.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(step.title))
        .accessibilityHint(Text(step.isDone ? "task.undone" : "task.done"))
        .accessibilityAddTraits(step.isDone ? .isSelected : [])
    }

    @ViewBuilder
    private var mainButtons: some View {
        if task.state == .done {
            SoftButton(title: "task.undone", systemImage: "arrow.uturn.backward", kind: .secondary, action: actions.done)
        } else if task.needsReplanning {
            SoftButton(title: "planner.action.restore", systemImage: "calendar", action: actions.restore)
            SoftButton(title: "todo.done", systemImage: "checkmark", kind: .secondary, action: actions.done)
        } else {
            SoftButton(title: "timer.start", systemImage: "play", action: actions.start)
            SoftButton(title: "todo.done", systemImage: "checkmark", kind: .secondary, action: actions.done)
        }
    }

    @ViewBuilder
    private var adjust: some View {
        Button {
            withAnimation(reduceMotion ? nil : DSMotion.calm) { showsAdjust.toggle() }
        } label: {
            HStack(spacing: DSSpace.s) {
                Text("todo.adjust")
                Image(systemName: "chevron.down")
                    .rotationEffect(.degrees(showsAdjust ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .font(DSFont.footnote)
            .foregroundStyle(DSColor.textSecondary)
            .frame(maxWidth: .infinity, minHeight: DSMetrics.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(showsAdjust ? "todo.expanded" : "todo.collapsed"))
        if showsAdjust {
            FlowLayout(spacing: DSSpace.s) {
                SoftButton(title: "todo.adjust.less", kind: .secondary, fillsWidth: false) { actions.adjustMinutes(-5) }
                SoftButton(title: "todo.adjust.more", kind: .secondary, fillsWidth: false) { actions.adjustMinutes(5) }
                if canShiftNext {
                    SoftButton(title: "todo.adjust.shift", kind: .secondary, fillsWidth: false, action: actions.shiftNext)
                }
                SoftButton(title: "todo.adjust.notToday", kind: .secondary, fillsWidth: false, action: actions.notToday)
            }
        }
    }
}

// MARK: - Small pieces shared by the lists

/// A round check. Its outline stays visible (3:1), the fill is the quiet accent.
struct CheckMark: View {
    let isDone: Bool

    var body: some View {
        Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
            .font(DSFont.iconLarge)
            .foregroundStyle(isDone ? DSColor.done : DSColor.control)
            .accessibilityHidden(true)
    }
}

/// The symbol and the name of a category, in its own ink.
struct CategoryLabel: View {
    let domain: TaskDomain

    var body: some View {
        HStack(spacing: DSSpace.xs + 2) {
            Image(systemName: domain.systemImage).fontWeight(.light).accessibilityHidden(true)
            Text(domain.titleKey)
        }
        .font(DSFont.footnote)
        .foregroundStyle(domain.ink)
    }
}

/// A thin progress line, 3 pt high.
struct ThinBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .leading) {
                Capsule().fill(DSColor.surfaceMuted)
                Capsule().fill(DSColor.accent)
                    .frame(width: area.size.width * CGFloat(min(1, max(0, fraction))))
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

/// A small section title with a detail at the other end, or under it when there is no room.
struct TitleAndDetail: View {
    let title: LocalizedStringKey
    let detail: Text

    init(title: LocalizedStringKey, detail: () -> Text) {
        self.title = title
        self.detail = detail()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                heading
                Spacer(minLength: DSSpace.s)
                trailing
            }
            VStack(alignment: .leading, spacing: DSSpace.xs) {
                heading
                trailing
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var heading: some View {
        Text(title).font(DSFont.headline).foregroundStyle(DSColor.textPrimary)
    }

    private var trailing: some View {
        detail.font(DSFont.footnote.monospacedDigit()).foregroundStyle(DSColor.textSecondary)
    }
}
