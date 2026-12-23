import SwiftUI
import CaptureCore
import PlannerCore
import PrioritizationCore
import TaskCore

/// An entry point shown at the top of a task list (kept for "All tasks", which can still show shortcuts).
struct TaskShortcut: Identifiable {
    let id: String
    let titleKey: LocalizedStringKey
    let systemImage: String
    var count = 0
    let destination: AnyView
}

/// The screens behind the tools drawer and the search.
enum TodoDestination: String, Hashable, Identifiable, CaseIterable {
    case allTasks, toSort, shopping, brainDump, notes, archives
    var id: String { rawValue }

    /// Key of the String Catalog.
    var titleID: String {
        switch self {
        case .allTasks: return "todo.menu.all"
        case .toSort: return "organize.triage"
        case .shopping: return "domain.shopping"
        case .brainDump: return "organize.dump"
        case .notes: return "tasks.shortcut.notes"
        case .archives: return "organize.archives"
        }
    }

    var titleKey: LocalizedStringKey { LocalizedStringKey(titleID) }

    var systemImage: String {
        switch self {
        case .allTasks: return "list.bullet"
        case .toSort: return "tray"
        case .shopping: return "cart"
        case .brainDump: return "square.and.pencil"
        case .notes: return "note.text"
        case .archives: return "archivebox"
        }
    }
}

/// The first tab, "To do": now, then next, then the rest of today. How much is shown follows the energy level the
/// person chose; what is hidden is only put away. Tools and search are one tap away, never on the screen.
struct TodoView: View {
    let services: OrganizerServices
    let onChanged: () -> Void

    @State private var destination: TodoDestination?
    @State private var isCreating = false
    @State private var isQuickSorting = false
    @State private var taskBeingEdited: TaskItem?
    @State private var taskToDelete: TaskItem?
    @State private var timerTask: TaskItem?
    @State private var showsTools = false
    @State private var isFinding = false
    /// What was chosen in the drawer or the search: opened once that sheet is closed.
    @State private var pending: QuickFindSheet.Pick?
    @State private var expanded: Set<PriorityLevel> = [.high]
    /// The day of today, whatever day the calendar tab shows.
    @State private var nowModel: PlannerViewModel
    @State private var now = Date()
    @SwiftUI.AppStorage("ui.focusLevel") private var level: FocusLevel = .gentle
    @Environment(\.scenePhase) private var scenePhase

    init(services: OrganizerServices, onChanged: @escaping () -> Void) {
        self.services = services
        self.onChanged = onChanged
        _nowModel = State(initialValue: PlannerViewModel(store: services.taskStore))
    }

    private var todayModel: TodayViewModel { services.todayModel }
    private var domainModel: DomainListViewModel { services.domainModel }

    /// Changes whenever a task changes state or day, so that "now" and "next" follow what the priority rows do.
    private var taskStamp: [String] {
        domainModel.allTasks.map { "\($0.id.uuidString)\($0.stateRaw)\($0.plannedDate?.timeIntervalSince1970 ?? 0)" }
    }

