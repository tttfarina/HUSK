import SwiftUI
import TaskCore
import PlannerCore

/// Where a carried task can be put down.
enum DropTarget: Equatable {
    case period(DayPeriod, before: UUID?)
    case day(Date)
    case bin
}

/// A task held under the finger.
struct CarriedTask: Equatable {
    let task: AgendaTask
    var point: CGPoint
    var target: DropTarget?
    /// The finger moved: letting go is no longer a simple long press.
    var hasMoved = false
}

/// Where things are on the screen (global coordinates) while a task is carried. Not observed: it changes at every scroll.
final class DropMap {
    var periods: [DayPeriod: CGRect] = [:]
    /// By moment too: a task that changes moment leaves one card after it appeared in the other.
    struct Row: Hashable {
        let id: UUID
        let period: DayPeriod
    }

    var rows: [Row: CGRect] = [:]
    var days: [Date: CGRect] = [:]
    var bin = CGRect.zero

    func target(at point: CGPoint, carrying task: AgendaTask, tasks: [AgendaTask]) -> DropTarget? {
        if bin.contains(point) { return .bin }
        if let day = days.first(where: { $0.value.contains(point) })?.key { return .day(day) }
        guard let period = periods.first(where: { $0.value.contains(point) })?.key else { return nil }
        let next = tasks.first { other in
            other.period == period && other.id != task.id
                && (rows[Row(id: other.id, period: period)].map { $0.midY > point.y } ?? false)
        }
        return .period(period, before: next?.id)
    }
}

/// The four moments of a day, each in its card.
struct DayMomentsView: View {
    let model: AgendaModel
    /// The task the hourglass shows.
    let currentID: UUID?

    var body: some View {
        VStack(spacing: 10) {
            ForEach(DayPeriod.allCases) { period in
                MomentCard(
                    period: period, tasks: model.tasks(on: model.day).filter { $0.period == period }, model: model,
                    currentID: currentID)
            }
        }
        .animation(DSMotion.settle, value: model.tasks(on: model.day))
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(DSMotion.settle) { model.grown = nil } }
    }
}

private struct MomentCard: View {
    let period: DayPeriod
    let tasks: [AgendaTask]
    let model: AgendaModel
    let currentID: UUID?

    /// Goes back to false even when the system takes the gesture away.
    @GestureState private var isCarrying = false
    @SwiftUI.AppStorage(AgendaModel.hasCarriedKey) private var hasCarried = false

    private var map: DropMap { model.map }
    private var carried: CarriedTask? { model.carried }
    private var isFolded: Bool { model.folded.contains(period) }
    private var isTargeted: Bool {
        if case .period(let wanted, _) = carried?.target { return wanted == period }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if !isFolded {
                if tasks.isEmpty {
                    Text("cal.empty").font(DSFont.subheadline).foregroundStyle(DSColor.daySecondary)
                        .padding(.bottom, DSSpace.s)
                }
                ForEach(tasks) { task in row(task) }
                if isTargeted, targetsEnd { mark }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 2)
        .padding(.bottom, 4)
        .background(
            RoundedRectangle(cornerRadius: DSMetrics.momentRadius, style: .continuous)
                .fill(isTargeted ? DSColor.flame.opacity(0.14) : DSColor.daySheet))
        .overlay(
            RoundedRectangle(cornerRadius: DSMetrics.momentRadius, style: .continuous)
                .strokeBorder(
                    isTargeted ? DSColor.flame : carried == nil ? DSColor.dayLine : DSColor.control,
                    // Dashes while a task is carried: it can be put down here.
                    style: StrokeStyle(lineWidth: 1, dash: carried == nil || isTargeted ? [] : [5, 4])))
        .padding(.horizontal, -14)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { map.periods[period] = $0 }
        .onChange(of: isCarrying) { _, carrying in if !carrying { letGo() } }
    }

    private var targetsEnd: Bool {
        if case .period(_, let next) = carried?.target { return next == nil }
        return false
    }

    private var mark: some View {
        Capsule().fill(DSColor.flame).frame(height: 2).padding(.vertical, 2).accessibilityHidden(true)
    }

