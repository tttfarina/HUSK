import SwiftUI
import CaptureCore
import PlannerCore
import PrioritizationCore
import ProfileCore
import TaskCore

/// "Personal space": everything that is not needed at every moment, one tap from "Today". The lists, the tools, the
/// ready-made routines, how much of the day is shown, and the settings.
struct PersonalSpaceView: View {
    let services: OrganizerServices
    let profileSession: ProfileSession
    let assistant: AssistantSession?
    let progress: ProgressServices
    let baseRange: TimelineRange
    let onChanged: () -> Void

    /// What opens over this screen.
    private enum Panel: String, Identifiable {
        case find, timer, progression, settings
        var id: String { rawValue }
    }

    private enum Page: Hashable {
        case list(TodoDestination)
        case timeline
    }

    @State private var path: [Page] = []
    @State private var panel: Panel?
    @State private var taskBeingEdited: TaskItem?
    /// What was picked in the search: opened once that sheet is closed.
    @State private var pending: QuickFindSheet.Pick?
    @State private var routineMinutes: [String: Int] = [:]
    /// The routine that was just added, to say so on its button.
    @State private var addedRoutine: String?
    /// Its own model: looking at the timeline does not move the agenda.
    @State private var timelineModel: PlannerViewModel
    @SwiftUI.AppStorage("tools.routines.open") private var isRoutinesOpen = false
    @SwiftUI.AppStorage("ui.focusLevel") private var level: FocusLevel = .full
    @Environment(\.dismiss) private var dismiss

    private static let lists: [TodoDestination] = [.allTasks, .shopping, .notes, .brainDump, .toSort, .archives]