    var body: some View {
        let focus = currentFocus
        NavigationStack {
            List {
                header.dsListPlain()
                EnergyPicker(level: $level).dsListPlain()
                nowSection(focus)
                nextSection(focus)
                restSection(focus)
                if level.showsLater {
                    suggestionSection
                    ForEach(PriorityLevel.displayOrder) { item in
                        levelSection(item)
                    }
                    unsortedSection
                }
            }
            .listStyle(.plain)
            .dsScreenBackground()
            .navigationTitle(Text("tab.todo"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    barButton("line.3.horizontal", "tools.title") { showsTools = true }
                    barButton("magnifyingglass", "find.title") { isFinding = true }
                        .keyboardShortcut("k", modifiers: .command)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    barButton("plus", "task.add") { isCreating = true }
                }
            }
            .assistantToolbar()
            .navigationDestination(item: $destination) { target in destinationView(target) }
            .onAppear {
                domainModel.filter = nil
                domainModel.reload()
                services.noteModel.reload()
                refreshNow()
            }
            .onChange(of: taskStamp) { refreshNow() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { refreshNow() }
            }
            .task {
                // "Now" follows the clock while the screen is shown.
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    now = Date()
                }
            }
        }
        .sheet(isPresented: $showsTools, onDismiss: openPending) {
            ToolsSheet(services: services, onOpen: { pending = .screen($0) }, onAdded: onChanged)
        }
        .sheet(isPresented: $isFinding, onDismiss: openPending) {
            QuickFindSheet(services: services, onPick: { pending = $0 }, onAdded: onChanged)
        }
        .sheet(isPresented: $isCreating, onDismiss: changed) {
            TaskEditSheet(model: todayModel, task: nil)
        }
        .sheet(item: $taskBeingEdited, onDismiss: changed) { task in
            TaskEditSheet(model: todayModel, task: task)
        }
        .sheet(isPresented: $isQuickSorting, onDismiss: onChanged) {
            QuickClassifyView(store: domainModel.store, domain: nil)
        }
        .fullScreenCover(item: $timerTask, onDismiss: changed) { task in
            TimerView(task: task, store: services.taskStore)
        }
        .confirmationDialog(
            Text("task.delete.confirm.title"), isPresented: deleteBinding, titleVisibility: .visible
        ) {
            Button("task.delete", role: .destructive) {
                if let task = taskToDelete { todayModel.delete(task) }
                taskToDelete = nil
                onChanged()
            }
            Button("task.form.cancel", role: .cancel) { taskToDelete = nil }
        } message: {
            Text("task.delete.confirm.message")
        }
        .alert(Text("error.save.title"), isPresented: Bindable(todayModel).saveFailed) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { taskToDelete != nil }, set: { if !$0 { taskToDelete = nil } })
    }

    private func barButton(
        _ symbol: String, _ label: LocalizedStringKey, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(DSFont.icon)
                .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
        }
        .accessibilityLabel(Text(label))
    }

    private func openPending() {
        switch pending {
        case .task(let task)?: taskBeingEdited = task
        case .screen(let screen)?: destination = screen
        case nil: break
        }
        pending = nil
    }

    private func refreshNow() {
        now = Date()
        todayModel.reload()
        nowModel.showToday()
    }

    // MARK: Header

    private var header: some View {
        let tasks = todayModel.today
        let done = tasks.filter { $0.state == .done }.count
        return VStack(alignment: .leading, spacing: DSSpace.xs) {
            Text(now, format: .dateTime.weekday(.wide).day().month(.wide))
                .font(DSFont.title)
                .foregroundStyle(DSColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(headerLine(done: done, total: tasks.count))
                .font(DSFont.footnote)
                .foregroundStyle(DSColor.textSecondary)
        }
    }

    private func headerLine(done: Int, total: Int) -> LocalizedStringKey {
        if total == 0 { return "todo.header.empty" }
        if done == total { return "todo.header.alldone" }
        return "todo.header.progress \(done) \(total)"
    }

    // MARK: Now and next

    private var minute: Int { nowModel.minute(of: now) }

    private var currentFocus: NowNextFocus {
        let timed = Set(nowModel.blocks.map(\.id))
        let untimed = todayModel.today
            .filter { $0.state != .done && !$0.needsReplanning && !timed.contains($0.id) }
            .map(\.id)
        return NowNextFocus(blocks: nowModel.blocks, untimed: untimed, atMinute: minute)
    }

    @ViewBuilder
    private func nowSection(_ focus: NowNextFocus) -> some View {
        if let id = focus.nowID, let task = nowModel.task(for: id) {
            NowCard(
                task: task, minutesRemaining: focus.minutesRemaining, level: level,
                canShiftNext: focus.block != nil && !focus.upcoming.isEmpty,
                actions: NowCard.Actions(
                    start: { timerTask = task },
                    done: { todayModel.toggleDone(task); changed() },
                    toggleStep: { todayModel.toggleStep($0); changed() },
                    adjustMinutes: { adjust(task, block: focus.block, by: $0) },
                    shiftNext: {
                        if let next = focus.upcoming.first { nowModel.move(id: next.id, byMinutes: PlannerLogic.snapStep) }
                        changed()
                    },
                    notToday: { putAside(task, block: focus.block) }))
                .id(id)
                .dsListPlain()
        } else if todayModel.today.isEmpty {
            EmptyState(
                illustration: .sun, title: "today.empty.title", message: "today.empty.hint",
                actionTitle: "task.add", action: { isCreating = true })
                .dsListPlain()
        } else {
            Card(padding: DSSpace.xl) {
                Text("planner.nothing")
                    .font(DSFont.title3)
                    .foregroundStyle(DSColor.textPrimary)
            }
            .dsListPlain()
        }
    }

    @ViewBuilder
    private func nextSection(_ focus: NowNextFocus) -> some View {
        let next = focus.upcoming.prefix(level.nextLimit).compactMap { nowModel.task(for: $0.id) }
        if !next.isEmpty, let until = focus.minutesUntilNext {
            VStack(alignment: .leading, spacing: DSSpace.xs) {
                TitleAndDetail(title: "planner.next") { Text("planner.next.in \(PlannerFormat.minutes(until))") }
                if let transition = focus.transitionMinutes {
                    Text("todo.transition \(transition)")
                        .font(DSFont.footnote)
                        .foregroundStyle(DSColor.textSecondary)
                }
            }
            .padding(.top, DSSpace.m)
            .dsListPlain()
            ForEach(next) { task in todayRow(task) }
        }
    }

    /// The other tasks of today, up to what the energy level shows.
    @ViewBuilder
    private func restSection(_ focus: NowNextFocus) -> some View {
        let shown = Set(focus.upcoming.prefix(level.nextLimit).map(\.id) + [focus.nowID].compactMap { $0 })
        let others = todayModel.today.filter { task in
            !shown.contains(task.id) && (level == .full || (task.state != .done && !task.needsReplanning))
        }
        let visible = Array(others.prefix(level.todayLimit ?? others.count))
        if !visible.isEmpty {
            SectionHeader(title: "todo.section.today", count: visible.count)
                .padding(.top, DSSpace.m)
                .dsListPlain()
            ForEach(visible) { task in todayRow(task) }
        }
        if others.count > visible.count {
            Text("todo.rest.hidden")
                .font(DSFont.footnote)
                .foregroundStyle(DSColor.textSecondary)
                .dsListPlain()
        }
    }

    private func todayRow(_ task: TaskItem) -> some View {
        TaskRow(
            task: task,
            onToggleDone: { todayModel.toggleDone(task); changed() },
            onStartTimer: { timerTask = task })
            .contentShape(Rectangle())
            .onTapGesture { taskBeingEdited = task }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) { taskToDelete = task } label: {
                    Label("task.delete", systemImage: "trash")
                }
            }
            .accessibilityAction(named: Text("task.edit")) { taskBeingEdited = task }
            .accessibilityAction(named: Text("task.delete")) { taskToDelete = task }
            .dsListCard()
    }

    private func changed() {
        if nowModel.saveFailed {
            nowModel.saveFailed = false
            todayModel.saveFailed = true // one calm message for the screen
        }
        refreshNow()
        onChanged()
    }

    private func adjust(_ task: TaskItem, block: PlannerBlock?, by delta: Int) {
        if let block {
            nowModel.updateBlock(
                id: block.id, title: block.title, startMinute: block.startMinute,
                duration: min(TaskLimits.maxMinutes, NowNextFocus.adjustedDuration(of: block, by: delta, atMinute: minute)),
                icon: block.icon, color: block.color)
        } else {
            let minutes = min(TaskLimits.maxMinutes, max(PlannerLogic.minDuration, task.estimatedMinutes + delta))
            todayModel.update(
                task, title: task.title, minutes: minutes, plannedDate: task.plannedDate, steps: drafts(of: task))
        }
        changed()
    }

    /// "Not today": a block waits in the calendar's list to replan, a task without a time just loses its day.
    private func putAside(_ task: TaskItem, block: PlannerBlock?) {
        if let block {
            nowModel.skipToday(id: block.id)
        } else {
            todayModel.update(
                task, title: task.title, minutes: task.estimatedMinutes, plannedDate: nil, steps: drafts(of: task))
        }
        changed()
    }

    private func drafts(of task: TaskItem) -> [StepDraft] {
        task.orderedSteps.map { StepDraft(id: $0.id, title: $0.title, isDone: $0.isDone) }
    }

    @ViewBuilder
    private var suggestionSection: some View {
        let suggestions = domainModel.todaySuggestions
        if !suggestions.isEmpty {
            Card(tint: DSColor.accentSoft) {
                VStack(alignment: .leading, spacing: DSSpace.s) {
                    Text("suggest.title")
                        .font(DSFont.headline)
                        .foregroundStyle(DSColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(suggestions) { task in
                        Label(task.title, systemImage: PriorityQuadrant.now.systemImage)
                            .font(DSFont.body)
                            .foregroundStyle(DSColor.textPrimary)
                    }
                    SoftButton(title: "suggest.apply", systemImage: "calendar.badge.plus", kind: .secondary) {
                        domainModel.planSuggestionsForToday()
                        onChanged()
                    }
                }
            }
            .dsListPlain()
        }
    }

    // MARK: Priorities

    /// The open tasks of a level that are not already in today's list.
    private func tasks(for level: PriorityLevel) -> [TaskItem] {
        let todayIDs = Set(todayModel.today.map(\.id))
        return level.quadrants.flatMap { domainModel.tasks(in: $0) }.filter { !todayIDs.contains($0.id) }
    }

    @ViewBuilder
    private func levelSection(_ level: PriorityLevel) -> some View {
        let list = tasks(for: level)
        let isOpen = expanded.contains(level)
        if !list.isEmpty {
            Button {
                if expanded.contains(level) { expanded.remove(level) } else { expanded.insert(level) }
            } label: {
                HStack(spacing: DSSpace.s) {
                    SectionHeader(title: level.titleKey, systemImage: level.systemImage, count: list.count)
                    Image(systemName: "chevron.down")
                        .font(DSFont.footnote)
                        .foregroundStyle(DSColor.textSecondary)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: DSMetrics.minTap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(isOpen ? "todo.expanded" : "todo.collapsed"))
            .dsListPlain()
            if isOpen && level == .high && domainModel.showsUrgentOverloadHint {
                Label("hint.overload", systemImage: "info.circle")
                    .font(DSFont.callout)
                    .foregroundStyle(DSColor.textSecondary)
                    .dsListPlain()
            }
            if isOpen {
                ForEach(list) { task in row(task) }
            }
        }
    }

    @ViewBuilder
    private var unsortedSection: some View {
        let list = domainModel.tasks(in: .unclassified).filter { task in
            !todayModel.today.contains(where: { $0.id == task.id })
        }
        if !list.isEmpty {
            SectionHeader(
                title: PriorityQuadrant.unclassified.titleKey, systemImage: PriorityQuadrant.unclassified.systemImage,
                count: list.count)
                .dsListPlain()
            ForEach(list) { task in row(task) }
            SoftButton(title: "quick.start", systemImage: "square.grid.2x2", kind: .secondary, fillsWidth: false) {
                isQuickSorting = true
            }
            .dsListPlain()
        }
    }

    private func row(_ task: TaskItem) -> some View {
        OrganizedTaskRow(
            task: task, model: domainModel, showsDomain: true,
            onEdit: { taskBeingEdited = task }, onDelete: { taskToDelete = task })
            .dsListCard()
    }

    // MARK: Destinations

    @ViewBuilder
    private func destinationView(_ target: TodoDestination) -> some View {
        switch target {
        case .allTasks:
            DomainTasksView(model: domainModel, todayModel: todayModel)
        case .toSort:
            TriageView(services: services)
        case .shopping:
            ShoppingView(model: services.shoppingModel)
        case .brainDump:
            BrainDumpView(services: services)
        case .notes:
            NoteListView(model: services.noteModel)
        case .archives:
            ArchivesView(store: services.noteStore, onChange: { services.noteModel.reload() })
        }
    }
}
