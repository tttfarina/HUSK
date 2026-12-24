import SwiftUI
import TaskCore

/// The timer (a sheet): set the duration on a round dial with a finger (or the buttons), optionally pick a task,
/// and start the existing visual timer.
struct FocusView: View {
    let store: TaskStore
    let todayModel: TodayViewModel
    /// Duration asked by the assistant ("timer 25 minutes"). Applied once, then cleared.
    @Binding var requestedMinutes: Int?

    private static let presets = [5, 10, 15, 25, 45, 60]

    @State private var minutes = 25
    @Environment(\.dismiss) private var dismiss
    @State private var chosenTask: TaskItem?
    @State private var running: RunningTimer?
    @State private var tasks: [TaskItem] = []

    /// What the full-screen timer runs. A free timer uses a task that is never saved.
    private struct RunningTimer: Identifiable {
        let id = UUID()
        let task: TaskItem
        let minutes: Int
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DSSpace.xl) {
                    TimerDial(minutes: $minutes)
                        .frame(maxWidth: 320)
                        .padding(.top, DSSpace.s)
                    presetGrid
                    Card {
                        VStack(alignment: .leading, spacing: DSSpace.m) {
                            Stepper(value: $minutes, in: 1...TaskLimits.maxMinutes, step: 5) {
                                Text("focus.adjust")
                                    .font(DSFont.body)
                                    .foregroundStyle(DSColor.textPrimary)
                            }
                            .frame(minHeight: DSMetrics.minTap)
                            taskPicker
                        }
                    }
                    SoftButton(title: "focus.start", systemImage: "play.fill", action: start)
                }
                .padding(DSSpace.l)
            }
            .background(DSColor.background.ignoresSafeArea())
            .navigationTitle(Text("tab.timer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("assistant.close") { dismiss() }
                }
            }
        }
        .onAppear { reloadTasks(); applyRequested() }
        .onChange(of: requestedMinutes) { applyRequested() }
        .fullScreenCover(item: $running, onDismiss: { todayModel.reload(); reloadTasks() }) { item in
            TimerView(task: item.task, store: store, minutes: item.minutes)
        }
    }

    private var presetGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: DSSpace.s)], spacing: DSSpace.s) {
            ForEach(Self.presets, id: \.self) { preset in
                Button { minutes = preset } label: {
                    Chip(verbatim: "\(preset)", isSelected: minutes == preset)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("task.row.minutes \(preset)"))
                .accessibilityAddTraits(minutes == preset ? .isSelected : [])
            }
        }
    }

    private var taskPicker: some View {
        Picker(selection: $chosenTask) {
            Text("focus.task.none").tag(TaskItem?.none)
            ForEach(tasks) { task in
                Text(task.title).tag(TaskItem?.some(task))
            }
        } label: {
            Text("focus.task.label")
                .font(DSFont.body)
                .foregroundStyle(DSColor.textPrimary)
        }
        .pickerStyle(.menu)
        .tint(DSColor.accentText)
        .frame(minHeight: DSMetrics.minTap)
        .onChange(of: chosenTask) {
            if let task = chosenTask { minutes = task.estimatedMinutes }
        }
    }

    private func reloadTasks() {
        tasks = ((try? store.allTasks()) ?? []).repeatsOnly(on: Date(), calendar: .current).filter { $0.state != .done }
        if let chosenTask, !tasks.contains(where: { $0.id == chosenTask.id }) { self.chosenTask = nil }
    }

    private func applyRequested() {
        if let requested = requestedMinutes {
            minutes = min(max(requested, 1), TaskLimits.maxMinutes)
            requestedMinutes = nil
        }
    }

    private func start() {
        if let chosenTask {
            running = RunningTimer(task: chosenTask, minutes: minutes)
        } else {
            // Free timer: a task that is never inserted in the store, so nothing is saved.
            let free = TaskItem(title: L10n.string("focus.free.title"), estimatedMinutes: minutes)
            running = RunningTimer(task: free, minutes: minutes)
        }
    }
}

/// The round dial: one turn is an hour. Drag around the ring to set the minutes (steps of 5); the number in the
/// middle is the duration. For VoiceOver it is an adjustable element (swipe up / down by 5 minutes), and the
/// buttons of the screen do the same without any gesture.
struct TimerDial: View {
    @Binding var minutes: Int

    private static let turn = 60
    private static let step = 5
    private let lineWidth: CGFloat = 8

    private var fraction: Double { Double(min(minutes, Self.turn)) / Double(Self.turn) }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                ProgressRing(fraction: fraction, lineWidth: lineWidth, tint: DSColor.accent, animation: nil) {
                    VStack(spacing: 0) {
                        Text("\(minutes)")
                            .font(DSFont.figure)
                            .foregroundStyle(DSColor.textPrimary)
                            .minimumScaleFactor(0.5)
                            .lineLimit(1)
                        Text("focus.minutes")
                            .font(DSFont.callout)
                            .foregroundStyle(DSColor.textSecondary)
                    }
                }
                // The handle sits at the end of the arc.
                Circle()
                    .fill(DSColor.surface)
                    .overlay(Circle().stroke(DSColor.accent, lineWidth: 2))
                    .frame(width: lineWidth + 14, height: lineWidth + 14)
                    .offset(handleOffset(radius: (side - lineWidth) / 2))
            }
            .frame(width: side, height: side)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in set(from: value.location, side: side) })
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("focus.dial"))
        .accessibilityValue(Text("task.row.minutes \(minutes)"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: minutes = min(TaskLimits.maxMinutes, minutes + Self.step)
            case .decrement: minutes = max(1, minutes - Self.step)
            @unknown default: break
            }
        }
    }

    private func handleOffset(radius: CGFloat) -> CGSize {
        let angle = fraction * 2 * .pi
        return CGSize(width: CGFloat(sin(angle)) * radius, height: -CGFloat(cos(angle)) * radius)
    }

    /// Turns a touch position into minutes: the angle from the top, clockwise.
    private func set(from location: CGPoint, side: CGFloat) {
        let dx = location.x - side / 2
        let dy = location.y - side / 2
        guard dx != 0 || dy != 0 else { return }
        var angle = atan2(dx, -dy)
        if angle < 0 { angle += 2 * .pi }
        var value = Int((angle / (2 * .pi) * Double(Self.turn) / Double(Self.step)).rounded()) * Self.step
        if value == 0 { value = minutes > Self.turn / 2 ? Self.turn : Self.step }
        minutes = min(max(value, Self.step), Self.turn)
    }
}
