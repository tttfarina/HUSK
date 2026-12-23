import SwiftUI
import CaptureCore
import PlannerCore
import PrioritizationCore
import ShoppingCore
import TaskCore

/// "Lists": the names of the lists on one line, the chosen one below. Something is added by typing in the dashed line
/// or by taking one of the ready-made ideas. No other step is asked.
struct ListsView: View {
    let services: OrganizerServices
    let onOpenSpace: () -> Void
    let onChanged: () -> Void

    @SwiftUI.AppStorage("ui.list") private var list: TodoList = .todo
    /// The parts of the screen that are folded. What is done starts folded.
    @State private var folded: Set<String> = ["done"]
    /// Which ideas are shown (see `ListIdea.page`).
    @State private var turn = 0
    @State private var isCreating = false
    @State private var isSorting = false
    @State private var opened: TaskItem?
    @State private var taskBeingEdited: TaskItem?
    @State private var taskToDelete: TaskItem?
    @State private var noteBeingEdited: Note?
    @State private var itemBeingEdited: ShoppingItem?
    @State private var dayResult: ShoppingDayResult?
    /// The day of the task that is opened.
    @State private var dayModel: PlannerViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(services: OrganizerServices, onOpenSpace: @escaping () -> Void, onChanged: @escaping () -> Void) {
        self.services = services
        self.onOpenSpace = onOpenSpace
        self.onChanged = onChanged
        _dayModel = State(initialValue: PlannerViewModel(store: services.taskStore))
    }

