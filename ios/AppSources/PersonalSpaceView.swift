import SwiftUI
import CaptureCore
import ConversationCore
import PlannerCore
import PrioritizationCore
import ProfileCore
import TaskCore

/// "Personal space": everything that is not needed at every moment, one tap from the calendar. The search, the look of
/// the app and of the spirit, the hour-by-hour view, the progress, the archives and the settings.
struct PersonalSpaceView: View {
    let services: OrganizerServices
    let profileSession: ProfileSession
    let assistant: AssistantSession?
    let progress: ProgressServices
    let reminders: ReminderCenter
    let baseRange: TimelineRange
    let onChanged: () -> Void

    /// What opens over this screen.
    private enum Panel: String, Identifiable {
        case find, progression, settings
        var id: String { rawValue }
    }

    private enum Page: Hashable {
        case list(TodoDestination)
        case timeline, appearance, account
    }

    @State private var path: [Page] = []
    @State private var panel: Panel?
    @State private var taskBeingEdited: TaskItem?
    /// What was picked in the search: opened once that sheet is closed.
    @State private var pending: QuickFindSheet.Pick?
    /// Its own model: looking at the timeline does not move the agenda.
    @State private var timelineModel: PlannerViewModel
    @Environment(\.dismiss) private var dismiss

    init(
        services: OrganizerServices, profileSession: ProfileSession, assistant: AssistantSession?,
        progress: ProgressServices, reminders: ReminderCenter, baseRange: TimelineRange,
        onChanged: @escaping () -> Void
    ) {
        self.services = services
        self.profileSession = profileSession
        self.assistant = assistant
        self.progress = progress
        self.reminders = reminders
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
                    card { appearance }
                    card {
                        row("calendar.day.timeline.left", "space.timeline") { path.append(.timeline) }
                        line
                        row("leaf", "tab.progress") { panel = .progression }
                        line
                        row(
                            TodoDestination.toSort.systemImage, TodoDestination.toSort.titleKey,
                            count: services.noteModel.notes.count
                        ) { path.append(.list(.toSort)) }
                        line
                        row(TodoDestination.archives.systemImage, TodoDestination.archives.titleKey) {
                            path.append(.list(.archives))
                        }
                    }
                    card {
                        if let account = assistant?.online?.account {
                            accountRow(account)
                            line
                        }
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
                case .appearance:
                    AppearanceView(profileSession: profileSession, assistant: assistant)
                case .account:
                    if let account = assistant?.online?.account { AccountView(account: account) }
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
            case .progression:
                ProgressionView(
                    progress: progress, assistant: assistant, profileSession: profileSession, services: services,
                    reminders: reminders, onPlanChanged: onChanged)
            case .settings:
                MeView(
                    profileSession: profileSession, services: services, assistant: assistant, reminders: reminders,
                    onPlanChanged: onChanged)
            }
        }
        .sheet(item: $taskBeingEdited, onDismiss: onChanged) { task in
            TaskEditSheet(model: services.todayModel, task: task)
        }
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

    private var line: some View {
        Rectangle().fill(DSColor.separator).frame(height: DSMetrics.hairline)
    }

    /// The spirit as it is, with its name.
    private var appearance: some View {
        Button { path.append(.appearance) } label: {
            HStack(spacing: DSSpace.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("appearance.title").font(DSFont.body).foregroundStyle(DSColor.textPrimary)
                    Text("appearance.hint").font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: DSSpace.s)
                if assistant != nil {
                    SpiritMark(look: profileSession.profile.spirit, isAlive: true)
                        .frame(width: 44, height: 44)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, DSSpace.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Who is signed in, or nothing more than the word: an account is never pushed on anybody.
    private func accountRow(_ account: AccountModel) -> some View {
        Button { path.append(.account) } label: {
            HStack(spacing: DSSpace.s) {
                label("person", "account.title")
                Spacer(minLength: DSSpace.s)
                if let status = account.status {
                    Group {
                        if status.needsSignIn { Text("account.signInAgain") } else { Text(verbatim: status.email) }
                    }
                    .font(DSFont.footnote)
                    .foregroundStyle(DSColor.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                }
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(DSColor.textSecondary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task { await account.load() }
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
}
