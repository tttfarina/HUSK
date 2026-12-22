import SwiftUI
import SwiftData
import CaptureCore
import ProfileCore
import TaskCore
import PlannerCore
import ShoppingCore
import PrioritizationCore
import PlanCore
import IntentCore
import AdaptationCore
import ProgressCore
import OnboardingCore

@main
struct QuickCaptureApp: App {
    @State private var storage: Result<AppStorage, Error>

    init() {
        _storage = State(initialValue: Result { try AppStorage.open() })
    }

    var body: some Scene {
        WindowGroup {
            switch storage {
            case .success(let opened):
                RootView(
                    model: opened.model, todayModel: opened.todayModel,
                    plannerModel: opened.plannerModel, profileSession: opened.profileSession,
                    organizer: opened.organizer, assistant: opened.assistant, adaptation: opened.adaptation,
                    progress: opened.progress)
                    .modelContainer(opened.container)
            case .failure:
                // No technical detail shown. The store on disk is never deleted or reset.
                StorageErrorView {
                    storage = Result { try AppStorage.open() }
                }
            }
        }
    }
}

/// The local store and the state built on it.
@MainActor
struct AppStorage {
    let container: ModelContainer
    let model: NoteListViewModel
    let todayModel: TodayViewModel
    let plannerModel: PlannerViewModel
    let profileSession: ProfileSession
    let organizer: OrganizerServices
    /// Nil when the assistant bank cannot be read: the app then works without the command bar.
    let assistant: AssistantSession?
    /// Nil when the adaptation bank cannot be read: the app then works without the adaptation features.
    let adaptation: AdaptationServices?
    /// The growth counter of the Progress tab.
    let progress: ProgressServices

    /// Opens the on-device store (works offline, survives restarts). Throws if it cannot be opened.
    static func open() throws -> AppStorage {
        let container = try ModelContainer(
            for: Note.self, Profile.self, TaskItem.self, TaskStep.self, ShoppingItem.self, PlanRecord.self,
            DurationRecord.self, ProgressRecord.self)
        let store = NoteStore(context: container.mainContext)
        let taskStore = TaskStore(context: container.mainContext)
        let todayModel = TodayViewModel(store: taskStore)
        let plannerModel = PlannerViewModel(store: taskStore)
        // A note turned into a task becomes a real task planned for today.
        let model = NoteListViewModel(store: store, taskCreator: TaskCreatorAdapter(store: taskStore))
        let profileStore = ProfileStore(context: container.mainContext)
        let profileSession = try ProfileSession(store: profileStore)
        let shoppingStore = ShoppingStore(context: container.mainContext)
        // The plan journey needs the banks. If they cannot be read, the app keeps working without it.
        let planServices = (try? BankLoader.loadBundled()).map { bank in
            PlanServices(
                planStore: PlanStore(context: container.mainContext, taskStore: taskStore),
                bank: bank, selector: LocalPlanSelector())
        }
        let organizer = OrganizerServices(
            noteStore: store, taskStore: taskStore, shoppingStore: shoppingStore,
            noteModel: model, todayModel: todayModel,
            domainModel: DomainListViewModel(store: taskStore),
            shoppingModel: ShoppingViewModel(store: shoppingStore, taskStore: taskStore),
            plan: planServices)
        let adaptation = AdaptationServices(taskStore: taskStore, context: container.mainContext)
        // A task that becomes done counts for the day (the growth counter). Nothing else is read from the task.
        let progress = ProgressServices(context: container.mainContext)
        taskStore.onTaskCompleted = { _ in progress.record(.taskCompleted) }
        // The online assistant: configured from the build, asked only after the person's consent.
        let online = OnlineServices()
        let assistant = AssistantSession(
            name: profileSession.profile.assistantName, look: profileSession.profile.assistantLook,
            taskStore: taskStore, shoppingStore: shoppingStore, noteStore: store, adaptation: adaptation,
            online: online)
        return AppStorage(
            container: container, model: model, todayModel: todayModel,
            plannerModel: plannerModel, profileSession: profileSession, organizer: organizer,
            assistant: assistant, adaptation: adaptation, progress: progress)
    }
}

