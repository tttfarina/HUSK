import SwiftUI
import TaskCore
import PrioritizationCore

/// "My tasks": tasks of every domain, sorted by the priority square.
/// A domain filter on top, a list (default) or the four-box square, and a quick sort.
struct DomainTasksView: View {
    @Bindable var model: DomainListViewModel
    let todayModel: TodayViewModel
    /// Entry points shown above the list (empty head, to sort, notes, shopping, archives).
    var shortcuts: [TaskShortcut] = []
    @State private var showsSquare = false
    @State private var isCreating = false
    @State private var isQuickSorting = false
    @State private var taskBeingEdited: TaskItem?
    @State private var taskToDelete: TaskItem?
    @State private var openedQuadrant: PriorityQuadrant?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The square falls back to the list with very large text.
    private var squareIsAvailable: Bool { !typeSize.isAccessibilitySize }

    var body: some View {
        VStack(spacing: 0) {
            filterPicker
            if model.visible.isEmpty {
                if shortcuts.isEmpty {
                    emptyState
                } else {
                    List {
                        shortcutSection
                        Section { emptyState.listRowBackground(Color.clear) }
                    }
                    .dsScreenBackground()
                }
            } else if showsSquare && squareIsAvailable {
                QuadrantGridView(model: model, onOpen: { openedQuadrant = $0 })
            } else {
                list
            }
        }
        .navigationTitle(Text("tab.tasks"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { isCreating = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel(Text("task.add"))
            }
            ToolbarItem(placement: .topBarTrailing) {
                if squareIsAvailable {
                    Button { showsSquare.toggle() } label: {
                        Image(systemName: showsSquare ? "list.bullet" : "square.grid.2x2")
                    }
                    .accessibilityLabel(Text(showsSquare ? "tasks.view.list" : "tasks.view.square"))
                }
            }
            ToolbarItem(placement: .topBarLeading) {
                if !showsSquare || !squareIsAvailable { EditButton() }
            }
        }
        .navigationDestination(item: $openedQuadrant) { quadrant in
            QuadrantListView(model: model, todayModel: todayModel, quadrant: quadrant)
        }
        .onAppear { model.reload() }
        .sheet(isPresented: $isCreating) {
            AddOrganizedTaskSheet(model: model, initialDomain: model.filter ?? .other)
        }
        .sheet(isPresented: $isQuickSorting, onDismiss: { model.reload() }) {
            QuickClassifyView(store: model.store, domain: model.filter)
        }
        .modifier(TaskEditingModifier(
            model: model, todayModel: todayModel,
            taskBeingEdited: $taskBeingEdited, taskToDelete: $taskToDelete))
        .alert(Text("error.save.title"), isPresented: $model.saveFailed) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
    }

    // MARK: Pieces

    @ViewBuilder
    private var filterPicker: some View {
        let picker = Picker(selection: $model.filter) {
            Text("filter.all").tag(TaskDomain?.none)
            ForEach(TaskDomain.allCases) { domain in
                Text(domain.titleKey).tag(TaskDomain?.some(domain))
            }
        } label: {
            Text("filter.label")
        }
        if typeSize.isAccessibilitySize {
            picker.pickerStyle(.menu).padding(.horizontal)
        } else {
            picker.pickerStyle(.segmented).padding(.horizontal).padding(.bottom, 8)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("tasks.empty.title")
                .font(.title3.weight(.medium))
                .multilineTextAlignment(.center)
            Text("tasks.empty.hint")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var list: some View {
        List {
            if model.showsUrgentOverloadHint {
                Section {
                    Label("hint.overload", systemImage: "info.circle")
                        .font(.callout)
                }
            }
            shortcutSection
            suggestionSection
            ForEach(PriorityLevel.displayOrder) { level in
                levelSection(level)
            }
            boxSection(.unclassified)
        }
        .dsScreenBackground()
        .animation(reduceMotion ? nil : .default, value: model.visible.map(\.id))
    }

    @ViewBuilder
    private var shortcutSection: some View {
        if !shortcuts.isEmpty {
            Section {
                ForEach(shortcuts) { shortcut in
                    NavigationLink {
                        shortcut.destination
                    } label: {
                        HStack {
                            Label(shortcut.titleKey, systemImage: shortcut.systemImage)
                            Spacer(minLength: 8)
                            if shortcut.count > 0 {
                                Text("\(shortcut.count)")
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(minHeight: 44)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    /// One section per priority level (high, medium, low). The tasks keep their own box underneath.
    @ViewBuilder
    private func levelSection(_ level: PriorityLevel) -> some View {
        let tasks = level.quadrants.flatMap { model.tasks(in: $0) }
        if !tasks.isEmpty {
            Section {
                ForEach(tasks) { task in
                    OrganizedTaskRow(
                        task: task, model: model, showsDomain: model.filter == nil,
                        onEdit: { taskBeingEdited = task }, onDelete: { taskToDelete = task })
                }
                .onMove { source, destination in
                    var reordered = tasks
                    reordered.move(fromOffsets: source, toOffset: destination)
                    model.applyOrder(reordered)
                }
            } header: {
                HStack {
                    Label(level.titleKey, systemImage: level.systemImage)
                    Spacer()
                    Text("\(tasks.count)")
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
        }
    }

    @ViewBuilder
    private var suggestionSection: some View {
        let suggestions = model.todaySuggestions
        if !suggestions.isEmpty {
            Section(header: Text("suggest.title")) {
                ForEach(suggestions) { task in
                    Label(task.title, systemImage: PriorityQuadrant.now.systemImage)
                }
                Button { model.planSuggestionsForToday() } label: {
                    Label("suggest.apply", systemImage: "calendar.badge.plus")
                }
            }
        }
    }

    @ViewBuilder
    private func boxSection(_ quadrant: PriorityQuadrant) -> some View {
        let tasks = model.tasks(in: quadrant)
        if !tasks.isEmpty {
            Section {
                ForEach(tasks) { task in
                    OrganizedTaskRow(
                        task: task, model: model, showsDomain: model.filter == nil,
                        onEdit: { taskBeingEdited = task }, onDelete: { taskToDelete = task })
                }
                .onMove { source, destination in
                    var reordered = tasks
                    reordered.move(fromOffsets: source, toOffset: destination)
                    model.applyOrder(reordered)
                }
                if quadrant == .unclassified {
                    Button { isQuickSorting = true } label: {
                        Label("quick.start", systemImage: "square.grid.2x2")
                    }
                }
            } header: {
                HStack {
                    Label(quadrant.titleKey, systemImage: quadrant.systemImage)
                    Spacer()
                    Text("\(tasks.count)")
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
        }
    }
}

/// The four boxes of the square, then the unsorted box. A box opens as a list.
struct QuadrantGridView: View {
    let model: DomainListViewModel
    let onOpen: (PriorityQuadrant) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if model.showsUrgentOverloadHint {
                    Label("hint.overload", systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow {
                        cell(.now)
                        cell(.plan)
                    }
                    GridRow {
                        cell(.quick)
                        cell(.later)
                    }
                }
                unclassifiedRow
            }
            .padding()
        }
    }

    private func cell(_ quadrant: PriorityQuadrant) -> some View {
        let tasks = model.tasks(in: quadrant)
        return Button { onOpen(quadrant) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: quadrant.systemImage)
                    .font(.title2)
                    .foregroundStyle(quadrant.tint)
                    .accessibilityHidden(true)
                Text(quadrant.titleKey).font(.headline)
                Text(quadrant.hintKey).font(.caption).foregroundStyle(.secondary)
                Text("square.count \(tasks.count)")
                    .font(.title3.monospacedDigit().weight(.semibold))
                ForEach(tasks.prefix(2)) { task in
                    Text(task.title)
                        .font(.caption)
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .padding()
            .background(quadrant.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DSRadius.m, style: .continuous).stroke(quadrant.tint.opacity(0.5), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(Text("square.cell.hint"))
    }

    @ViewBuilder
    private var unclassifiedRow: some View {
        let count = model.toClassify.count
        if count > 0 {
            Button { onOpen(.unclassified) } label: {
                HStack {
                    Label(PriorityQuadrant.unclassified.titleKey, systemImage: PriorityQuadrant.unclassified.systemImage)
                    Spacer()
                    Text("square.count \(count)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .padding()
                .frame(minHeight: 44)
                .dsPaper(DSColor.surfaceMuted, radius: DSRadius.m)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
        }
    }
}

/// The tasks of one box, opened from the square.
struct QuadrantListView: View {
    let model: DomainListViewModel
    let todayModel: TodayViewModel
    let quadrant: PriorityQuadrant
    @State private var taskBeingEdited: TaskItem?
    @State private var taskToDelete: TaskItem?

    var body: some View {
        let tasks = model.tasks(in: quadrant)
        Group {
            if tasks.isEmpty {
                Text("quadrant.empty")
                    .foregroundStyle(.secondary)
                    .padding()
            } else {
                List {
                    Section(header: Text(quadrant.hintKey)) {
                        ForEach(tasks) { task in
                            OrganizedTaskRow(
                                task: task, model: model, showsDomain: true,
                                onEdit: { taskBeingEdited = task }, onDelete: { taskToDelete = task })
                        }
                        .onMove { source, destination in
                            var reordered = tasks
                            reordered.move(fromOffsets: source, toOffset: destination)
                            model.applyOrder(reordered)
                        }
                    }
                }
                .dsScreenBackground()
                .toolbar { EditButton() }
            }
        }
        .navigationTitle(Text(quadrant.titleKey))
        .navigationBarTitleDisplayMode(.inline)
        .modifier(TaskEditingModifier(
            model: model, todayModel: todayModel,
            taskBeingEdited: $taskBeingEdited, taskToDelete: $taskToDelete))
    }
}
