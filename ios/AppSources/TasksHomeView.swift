import SwiftUI
import CaptureCore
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

/// Where the discreet menu of "To do" leads. Nothing of the former "Tasks" tab was removed: everything is here.
private enum TodoDestination: String, Hashable, Identifiable {
    case allTasks, toSort, shopping, brainDump, notes, archives
    var id: String { rawValue }
}

/// The first tab, "To do": today first (a ring and the tasks of the day), then the other tasks by priority
/// (high, medium, low), then those not sorted yet. A discreet menu leads to all tasks, to sort, shopping,
/// empty my head, my notes and archives.
struct TodoView: View {
    let services: OrganizerServices
    let onChanged: () -> Void

    @State private var destination: TodoDestination?
    @State private var isCreating = false
    @State private var isQuickSorting = false
    @State private var taskBeingEdited: TaskItem?
    @State private var taskToDelete: TaskItem?
    @State private var timerTask: TaskItem?

    private var todayModel: TodayViewModel { services.todayModel }
    private var domainModel: DomainListViewModel { services.domainModel }

    /// Changes whenever a task changes state or day, so that the day's ring follows what the priority rows do.
    private var taskStamp: [String] {
        domainModel.allTasks.map { "\($0.id.uuidString)\($0.stateRaw)\($0.plannedDate?.timeIntervalSince1970 ?? 0)" }
    }

    var body: some View {
        NavigationStack {
            List {
                header.dsListPlain()
                todaySection
                suggestionSection
                ForEach(PriorityLevel.displayOrder) { level in
                    levelSection(level)
                }
                unsortedSection
            }
            .listStyle(.plain)
            .dsScreenBackground()
            .navigationTitle(Text("tab.todo"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { menu }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { isCreating = true } label: {
                        Image(systemName: "plus")
                            .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                    }
                    .accessibilityLabel(Text("task.add"))
                }
            }
            .assistantToolbar()
            .navigationDestination(item: $destination) { target in destinationView(target) }
            .onAppear {
                domainModel.filter = nil
                domainModel.reload()
                todayModel.reload()
                services.noteModel.reload()
            }
            .onChange(of: taskStamp) { todayModel.reload() }
        }
        .sheet(isPresented: $isCreating, onDismiss: onChanged) {
            TaskEditSheet(model: todayModel, task: nil)
        }
        .sheet(item: $taskBeingEdited, onDismiss: onChanged) { task in
            TaskEditSheet(model: todayModel, task: task)
        }
        .sheet(isPresented: $isQuickSorting, onDismiss: onChanged) {
            QuickClassifyView(store: domainModel.store, domain: nil)
        }
        .fullScreenCover(item: $timerTask, onDismiss: onChanged) { task in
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

    // MARK: Header

    private var header: some View {
        let tasks = todayModel.today
        let done = tasks.filter { $0.state == .done }.count
        let total = tasks.count
        let fraction = total == 0 ? 0 : Double(done) / Double(total)
        return Card(tint: DSColor.morning) {
            HStack(spacing: DSSpace.l) {
                ProgressRing(
                    fraction: fraction, lineWidth: 10, tint: DSColor.accent, track: DSColor.surface,
                    label: "todo.ring.a11y", value: Text("todo.header.progress \(done) \(total)")
                ) {
                    Text("\(done)/\(total)")
                        .font(DSFont.figureSmall)
                        .foregroundStyle(DSColor.textPrimary)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
                .frame(width: 88, height: 88)

                VStack(alignment: .leading, spacing: DSSpace.xs) {
                    Text(Date.now, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(DSFont.title3)
                        .foregroundStyle(DSColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(headerLine(done: done, total: total))
                        .font(DSFont.callout)
                        .foregroundStyle(DSColor.textPrimary)
                }
            }
        }
    }

    private func headerLine(done: Int, total: Int) -> LocalizedStringKey {
        if total == 0 { return "todo.header.empty" }
        if done == total { return "todo.header.alldone" }
        return "todo.header.progress \(done) \(total)"
    }

    // MARK: Today

    @ViewBuilder
    private var todaySection: some View {
        let tasks = todayModel.today
        SectionHeader(title: "todo.section.today", systemImage: "sun.max", count: tasks.isEmpty ? nil : tasks.count)
            .dsListPlain()
        if tasks.isEmpty {
            EmptyState(
                illustration: .sun, title: "today.empty.title", message: "today.empty.hint",
                actionTitle: "task.add", action: { isCreating = true })
                .dsListPlain()
        } else {
            ForEach(tasks) { task in
                TaskRow(
                    task: task,
                    onToggleDone: { todayModel.toggleDone(task); onChanged() },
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
                    .dsListCard(tint: task.state == .done ? DSColor.surfaceMuted : nil)
            }
        }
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
        if !list.isEmpty {
            SectionHeader(title: level.titleKey, systemImage: level.systemImage, count: list.count)
                .dsListPlain()
            if level == .high && domainModel.showsUrgentOverloadHint {
                Label("hint.overload", systemImage: "info.circle")
                    .font(DSFont.callout)
                    .foregroundStyle(DSColor.textSecondary)
                    .dsListPlain()
            }
            ForEach(list) { task in row(task) }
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

    // MARK: Menu and destinations

    private var menu: some View {
        Menu {
            Button { destination = .allTasks } label: {
                Label("todo.menu.all", systemImage: "list.bullet")
            }
            Button { destination = .toSort } label: {
                Label("organize.triage", systemImage: "tray.full")
            }
            Button { destination = .shopping } label: {
                Label("domain.shopping", systemImage: "cart")
            }
            Button { destination = .brainDump } label: {
                Label("organize.dump", systemImage: "square.and.pencil")
            }
            Button { destination = .notes } label: {
                Label("tasks.shortcut.notes", systemImage: "note.text")
            }
            Button { destination = .archives } label: {
                Label("organize.archives", systemImage: "archivebox")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
        }
        .accessibilityLabel(Text("todo.menu"))
    }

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