/// The short welcome until the profile is completed, then the four tabs (To do, Calendar, Timer, Progress), the
/// assistant's avatar at the top right of each and the command bar above the tabs.
struct RootView: View {
    let model: NoteListViewModel
    let todayModel: TodayViewModel
    let plannerModel: PlannerViewModel
    let profileSession: ProfileSession
    let organizer: OrganizerServices
    let assistant: AssistantSession?
    let adaptation: AdaptationServices?
    let progress: ProgressServices

    private enum AppTab: Hashable { case todo, calendar, timer, progress }

    @State private var tab: AppTab = .todo
    /// The first-action task to run in the timer right after the welcome ("Start").
    @State private var timerTask: TaskItem?
    @State private var showsAssistant = false
    @State private var activeRoute: RouteItem?
    /// A route asked from inside the assistant sheet: shown once the sheet is closed.
    @State private var pendingRoute: AssistantRoute?
    @State private var focusMinutes: Int?
    @State private var showsDayEnd = false
    /// Set when the introduction is over, even if its "seen" mark could not be saved (it must not loop).
    @State private var introductionOver = false
    @Environment(\.scenePhase) private var scenePhase

    /// Hours of the timeline: wake and bed times from the profile when set, else 07:00 to 22:00.
    private var plannerRange: TimelineRange {
        let profile = profileSession.profile
        return TimelineRange.fromProfile(
            wakeMinute: profile.wake.map { $0.hour * 60 + $0.minute },
            sleepMinute: profile.sleep.map { $0.hour * 60 + $0.minute })
    }