    init(
        services: OrganizerServices, profileSession: ProfileSession, assistant: AssistantSession?,
        progress: ProgressServices, baseRange: TimelineRange, onChanged: @escaping () -> Void
    ) {
        self.services = services
        self.profileSession = profileSession
        self.assistant = assistant
        self.progress = progress
        self.baseRange = baseRange
        self.onChanged = onChanged
        _timelineModel = State(initialValue: PlannerViewModel(store: services.taskStore))
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: DSSpace.xl) {
                    Text("space.title")
                        .font(DSFont.largeTitle)
                        .foregroundStyle(DSColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    card {
                        row("magnifyingglass", "find.title") { panel = .find }
                            .keyboardShortcut("k", modifiers: .command)
                    }
                    EnergyPicker(level: $level)
                    group("space.lists") {
                        ForEach(Self.lists) { item in
                            if item != Self.lists.first { line }
                            row(
                                item.systemImage, item.titleKey,
                                count: item == .toSort ? services.noteModel.notes.count : 0
                            ) {
                                path.append(.list(item))
                            }
                        }
                    }
                    group("tools.title") {
                        row("calendar.day.timeline.left", "space.timeline") { path.append(.timeline) }
                        line
                        row("timer", "tab.timer") { panel = .timer }
                        line
                        row("leaf", "tab.progress") { panel = .progression }
                    }
                    card {
                        DisclosureGroup(isExpanded: $isRoutinesOpen) {
                            ForEach(RoutinePreset.all) { preset in
                                line
                                routine(preset)
                            }
                        } label: {
                            label("repeat", "tools.group.routines")
                        }
                        .tint(DSColor.textSecondary)
                    }
                    card {
                        row("gearshape", "more.title") { panel = .settings }
                    }
                }
                .padding(DSSpace.l)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(DSColor.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("assistant.close") { dismiss() }
                }
            }
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .list(let target):
                    TodoDestinationView(target: target, services: services)
                case .timeline:
                    PlannerView(
                        model: timelineModel, greetingName: profileSession.profile.displayName, baseRange: baseRange,
                        embedded: true)
                        .background(DSColor.background.ignoresSafeArea())
                }
            }
            .onAppear {
                services.domainModel.filter = nil
                services.domainModel.reload()
                services.noteModel.reload()
            }
        }
        .sheet(item: $panel, onDismiss: openPending) { item in
            switch item {
            case .find:
                QuickFindSheet(services: services, onPick: { pending = $0 }, onAdded: onChanged)
            case .timer:
                FocusView(store: services.taskStore, todayModel: services.todayModel, requestedMinutes: .constant(nil))
            case .progression:
                ProgressionView(
                    progress: progress, assistant: assistant, profileSession: profileSession, services: services,
                    onPlanChanged: onChanged)
            case .settings:
                MeView(
                    profileSession: profileSession, services: services, assistant: assistant, onPlanChanged: onChanged)
            }
        }
        .sheet(item: $taskBeingEdited, onDismiss: onChanged) { task in
            TaskEditSheet(model: services.todayModel, task: task)
        }
        .sensoryFeedback(.success, trigger: addedRoutine) { _, new in new != nil }
    }

    private func openPending() {
        switch pending {
        case .task(let task)?: taskBeingEdited = task
        case .screen(let screen)?: path.append(.list(screen))
        case nil: break
        }
        pending = nil
    }

    // MARK: Pieces

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(.horizontal, DSSpace.l)
            .padding(.vertical, DSSpace.xs)
            .dsPaper(radius: DSRadius.l)
    }

    private func group<Content: View>(
        _ title: LocalizedStringKey, @ViewBuilder _ content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: DSSpace.s) {
            Eyebrow(text: Text(title)).accessibilityAddTraits(.isHeader)
            card(content)
        }
    }

    private var line: some View {
        Rectangle().fill(DSColor.separator).frame(height: DSMetrics.hairline)
    }

    private func label(_ symbol: String, _ title: LocalizedStringKey) -> some View {
        HStack(spacing: DSSpace.m) {
            Image(systemName: symbol)
                .font(DSFont.icon)
                .foregroundStyle(DSColor.accentText)
                .frame(minWidth: 28)
                .accessibilityHidden(true)
            Text(title)
                .font(DSFont.body)
                .foregroundStyle(DSColor.textPrimary)
                .multilineTextAlignment(.leading)
        }
        .frame(minHeight: DSMetrics.minTap + DSSpace.xs)
    }

    private func row(
        _ symbol: String, _ title: LocalizedStringKey, count: Int = 0, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: DSSpace.s) {
                label(symbol, title)
                Spacer(minLength: DSSpace.s)
                if count > 0 {
                    Text(verbatim: "\(count)")
                        .font(DSFont.footnote.monospacedDigit())
                        .foregroundStyle(DSColor.textSecondary)
                }
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(DSColor.textSecondary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func routine(_ preset: RoutinePreset) -> some View {
        let value = routineMinutes[preset.id] ?? preset.minutes
        let isAdded = addedRoutine == preset.id
        return VStack(alignment: .leading, spacing: DSSpace.s) {
            Text(LocalizedStringKey(preset.titleKey))
                .font(DSFont.bodyEmphasis)
                .foregroundStyle(DSColor.textPrimary)
            Text(verbatim: preset.steps.joined(separator: " · "))
                .font(DSFont.footnote)
                .foregroundStyle(DSColor.textSecondary)
            Stepper(value: Binding(get: { value }, set: { routineMinutes[preset.id] = $0 }), in: 5...120, step: 5) {
                Text("task.row.minutes \(value)")
                    .font(DSFont.body.monospacedDigit())
                    .foregroundStyle(DSColor.textPrimary)
            }
            SoftButton(
                title: isAdded ? "space.routine.added" : "tools.routine.add",
                systemImage: isAdded ? "checkmark" : "plus", kind: .secondary
            ) {
                if services.todayModel.create(
                    title: L10n.string(preset.titleKey), minutes: value, plannedDate: Date(),
                    steps: preset.steps.map { StepDraft(title: $0) }) {
                    addedRoutine = preset.id
                    onChanged()
                }
            }
            .disabled(isAdded)
        }
        .padding(.vertical, DSSpace.m)
        .accessibilityElement(children: .contain)
    }
}

/// A ready-made routine: a title, a duration to adjust in one tap and three small steps. Texts are in the catalogue.
struct RoutinePreset: Identifiable {
    let id: String
    let minutes: Int

    var titleKey: String { "routine.\(id)" }
    var steps: [String] { (1...3).map { L10n.string("routine.\(id).\($0)") } }

    static let all = [
        RoutinePreset(id: "morning", minutes: 20),
        RoutinePreset(id: "kitchen", minutes: 15),
        RoutinePreset(id: "evening", minutes: 15)
    ]
}
