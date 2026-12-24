import SwiftUI
import TaskCore
import PlannerCore

/// The round check. A repeated task has a ring that turns on itself.
struct CheckRing: View {
    let isDone: Bool
    var repeats = false
    var size: CGFloat = 20

    var body: some View {
        ZStack {
            if isDone {
                Circle().fill(DSColor.flame.opacity(0.2))
                Drawing("ok", .line, size: size * 0.66).foregroundStyle(DSColor.textPrimary)
            } else if repeats {
                RepeatRing().stroke(DSColor.control, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
            } else {
                Circle().strokeBorder(DSColor.control, lineWidth: 1.4)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Two arcs with an arrow head each, on a 28 grid.
struct RepeatRing: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let middle = CGPoint(x: 14, y: 14)
        path.addArc(center: middle, radius: 10.8, startAngle: .degrees(-19), endAngle: .degrees(-151), clockwise: true)
        path.addArcSeparately(center: middle, radius: 10.8, from: 161, to: 29)
        path.addLines([CGPoint(x: 4.3, y: 3.9), CGPoint(x: 4.3, y: 8.9), CGPoint(x: 9.3, y: 8.9)])
        path.addLines([CGPoint(x: 23.7, y: 24.1), CGPoint(x: 23.7, y: 19.1), CGPoint(x: 18.7, y: 19.1)])
        return path.applying(
            CGAffineTransform(translationX: rect.minX, y: rect.minY)
                .scaledBy(x: rect.width / 28, y: rect.height / 28))
    }
}

private extension Path {
    /// An arc that does not join the previous one.
    mutating func addArcSeparately(center: CGPoint, radius: CGFloat, from: Double, to: Double) {
        let start = Angle.degrees(from).radians
        let (across, down) = (CGFloat(cos(start)), CGFloat(sin(start)))
        move(to: CGPoint(x: center.x + radius * across, y: center.y + radius * down))
        addArc(center: center, radius: radius, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: true)
    }
}

/// One line of the day: drawing, name, duration, check. No hour. The duration slides under the finger.
struct AgendaTaskRow: View {
    let task: AgendaTask
    /// The task of the moment.
    let isCurrent: Bool
    let onOpen: () -> Void
    let onToggle: () -> Void
    /// The duration is held, or let go: nothing else must answer to the same finger.
    let onSlide: (Bool) -> Void
    let onMinutes: (Int) -> Void

    @State private var slid: Int?
    /// Goes back to false even when the system takes the gesture away.
    @GestureState private var isSliding = false

    var body: some View {
        HStack(spacing: DSSpace.m) {
            Drawing(task.drawing, size: 17).opacity(task.isDone ? 0.45 : 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: task.title)
                    .font(DSFont.callout.weight(isCurrent ? .semibold : .regular))
                    .strikethrough(task.isDone)
                    .foregroundStyle(task.isDone ? DSColor.textSecondary : DSColor.textPrimary)
                    .lineLimit(2)
                if let rule = task.rule, !task.isDone {
                    Label {
                        Text(verbatim: rule.label)
                    } icon: {
                        Image(systemName: "repeat").imageScale(.small)
                    }
                    .labelStyle(.titleAndIcon)
                    .font(.caption)
                    .foregroundStyle(DSColor.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if task.start != nil { duration }
            check
        }
        .frame(minHeight: 46)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(task.isDone ? Text("cal.done") : Text(verbatim: ""))
        .accessibilityAction(named: task.isDone ? Text("cal.reopen") : Text("cal.finish"), onToggle)
        .accessibilityAdjustableAction { direction in
            guard task.start != nil else { return }
            onMinutes(max(5, min(240, task.minutes + (direction == .increment ? 5 : -5))))
        }
    }

    private var duration: some View {
        Text(verbatim: PlannerFormat.minutes(slid ?? task.minutes))
            .font(DSFont.footnote.weight(slid == nil ? .regular : .semibold).monospacedDigit())
            .foregroundStyle(slid == nil ? DSColor.textSecondary : DSColor.textPrimary)
            .frame(minHeight: DSMetrics.minTap)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        guard !task.isDone else { return }
                        let steps = Int((value.translation.width / 13).rounded())
                        // Back where it began: the exact duration, 23 minutes stay 23.
                        slid = steps == 0 ? task.minutes : max(5, min(240, (task.minutes / 5 + steps) * 5))
                        onSlide(true)
                    }
                    .onEnded { _ in
                        if let slid { onMinutes(slid) }
                        letGo()
                    }
                    .updating($isSliding) { _, state, _ in state = true })
            .onChange(of: isSliding) { _, sliding in if !sliding { letGo() } }
            .sensoryFeedback(.selection, trigger: slid)
    }

    private func letGo() {
        slid = nil
        // After the gesture of the calendar, which ends at the same time.
        DispatchQueue.main.async { onSlide(false) }
    }

    private var check: some View {
        Button(action: onToggle) {
            CheckRing(isDone: task.isDone, repeats: task.rule != nil)
                .frame(width: 34, height: DSMetrics.minTap, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.success, trigger: task.isDone) { _, isDone in isDone }
    }
}

/// The task opened in its place: everything about it, without leaving the day.
struct GrownTask: View {
    let task: AgendaTask
    let model: AgendaModel
    @State private var name = ""
    @State private var minutes: Int
    @FocusState private var isNaming: Bool

    init(task: AgendaTask, model: AgendaModel) {
        self.task = task
        self.model = model
        _minutes = State(initialValue: task.minutes)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.m) {
            HStack(spacing: DSSpace.m) {
                Button(action: close) {
                    Drawing(task.drawing, size: 26)
                        .frame(width: 30, height: DSMetrics.minTap, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("cal.close"))
                TextField(text: $name) { Text("cal.name") }
                    .font(DSFont.title3.weight(.medium))
                    .submitLabel(.done)
                    .focused($isNaming)
                    .onSubmit { model.rename(task.id, name) }
                Button { model.toggleDone(task.id) } label: {
                    CheckRing(isDone: task.isDone, repeats: task.rule != nil, size: 24)
                        .frame(width: 38, height: DSMetrics.minTap, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(task.isDone ? Text("cal.reopen") : Text("cal.finish"))
            }
            moments
            if task.start != nil { slider }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: DSSpace.m) {
                    Label {
                        task.rule.map { Text(verbatim: $0.label) } ?? Text("repeat.once")
                    } icon: {
                        Image(systemName: "repeat")
                    }
                    .foregroundStyle(DSColor.textSecondary)
                    if task.isChanged {
                        Spacer(minLength: 0)
                        // Changed for this day only: one touch for the next ones.
                        Button { model.applyToFollowing(task.id) } label: {
                            Text("undo.following").underline().foregroundStyle(DSColor.textPrimary)
                                .frame(minHeight: DSMetrics.minTap)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .font(DSFont.footnote)
                WeekdayPicker(selection: task.rule?.weekdays ?? []) { model.toggleWeekday(task, $0) }
            }
        }
        .padding(.vertical, DSSpace.s)
        .onAppear { name = task.title }
        .onChange(of: task.minutes) { _, new in minutes = new }
        .onChange(of: isNaming) { _, focused in if !focused { model.rename(task.id, name) } }
    }

    private var moments: some View {
        HStack(spacing: 0) {
            ForEach(DayPeriod.allCases) { period in
                let isOn = task.period == period
                Button { withAnimation(DSMotion.settle) { model.move(task.id, to: period) } } label: {
                    Text(period.shortTitleKey)
                        .font(DSFont.subheadline.weight(isOn ? .semibold : .regular))
                        .foregroundStyle(isOn ? DSColor.textPrimary : DSColor.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(minHeight: DSMetrics.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
                if period != DayPeriod.allCases.last { Spacer(minLength: DSSpace.xs) }
            }
        }
    }

    private var slider: some View {
        DurationControl(minutes: $minutes, tint: TaskColour.color(task.color), onEnd: keepMinutes)
            .onDisappear(perform: keepMinutes)
    }

    private func keepMinutes() { model.setMinutes(task.id, minutes) }

    private func close() {
        model.rename(task.id, name)
        withAnimation(DSMotion.settle) { model.grown = nil }
    }
}

extension DayPeriod {
    var shortTitleKey: LocalizedStringKey {
        switch self {
        case .anytime: return "cal.period.anytime"
        case .morning: return "cal.period.morning"
        case .afternoon: return "cal.period.afternoon"
        case .evening: return "cal.period.evening"
        }
    }
}