    private var domainModel: DomainListViewModel { services.domainModel }
    private var shoppingModel: ShoppingViewModel { services.shoppingModel }
    private var noteModel: NoteListViewModel { services.noteModel }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DSSpace.xl) {
                TopBar(
                    onOpenSpace: onOpenSpace, addLabel: "task.add",
                    onAdd: list.newTaskDomain == nil ? nil : { isCreating = true }
                ) { EmptyView() }
                    .padding(.horizontal, DSSpace.l)
                titles
                VStack(alignment: .leading, spacing: DSSpace.l) {
                    content
                    ideasSection
                    doneSection
                }
                .padding(.horizontal, DSSpace.l)
            }
            .padding(.top, DSSpace.s)
            // Room for the star, which rises above the bar.
            .padding(.bottom, DSSpace.xxl + DSSpace.l)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(DSColor.background.ignoresSafeArea())
        .onAppear(perform: reload)
        .onChange(of: list) {
            turn = 0
            dayResult = nil
        }
        .sheet(isPresented: $isCreating, onDismiss: changed) {
            AddOrganizedTaskSheet(model: domainModel, initialDomain: list.newTaskDomain ?? .other)
        }
        .sheet(item: $opened, onDismiss: changed) { task in
            TaskDetailSheet(
                task: task, plannerModel: dayModel, todayModel: services.todayModel, level: .full, onChanged: changed)
        }
        .sheet(item: $noteBeingEdited) { note in EditNoteSheet(model: noteModel, note: note) }
        .sheet(item: $itemBeingEdited) { item in ShoppingItemSheet(model: shoppingModel, item: item) }
        .sheet(isPresented: $isSorting, onDismiss: changed) {
            NavigationStack {
                TriageView(services: services)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("assistant.close") { isSorting = false }
                        }
                    }
            }
        }
        .modifier(TaskEditingModifier(
            model: domainModel, todayModel: services.todayModel,
            taskBeingEdited: $taskBeingEdited, taskToDelete: $taskToDelete))
        .alert(Text("error.save.title"), isPresented: failureBinding) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
    }

    /// The sheets show their own message while they are open.
    private var failureBinding: Binding<Bool> {
        Binding(
            get: {
                (domainModel.saveFailed || shoppingModel.saveFailed || noteModel.saveFailed)
                    && opened == nil && !isCreating && !isSorting
            },
            set: { shown in
                guard !shown else { return }
                domainModel.saveFailed = false
                shoppingModel.saveFailed = false
                noteModel.saveFailed = false
            })
    }

    private func reload() {
        domainModel.reload()
        shoppingModel.reload()
        noteModel.reload()
    }

    private func changed() {
        reload()
        onChanged()
    }

    // MARK: The names of the lists

    private var titles: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .firstTextBaseline, spacing: DSSpace.xl) {
                    ForEach(TodoList.allCases) { item in
                        Button { list = item } label: {
                            Text(item.titleKey)
                                .font(DSFont.largeTitle)
                                .foregroundStyle(item == list ? DSColor.textPrimary : DSColor.control)
                                .lineLimit(1)
                                .frame(minHeight: DSMetrics.minTap)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(item == list ? [.isSelected, .isHeader] : [])
                        .id(item)
                    }
                }
                .padding(.horizontal, DSSpace.l)
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .sensoryFeedback(.selection, trigger: list)
            .onAppear { proxy.scrollTo(list, anchor: .leading) }
            .onChange(of: list) { _, new in
                withAnimation(reduceMotion ? nil : DSMotion.calm) { proxy.scrollTo(new, anchor: .leading) }
            }
        }
    }

    // MARK: What the list holds

    @ViewBuilder
    private var content: some View {
        switch list {
        case .todo:
            let tasks = domainModel.open(in: .todo)
            ForEach(PriorityLevel.displayOrder) { level in
                taskSection(
                    id: level.rawValue, title: Text(level.shortKey), symbol: level.shapeName, fill: level.fill,
                    tasks: tasks.filter { PriorityLevel(quadrant: $0.quadrant) == level },
                    placeholder: level.placeholderKey, quadrant: level.defaultQuadrant)
            }
            taskSection(
                id: "open", title: Text("tab.todo"), symbol: nil, fill: DSColor.surfaceMuted,
                tasks: tasks.filter { $0.quadrant == .unclassified }, placeholder: "lists.add", quadrant: .unclassified)
        case .home, .work:
            taskSection(
                id: "open", title: Text("tab.todo"), symbol: nil, fill: DSColor.surfaceMuted,
                tasks: domainModel.open(in: list), placeholder: "lists.add", quadrant: .unclassified)
        case .shopping:
            shoppingSection
        case .mind:
            mindSection
        }
    }

    private func taskSection(
        id: String, title: Text, symbol: String?, fill: Color, tasks: [TaskItem],
        placeholder: LocalizedStringKey, quadrant: PriorityQuadrant
    ) -> some View {
        part(id: id, title: title, symbol: symbol, count: tasks.count, fill: fill) {
            ForEach(tasks) { task in line(task) }
            AddLine(placeholder: placeholder) { text in
                let added = domainModel.create(
                    title: text, domain: list.newTaskDomain ?? .other, quadrant: quadrant)
                if added { onChanged() }
                return added
            }
        }
    }

    private var shoppingSection: some View {
        part(id: "open", title: Text("tab.todo"), count: shoppingModel.toBuy.count) {
            ForEach(shoppingModel.toBuy) { item in line(item) }
            AddLine(placeholder: "shopping.add.placeholder") { shoppingModel.add($0) || shoppingModel.lastError == nil }
            if !shoppingModel.toBuy.isEmpty {
                quietButton("shopping.day.add", symbol: "calendar.badge.plus") {
                    dayResult = shoppingModel.addToMyDay(title: L10n.string("shopping.task.title"))
                    onChanged()
                }
            }
            switch dayResult {
            case .created: note("shopping.day.created")
            case .alreadyPlanned: note("shopping.day.already")
            case .nothingToBuy, nil: EmptyView()
            }
        }
    }

    private var mindSection: some View {
        part(id: "open", title: Text("lists.mind.open"), count: noteModel.notes.count) {
            AddLine(placeholder: "dump.placeholder") { noteModel.capture($0) }
            if noteModel.textTooLong { note("note.tooLong") }
            ForEach(noteModel.notes) { item in
                TaskLine(
                    emoji: TitleEmoji.emoji(for: item.text) ?? "💭", fill: DSColor.work, title: item.text,
                    onOpen: { noteBeingEdited = item })
                    .contextMenu {
                        Button { convert(item) } label: { Label("note.convert", systemImage: "checkmark.circle") }
                        Button(role: .destructive) { noteModel.delete(item) } label: {
                            Label("note.delete", systemImage: "trash")
                        }
                    }
                    .accessibilityAction(named: Text("note.convert")) { convert(item) }
                    .accessibilityAction(named: Text("note.delete")) { noteModel.delete(item) }
            }
            if noteModel.lastDeleted != nil {
                quietButton("undo.action", symbol: "arrow.uturn.backward") { noteModel.undoDelete() }
            }
            if !noteModel.notes.isEmpty {
                quietButton("organize.triage", symbol: "tray") { isSorting = true }
            }
        }
    }

    private func convert(_ item: Note) {
        noteModel.convertToTask(item)
        changed()
    }

    // MARK: Done

    @ViewBuilder
    private var doneSection: some View {
        switch list {
        case .todo, .home, .work:
            let tasks = domainModel.done(in: list)
            if !tasks.isEmpty {
                part(id: "done", title: Text("lists.done"), count: tasks.count) {
                    ForEach(tasks) { task in line(task) }
                }
            }
        case .shopping:
            if !shoppingModel.checked.isEmpty {
                part(id: "done", title: Text("lists.done"), count: shoppingModel.checked.count) {
                    ForEach(shoppingModel.checked) { item in line(item) }
                    quietButton("shopping.clear", symbol: "trash") { shoppingModel.clearChecked() }
                }
            }
        case .mind:
            EmptyView()
        }
    }

    // MARK: Ready-made ideas

    private var availableIdeas: [ListIdea] {
        let present: [String]
        switch list {
        case .todo, .home, .work: present = domainModel.open(in: list).map(\.title)
        case .shopping: present = shoppingModel.toBuy.map(\.name)
        case .mind: present = noteModel.notes.map(\.text)
        }
        let taken = Set(present.map { $0.localizedLowercase })
        return ListIdea.all(for: list).filter { !taken.contains(L10n.string($0.titleKey).localizedLowercase) }
    }

    @ViewBuilder
    private var ideasSection: some View {
        let ideas = availableIdeas
        if !ideas.isEmpty {
            VStack(alignment: .leading, spacing: DSSpace.s) {
                HStack(spacing: DSSpace.s) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("lists.ideas")
                            .font(DSFont.section)
                            .foregroundStyle(DSColor.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Text("lists.ideas.hint")
                            .font(DSFont.footnote)
                            .foregroundStyle(DSColor.textSecondary)
                    }
                    Spacer(minLength: 0)
                    if ideas.count > ListIdea.pageSize {
                        Button {
                            withAnimation(reduceMotion ? nil : DSMotion.calm) { turn += 1 }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(DSFont.bodyEmphasis)
                                .foregroundStyle(DSColor.textPrimary)
                                .frame(minWidth: DSMetrics.minTap, minHeight: DSMetrics.minTap)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("lists.ideas.more"))
                    }
                }
                ForEach(ListIdea.page(of: ideas, turn: turn)) { idea in ideaLine(idea) }
            }
            .padding(.top, DSSpace.s)
        }
    }

    private func ideaLine(_ idea: ListIdea) -> some View {
        let title = L10n.string(idea.titleKey)
        return Button { add(idea, title: title) } label: {
            HStack(spacing: DSSpace.s) {
                HStack(spacing: DSSpace.m) {
                    EmojiDisc(emoji: TitleEmoji.emoji(for: title) ?? list.emoji, fill: list.fill)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: title)
                            .font(DSFont.bodyEmphasis)
                            .foregroundStyle(DSColor.textPrimary)
                        if let minutes = idea.minutes {
                            Text(verbatim: PlannerFormat.minutes(minutes))
                                .font(DSFont.footnote.monospacedDigit())
                                .foregroundStyle(DSColor.textSecondary)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(DSSpace.m)
                .frame(minHeight: 64)
                .dsPaper(radius: DSRadius.xl)
                PlusDisc()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(Text("shopping.add"))
    }

    private func add(_ idea: ListIdea, title: String) {
        withAnimation(reduceMotion ? nil : DSMotion.calm) { insert(idea, title: title) }
        onChanged()
    }

    private func insert(_ idea: ListIdea, title: String) {
        switch idea.list {
        case .todo, .home, .work:
            domainModel.create(
                title: title, domain: idea.list.newTaskDomain ?? .other,
                minutes: idea.minutes ?? TaskLimits.defaultMinutes)
        case .shopping:
            shoppingModel.add(title)
        case .mind:
            noteModel.capture(title)
        }
    }

    // MARK: Lines

    private func line(_ task: TaskItem) -> some View {
        let look = TaskAppearance(task)
        return TaskLine(
            emoji: look.emoji, fill: look.fill, title: task.title, detail: detail(of: task),
            isDone: task.state == .done, steps: task.orderedSteps, onOpen: { open(task) },
            onToggle: {
                withAnimation(reduceMotion ? nil : DSMotion.calm) { domainModel.toggleDone(task) }
                onChanged()
            },
            onToggleStep: { step in
                services.todayModel.toggleStep(step)
                changed()
            })
            .contextMenu { menu(for: task) }
            .accessibilityAction(named: Text("task.plan.today")) { planToday(task) }
            .accessibilityAction(named: Text("task.edit")) { taskBeingEdited = task }
            .accessibilityAction(named: Text("task.delete")) { taskToDelete = task }
    }

    private func line(_ item: ShoppingItem) -> some View {
        TaskLine(
            emoji: TitleEmoji.emoji(for: item.name) ?? "🛒", fill: DSColor.shopping, title: item.name,
            detail: item.quantity, isDone: item.isChecked, onOpen: { itemBeingEdited = item },
            onToggle: {
                withAnimation(reduceMotion ? nil : DSMotion.calm) { shoppingModel.toggle(item) }
            })
            .contextMenu {
                Button(role: .destructive) { shoppingModel.delete(item) } label: {
                    Label("task.delete", systemImage: "trash")
                }
            }
            .accessibilityAction(named: Text("task.delete")) { shoppingModel.delete(item) }
    }

    /// "25 min", with the day when there is one.
    private func detail(of task: TaskItem) -> String {
        let minutes = PlannerFormat.minutes(task.estimatedMinutes)
        guard let day = task.plannedDate, task.state != .done else { return minutes }
        return minutes + " · " + (Calendar.current.isDateInToday(day)
            ? L10n.string("tab.today")
            : day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
    }

    /// Everything else that can be done with a task, on a long press: nothing of it takes room on the screen.
    @ViewBuilder
    private func menu(for task: TaskItem) -> some View {
        if task.state != .done {
            Button { planToday(task) } label: { Label("task.plan.today", systemImage: "calendar") }
        }
        Button { taskBeingEdited = task } label: { Label("task.edit", systemImage: "pencil") }
        Picker(selection: Binding(
            get: { task.quadrant },
            set: { value in
                domainModel.classify(task, as: value)
                onChanged()
            })
        ) {
            ForEach(PriorityQuadrant.allCases) { value in
                Label(value.titleKey, systemImage: value.systemImage).tag(value)
            }
        } label: {
            Label("task.quadrant", systemImage: "arrow.up.arrow.down")
        }
        .pickerStyle(.menu)
        Picker(selection: Binding(
            get: { task.domain },
            set: { value in
                domainModel.setDomain(task, value)
                onChanged()
            })
        ) {
            ForEach(TaskDomain.allCases) { value in
                Label(value.titleKey, systemImage: value.systemImage).tag(value)
            }
        } label: {
            Label("task.domain", systemImage: "folder")
        }
        .pickerStyle(.menu)
        Button(role: .destructive) { taskToDelete = task } label: { Label("task.delete", systemImage: "trash") }
    }

    private func planToday(_ task: TaskItem) {
        services.todayModel.planForToday(task)
        changed()
    }

    private func open(_ task: TaskItem) {
        // A task without a day has no time to follow: it opens on its own details.
        guard let day = task.plannedDate, task.state != .done else {
            taskBeingEdited = task
            return
        }
        dayModel.show(day: day)
        opened = task
    }

    // MARK: Pieces

    private func setFolded(_ id: String, _ isFolded: Bool) {
        if isFolded {
            folded.insert(id)
        } else {
            folded.remove(id)
        }
    }

    private func part<Content: View>(
        id: String, title: Text, symbol: String? = nil, count: Int, fill: Color = DSColor.surfaceMuted,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isOpen = Binding(
            get: { !folded.contains(id) },
            set: { setFolded(id, !$0) })
        return VStack(alignment: .leading, spacing: DSSpace.s) {
            FoldHeader(
                title: title, systemImage: symbol, count: count > 0 ? count : nil, fill: fill, isOpen: isOpen)
            if isOpen.wrappedValue { content() }
        }
    }

    private func quietButton(
        _ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(DSFont.headline)
                .foregroundStyle(DSColor.accentText)
                .frame(minHeight: DSMetrics.minTap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(DSFont.footnote)
            .foregroundStyle(DSColor.textSecondary)
    }
}

/// The dashed line of a list: type, Return, it is added, and the field is ready for the next one.
struct AddLine: View {
    let placeholder: LocalizedStringKey
    /// Returns false when nothing could be added: the text then stays in the field.
    let onAdd: (String) -> Bool

    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(spacing: DSSpace.s) {
            TextField(text: $text, axis: .vertical) {
                Text(placeholder).foregroundStyle(DSColor.textSecondary)
            }
            .lineLimit(1...4)
            .font(DSFont.body)
            .foregroundStyle(DSColor.textPrimary)
            .focused($isFocused)
            .submitLabel(.done)
            // A field on several lines receives Return as a line break: it means "add". A pasted list keeps its lines.
            .onChange(of: text) { old, new in
                if new == old + "\n" {
                    text = old
                    submit()
                }
            }
            Button { if isEmpty { isFocused = true } else { submit() } } label: { PlusDisc() }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("shopping.add"))
        }
        .padding(.leading, DSSpace.l)
        .padding(.trailing, DSSpace.s)
        .padding(.vertical, DSSpace.xs)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
        .onTapGesture { isFocused = true }
        .dsDashed()
    }

    private func submit() {
        guard !isEmpty else { return }
        if onAdd(text) { text = "" }
        isFocused = true
    }
}

// MARK: - How the lists look

extension TodoList {
    var titleKey: LocalizedStringKey {
        switch self {
        case .todo: return "tab.todo"
        case .shopping: return "domain.shopping"
        case .home: return "lists.home"
        case .work: return "domain.work"
        case .mind: return "organize.dump"
        }
    }

    /// The emoji of an idea whose words give none.
    var emoji: String {
        switch self {
        case .todo: return "📝"
        case .shopping: return "🛒"
        case .home: return "🏠"
        case .work: return "💼"
        case .mind: return "💭"
        }
    }

    var fill: Color {
        switch self {
        case .todo: return DSColor.other
        case .shopping: return DSColor.shopping
        case .home: return DSColor.housework
        case .work, .mind: return DSColor.work
        }
    }
}

extension PriorityLevel {
    /// The word alone ("High"): the capsule already says what it is about.
    var shortKey: LocalizedStringKey {
        switch self {
        case .high: return "lists.high"
        case .medium: return "lists.medium"
        case .low: return "lists.low"
        }
    }

    var placeholderKey: LocalizedStringKey {
        switch self {
        case .high: return "lists.high.add"
        case .medium: return "lists.medium.add"
        case .low: return "lists.low.add"
        }
    }

    /// Each level has its own shape, so that colour never carries the meaning alone.
    var shapeName: String {
        switch self {
        case .high: return "arrowtriangle.up.fill"
        case .medium: return "circle.fill"
        case .low: return "arrowtriangle.down.fill"
        }
    }

    var fill: Color {
        switch self {
        case .high: return DSColor.other
        case .medium: return DSColor.shopping
        case .low: return DSColor.work
        }
    }
}
