import SwiftUI
import PlannerCore
import TaskCore

/// The "Planner" tab: the day as a vertical timeline, with a Now / Next banner.
struct PlannerView: View {
    @Bindable var model: PlannerViewModel
    /// Empty when the profile has no name: the greeting then has no name.
    let greetingName: String
    /// Hours of the day from the profile (or the default).
    let baseRange: TimelineRange
    /// True when shown inside another screen's navigation stack (the "Day" tab).
    var embedded = false

    @State private var isCreating = false
    @State private var blockBeingEdited: PlannerBlock?
    @State private var showPlaceable = false
    @State private var timerTask: TaskItem?
    @State private var createStart = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    @ViewBuilder
    private var stackOrContent: some View {
        if embedded {
            plannerContent
        } else {
            NavigationStack { plannerContent }
        }
    }

    private var plannerContent: some View {
        // Redrawn every minute: the "now" marker and the banner follow the clock.
        TimelineView(.everyMinute) { context in
            content(now: context.date)
        }
        .navigationTitle(Text("planner.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if !model.placeable.isEmpty {
                    Button { showPlaceable = true } label: { Image(systemName: "tray.and.arrow.down") }
                        .accessibilityLabel(Text("planner.placeable.title"))
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: startCreating) { Image(systemName: "plus") }
                    .accessibilityLabel(Text("planner.add"))
            }
        }
    }

    var body: some View {
        stackOrContent
        .onAppear {
            model.baseRange = baseRange
            model.reload()
        }
        .onChange(of: baseRange) { _, newValue in model.baseRange = newValue }
        .onDisappear { model.commitPendingDeletion() }
        .sheet(isPresented: $isCreating) {
            BlockEditSheet(model: model, block: nil, defaultStart: createStart)
        }
        .sheet(item: $blockBeingEdited) { block in
            BlockEditSheet(model: model, block: block, defaultStart: block.startMinute)
        }
        .sheet(isPresented: $showPlaceable) {
            PlaceableTasksSheet(model: model)
        }
        .fullScreenCover(item: $timerTask, onDismiss: { model.reload() }) { task in
            TimerView(task: task, store: model.store)
        }
        .alert(Text("error.save.title"), isPresented: $model.saveFailed) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
    }

    private func startCreating() {
        createStart = model.suggestedStart(at: Date())
        isCreating = true
    }

    private func open(_ block: PlannerBlock, status: BlockStatus) {
        if status == .current, let task = model.task(for: block.id) {
            timerTask = task
        } else {
            blockBeingEdited = block
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        VStack(spacing: 0) {
            header
            NowNextBanner(snapshot: model.snapshot(at: now), isToday: model.isToday)
                .padding(.horizontal)
                .padding(.bottom, 8)
            if model.showsReplanList {
                ReplanCard(model: model)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
            }
            if model.isToday {
                DayProgressBar(model: model, now: now)
                    .padding(.horizontal)
                    .padding(.bottom, 4)
            }
            if model.blocks.isEmpty {
                PlannerEmptyView(onAdd: startCreating)
            } else if typeSize.isAccessibilitySize {
                // A scaled timeline would cut the titles: the same blocks, one under the other.
                PlannerAgendaView(
                    model: model, now: now,
                    onOpen: { block, status in open(block, status: status) },
                    onEdit: { blockBeingEdited = $0 })
            } else {
                PlannerTimelineView(
                    model: model, now: now,
                    onOpen: { block, status in open(block, status: status) },
                    onEdit: { blockBeingEdited = $0 })
            }
        }
        .safeAreaInset(edge: .bottom) {
            if model.pendingDeletionID != nil {
                UndoBar(model: model)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Button { model.showPreviousDay() } label: {
                Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(Text("planner.day.previous"))

            VStack(spacing: 2) {
                Text(model.selectedDay, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.headline)
                    .multilineTextAlignment(.center)
                if model.isToday { greeting }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            if !model.isToday {
                Button("planner.today") { model.showToday() }
                    .buttonStyle(.bordered)
            }
            Button { model.showNextDay() } label: {
                Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(Text("planner.day.next"))
        }
        .padding(.horizontal, 8)
    }

    @ViewBuilder
    private var greeting: some View {
        let name = greetingName.trimmingCharacters(in: .whitespacesAndNewlines)
        Group {
            if name.isEmpty {
                Text("planner.greeting")
            } else {
                Text("planner.greeting.name \(name)")
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }
}

/// "Now / Next": the running block with its time left, then what follows. Calm wording only.
private struct NowNextBanner: View {
    let snapshot: NowSnapshot
    let isToday: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if isToday {
            VStack(alignment: .leading, spacing: 6) {
                if let current = snapshot.current, let remaining = snapshot.minutesRemaining {
                    line(icon: current.icon.systemName, title: current.title, caption: Text("planner.now.remaining \(PlannerFormat.minutes(remaining))"), header: "planner.now")
                }
                if let next = snapshot.next, let until = snapshot.minutesUntilNext {
                    line(icon: next.icon.systemName, title: next.title, caption: Text("planner.next.in \(PlannerFormat.minutes(until))"), header: "planner.next")
                }
                if snapshot.current == nil && snapshot.next == nil {
                    Text("planner.nothing")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .dsPaper(DSColor.surfaceMuted, radius: DSRadius.m)
            .accessibilityElement(children: .combine)
        }
    }

    private func line(icon: String, title: String, caption: Text, header: LocalizedStringKey) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: DSSpace.xs)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Image(systemName: icon).font(DSFont.icon).frame(minWidth: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(header).font(.caption).foregroundStyle(.secondary)
                Text(title).font(DSFont.body)
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            caption.font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

/// Discreet share of the day already gone. No number.
private struct DayProgressBar: View {
    let model: PlannerViewModel
    let now: Date

    var body: some View {
        if let minute = model.nowMinute(at: now) {
            ProgressView(value: PlannerLogic.dayProgress(atMinute: minute, in: model.visibleRange))
                .progressViewStyle(.linear)
                .tint(DSColor.accent)
                .accessibilityLabel(Text("planner.progress"))
        }
    }
}

/// Blocks marked "not today": one gesture to move them all to tomorrow, or leave them.
private struct ReplanCard: View {
    let model: PlannerViewModel
    private let maxRows = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("planner.replan.title").font(.subheadline.weight(.semibold))
            ForEach(model.toReplan.prefix(maxRows)) { block in
                Label(block.title, systemImage: block.icon.systemName)
                    .font(.subheadline)
            }
            if model.toReplan.count > maxRows {
                Text("planner.replan.more \(model.toReplan.count - maxRows)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("planner.replan.tomorrow") { model.moveReplanListToTomorrow() }
                    .buttonStyle(.borderedProminent)
                Button("planner.replan.leave") { model.dismissReplanList() }
                    .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .dsPaper(DSColor.surfaceMuted, radius: DSRadius.m)
    }
}

private struct PlannerEmptyView: View {
    let onAdd: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "calendar")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("planner.empty.title")
                .font(.title3.weight(.medium))
                .multilineTextAlignment(.center)
            Text("planner.empty.hint")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("planner.add", action: onAdd)
                .buttonStyle(.borderedProminent)
            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity)
    }
}

/// Shown for a few seconds after a deletion. The block is really deleted when the delay ends.
private struct UndoBar: View {
    let model: PlannerViewModel

    var body: some View {
        HStack {
            Text("planner.deleted")
            Spacer()
            Button("undo.action") { model.undoDelete() }
                .buttonStyle(.bordered)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous))
        .padding(.horizontal)
        .padding(.bottom, 8)
        .task(id: model.pendingDeletionID) {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { model.commitPendingDeletion() }
        }
    }
}