    private var header: some View {
        HStack(spacing: DSSpace.s) {
            Button {
                withAnimation(DSMotion.settle) {
                    if isFolded { model.folded.remove(period) } else { model.folded.insert(period) }
                }
            } label: {
                HStack(spacing: DSSpace.s) {
                    PeriodRing(period: period, tasks: tasks)
                    Text(period.shortTitleKey)
                        .font(DSFont.subheadline.weight(.bold))
                        .foregroundStyle(DSColor.dayInk)
                    Drawing("cv", .line, size: 14).rotationEffect(.degrees(isFolded ? -90 : 0))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(DSColor.textSecondary)
                .frame(minHeight: DSMetrics.minTap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(isFolded ? Text("cal.folded") : Text("cal.unfolded"))
            Button { model.compose(in: period) } label: {
                Drawing("plus", .line, size: 18)
                    .foregroundStyle(DSColor.textSecondary)
                    .frame(width: DSMetrics.minTap, height: DSMetrics.minTap, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("cal.add"))
            .accessibilityHint(Text(period.shortTitleKey))
        }
    }

    @ViewBuilder
    private func row(_ task: AgendaTask) -> some View {
        let place = DropMap.Row(id: task.id, period: period)
        if case .period(_, let next) = carried?.target, next == task.id { mark }
        VStack(alignment: .leading, spacing: 0) {
            AgendaTaskRow(
                task: task, isCurrent: task.id == currentID,
                onToggle: { model.toggleDone(task.id) },
                onSlide: { model.isHeld = $0 },
                onMinutes: { model.setMinutes(task.id, $0) })
                .opacity(carried?.task.id == task.id ? 0.25 : 1)
                .gesture(carry(task))
                .contextualMoves(task, model: model)
            if model.grown == task.id { TaskActions(task: task, model: model).transition(.opacity) }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { map.rows[place] = $0 }
        .onDisappear { map.rows[place] = nil }
    }

    private func carry(_ task: AgendaTask) -> some Gesture {
        LongPressGesture(minimumDuration: 0.35)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                let point = drag?.location ?? map.rows[.init(id: task.id, period: period)]
                    .map { CGPoint(x: $0.midX, y: $0.midY) } ?? .zero
                var next = CarriedTask(task: task, point: point, hasMoved: carried?.hasMoved ?? false)
                // Nothing is aimed at until the finger moves.
                if drag.map({ abs($0.translation.width) + abs($0.translation.height) > 6 }) ?? false {
                    next.hasMoved = true
                    model.grown = nil
                    next.target = map.target(at: point, carrying: task, tasks: model.tasks(on: model.day))
                }
                model.carried = next
                model.isHeld = true
            }
            .onEnded { _ in drop(task) }
            .updating($isCarrying) { value, state, _ in
                if case .second = value { state = true }
            }
    }

    /// After the end of the gesture, and of the one of the calendar. The task is already down, unless it was cancelled.
    private func letGo() {
        DispatchQueue.main.async {
            if let held = model.carried {
                withAnimation(DSMotion.settle) {
                    model.carried = nil
                    // Held, then let go on the spot.
                    if !held.hasMoved { model.grown = held.task.id }
                }
            }
            model.isHeld = false
        }
    }

    private func drop(_ task: AgendaTask) {
        guard let held = carried else { return letGo() }
        withAnimation(DSMotion.settle) {
            model.carried = nil
            switch held.target {
            case .period(let period, let next): model.move(task.id, to: period, before: next)
            case .day(let day): model.move(task.id, toDay: day)
            case .bin: model.delete(task.id)
            case nil: if !held.hasMoved { model.grown = task.id }
            }
        }
        if held.hasMoved { hasCarried = true }
        letGo()
    }
}

private extension View {
    /// The same moves for VoiceOver, where nothing can be carried.
    func contextualMoves(_ task: AgendaTask, model: AgendaModel) -> some View {
        accessibilityActions {
            ForEach(DayPeriod.allCases.filter { $0 != task.period }) { period in
                Button { model.move(task.id, to: period) } label: {
                    Text("cal.moveTo \(L10n.string(period.nameKey))")
                }
            }
            if task.start != nil, !task.isDone { Button("cal.extend") { model.addTenMinutes(task.id) } }
            Button("lists.renameLine") { model.grown = task.id }
            Button("cal.delete") { model.delete(task.id) }
        }
    }
}

/// The drawing of a moment with a ring round it: one arc per task, filled when it is done. When everything is done,
/// the ring grows and fades away.
struct PeriodRing: View {
    let period: DayPeriod
    let tasks: [AgendaTask]
    @State private var isGone = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var done: Int { tasks.filter(\.isDone).count }
    private var isComplete: Bool { !tasks.isEmpty && done == tasks.count }

    var body: some View {
        ZStack {
            Drawing(period.drawing, size: 13)
            if !tasks.isEmpty {
                ring
                    .scaleEffect(isGone && !reduceMotion ? 1.7 : 1)
                    .opacity(isGone ? 0 : 1)
            }
        }
        .frame(width: 25, height: 25)
        .onAppear { isGone = isComplete }
        .onChange(of: isComplete) { _, complete in
            if complete {
                withAnimation(.easeOut(duration: 0.7).delay(0.5)) { isGone = true }
            } else {
                isGone = false
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("cal.progress \(done) \(tasks.count)"))
    }

    private var ring: some View {
        let count = tasks.count
        let gap = count > 1 ? 18.0 : 0
        let part = 360 / Double(count)
        return ZStack {
            ForEach(0..<count, id: \.self) { index in
                Circle()
                    .trim(from: 0, to: max(0.01, (part - gap) / 360))
                    .stroke(
                        index < done ? DSColor.flame : DSColor.separator,
                        style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90 + gap / 2 + Double(index) * part))
            }
        }
        .padding(1)
    }
}
