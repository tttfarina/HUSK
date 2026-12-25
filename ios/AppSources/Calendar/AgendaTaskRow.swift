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
    /// A tap. Nil in the day: a task only answers to a long press there.
    var onOpen: (() -> Void)?
    let onToggle: () -> Void
    /// The duration is held, or let go: nothing else must answer to the same finger.
    let onSlide: (Bool) -> Void
    let onMinutes: (Int) -> Void

    @State private var slid: Int?
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Goes back to false even when the system takes the gesture away.
    @GestureState private var isSliding = false

    var body: some View {
        HStack(spacing: DSSpace.m) {
            Drawing(task.drawing, size: 17).opacity(task.isDone ? 0.45 : 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: task.title)
                    .font(DSFont.callout.weight(isCurrent ? .semibold : .regular))
                    .strikethrough(task.isDone)
                    .foregroundStyle(task.isDone ? secondaryInk : primaryInk)
                    .lineLimit(onOpen == nil ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                if let rule = task.rule, !task.isDone {
                    Label {
                        Text(verbatim: rule.label)
                    } icon: {
                        Image(systemName: "repeat").imageScale(.small)
                    }
                    .labelStyle(.titleAndIcon)
                    .font(.caption)
                    .foregroundStyle(secondaryInk)
                }
                if stackedDuration { duration }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if task.start != nil && !stackedDuration { duration }
            check
        }
        .frame(minHeight: 46)
        .contentShape(Rectangle())
        .modifier(Tap(action: onOpen))
        .accessibilityElement(children: .combine)
        .accessibilityValue(task.isDone ? Text("cal.done") : Text(verbatim: ""))
        .accessibilityAction(named: task.isDone ? Text("cal.reopen") : Text("cal.finish"), onToggle)
        .accessibilityAdjustableAction { direction in
            guard task.start != nil else { return }
            onMinutes(max(5, min(240, task.minutes + (direction == .increment ? 5 : -5))))
        }
    }

    private var primaryInk: Color { onOpen == nil ? DSColor.dayInk : DSColor.textPrimary }
    private var secondaryInk: Color { onOpen == nil ? DSColor.daySecondary : DSColor.textSecondary }
    private var stackedDuration: Bool { onOpen == nil && typeSize.isAccessibilitySize && task.start != nil }

    private var duration: some View {
        Text(verbatim: PlannerFormat.minutes(slid ?? task.minutes))
            .font(DSFont.footnote.weight(slid == nil ? .regular : .semibold).monospacedDigit())
            .foregroundStyle(slid == nil ? secondaryInk : primaryInk)
            .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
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

    /// No gesture at all when there is nothing to do, so that the tap goes to what is behind.
    private struct Tap: ViewModifier {
        let action: (() -> Void)?

        func body(content: Content) -> some View {
            if let action {
                content.onTapGesture(perform: action).accessibilityAddTraits(.isButton)
            } else {
                content
            }
        }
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

/// What a long press offers, just under the task: more time, another name, or the bin. Nothing covers the day.
struct TaskActions: View {
    let task: AgendaTask
    let model: AgendaModel
    @State private var isNaming = false
    @State private var name = ""

    var body: some View {
        HStack(spacing: DSSpace.s) {
            if task.start != nil, !task.isDone {
                action("cal.extend", "plus") { model.addTenMinutes(task.id) }
            }
            action("lists.renameLine", "pencil") {
                name = task.title
                isNaming = true
            }
            action("cal.delete", "trash") { withAnimation(DSMotion.settle) { model.delete(task.id) } }
            Spacer(minLength: 0)
        }
        .padding(.bottom, DSSpace.xs)
        .alert(Text("lists.renameLine"), isPresented: $isNaming) {
            TextField(text: $name) { Text("cal.name") }
            Button("cal.close", role: .cancel) {}
            Button("lists.save") {
                model.rename(task.id, name)
                model.grown = nil
            }
        }
    }

    private func action(_ title: LocalizedStringKey, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 5) {
                Image(systemName: symbol).imageScale(.small)
                Text(title)
            }
            .font(DSFont.footnote.weight(.medium))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(DSColor.textPrimary)
            .padding(.horizontal, DSSpace.m)
            .frame(minHeight: 34)
            .background(Capsule().fill(DSColor.surfaceMuted))
            .frame(minHeight: DSMetrics.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