    var body: some View {
        Group {
            if profileSession.needsOnboarding && !introductionOver && IntroductionFlow.isNeeded(for: profileSession.profile) {
                // Four pages, once, before the short welcome. Skippable; readable again from the settings.
                IntroductionView(profile: profileSession.profile, store: profileSession.store) {
                    introductionOver = true
                }
                .id(profileSession.profile.id)
            } else if profileSession.needsOnboarding {
                // The long questionnaire is no longer asked here: other answers are given later,
                // from "My profile". Until then the app uses default values.
                WelcomeView(
                    profile: profileSession.profile,
                    profileStore: profileSession.store,
                    taskStore: organizer.taskStore,
                    plan: organizer.plan
                ) { task, startTimer in
                    assistant?.updateName(profileSession.profile.assistantName)
                    reloadAll()
                    if startTimer, let task { timerTask = task }
                }
                .id(profileSession.profile.id)
            } else {
                tabs
            }
        }
        .fullScreenCover(item: $timerTask, onDismiss: { todayModel.reload() }) { task in
            TimerView(task: task, store: organizer.taskStore)
        }
        .onAppear {
            connectAssistant()
            checkDayEnd()
        }
        .onChange(of: profileSession.profile.assistantName) { _, newValue in
            assistant?.updateName(newValue)
        }
        .onChange(of: profileSession.profile.assistantLook) { _, newValue in
            assistant?.updateLook(newValue)
        }
        .onChange(of: profileSession.profile.displayName) { _, newValue in
            assistant?.personalNames = [newValue]
        }
        .onChange(of: plannerRange) { _, newValue in assistant?.timeline = newValue }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { checkDayEnd() }
        }
        .environment(\.adaptation, adaptation)
        .environment(\.progress, progress)
        .environment(\.assistantEntry, assistantEntry)
    }

    /// The avatar button at the top right of each screen. Nil when the assistant is not available.
    private var assistantEntry: AssistantEntry? {
        assistant.map { value in
            AssistantEntry(look: value.look, name: value.displayName, open: { showsAssistant = true })
        }
    }

    // MARK: Tabs

    private var tabs: some View {
        TabView(selection: $tab) {
            withBar(TodoView(services: organizer, onChanged: reloadAll))
                .tabItem { tabLabel("tab.todo", "checkmark.circle", .todo) }
                .tag(AppTab.todo)
            withBar(DayView(
                plannerModel: plannerModel, todayModel: todayModel,
                greetingName: profileSession.profile.displayName, baseRange: plannerRange,
                assistant: assistant, onOpenAssistant: { showsAssistant = true }))
                .tabItem { tabLabel("tab.calendar", "calendar", .calendar) }
                .tag(AppTab.calendar)
            withBar(FocusView(store: organizer.taskStore, todayModel: todayModel, requestedMinutes: $focusMinutes))
                .tabItem { tabLabel("tab.timer", "timer", .timer) }
                .tag(AppTab.timer)
            withBar(ProgressionView(
                progress: progress, assistant: assistant, profileSession: profileSession, services: organizer,
                onPlanChanged: reloadAll))
                .tabItem { tabLabel("tab.progress", "leaf", .progress) }
                .tag(AppTab.progress)
        }
        .tint(DSColor.accent)
        .sheet(isPresented: $showsAssistant, onDismiss: presentPendingRoute) {
            if let assistant {
                AssistantView(
                    assistant: assistant,
                    profileSession: profileSession,
                    unclassifiedTasks: organizer.domainModel.toClassify.count,
                    inboxNotes: organizer.noteModel.notes.count)
            }
        }
        .sheet(isPresented: $showsDayEnd, onDismiss: reloadAll) {
            if let adaptation {
                DayEndSheet(
                    review: adaptation.dayEnd, adaptation: adaptation, todayModel: todayModel,
                    bedtimeMinute: bedtimeMinute, onChanged: reloadAll)
            }
        }
        .sheet(item: $activeRoute, onDismiss: reloadAll) { item in
            AssistantRouteSheet(
                item: item, services: organizer, profile: profileSession.profile, onChanged: reloadAll)
        }
    }

    /// The icon is filled for the active tab (a variant of the same symbol when the system has one).
    private func tabLabel(_ key: LocalizedStringKey, _ symbol: String, _ value: AppTab) -> some View {
        Label(key, systemImage: symbol)
            .environment(\.symbolVariants, tab == value ? .fill : .none)
    }

    /// The command bar floats above the tab bar, on every tab.
    @ViewBuilder
    private func withBar<Content: View>(_ content: Content) -> some View {
        if let assistant {
            content
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    CommandBar(
                        assistant: assistant,
                        onSubmitted: {
                            // A request that opens a screen already did; otherwise the answer is in the assistant screen.
                            if activeRoute == nil && !showsAssistant { showsAssistant = true }
                        })
                }
                .toolbarBackground(DSColor.surface, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)
        } else {
            content
                .toolbarBackground(DSColor.surface, for: .tabBar)
                .toolbarBackground(.visible, for: .tabBar)
        }
    }

    // MARK: Assistant wiring

    /// Bedtime from the profile (minutes since midnight), if any: it sets the end of the day.
    private var bedtimeMinute: Int? {
        profileSession.profile.sleep.map { $0.hour * 60 + $0.minute }
    }

    /// At the end of the day, or when the app is opened later: the tasks still planned and not done are offered one
    /// calm choice each. Asked at most once in the morning and once from the end of the day, and never while
    /// another screen is open.
    private func checkDayEnd() {
        guard let adaptation, !profileSession.needsOnboarding else { return }
        adaptation.dayEnd.refresh(bedtimeMinute: bedtimeMinute)
        guard adaptation.dayEnd.layout != .none, !showsAssistant, activeRoute == nil, timerTask == nil,
              adaptation.shouldPromptDayEnd(now: Date(), bedtimeMinute: bedtimeMinute) else { return }
        adaptation.markDayEndPrompted(now: Date(), bedtimeMinute: bedtimeMinute)
        showsDayEnd = true
    }

    private func connectAssistant() {
        assistant?.timeline = plannerRange
        // The person's name never goes online: sentences that contain it stay on the phone.
        assistant?.personalNames = [profileSession.profile.displayName]
        assistant?.onDataChanged = { reloadAll() }
        assistant?.onApproved = { progress.record(.planningDone) }
        assistant?.onRoute = { route in handle(route) }
    }

    private func handle(_ route: AssistantRoute) {
        if case .timer(let minutes) = route {
            focusMinutes = minutes
            tab = .timer
            showsAssistant = false
            return
        }
        if showsAssistant {
            pendingRoute = route
            showsAssistant = false
        } else {
            activeRoute = RouteItem(route: route)
        }
    }

    private func presentPendingRoute() {
        if let route = pendingRoute {
            pendingRoute = nil
            activeRoute = RouteItem(route: route)
        }
    }

    private func reloadAll() {
        todayModel.reload()
        plannerModel.reload()
        organizer.domainModel.reload()
        organizer.noteModel.reload()
    }
}

/// Calm screen shown when the local store cannot be opened.
struct StorageErrorView: View {
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("storage.error.title")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text("storage.error.message")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("storage.error.retry", action: retry)
                .buttonStyle(.borderedProminent)
        }
        .padding(32)
    }
}
