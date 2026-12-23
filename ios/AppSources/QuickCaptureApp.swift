import SwiftUI
import UIKit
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
    /// Nil when the assistant bank cannot be read: the app then works without it.
    let assistant: AssistantSession?
    /// Nil when the adaptation bank cannot be read: the app then works without the adaptation features.
    let adaptation: AdaptationServices?
    /// The growth counter of the progress screen.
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

/// The short welcome until the profile is completed, then the three places of the app: the lists, the assistant (in the
/// middle of the bar) and the day. Everything else is in the personal space, one tap from the lists and the day.
struct RootView: View {
    let model: NoteListViewModel
    let todayModel: TodayViewModel
    let plannerModel: PlannerViewModel
    let profileSession: ProfileSession
    let organizer: OrganizerServices
    let assistant: AssistantSession?
    let adaptation: AdaptationServices?
    let progress: ProgressServices

    @State private var tab: AppTab = .day
    /// The first-action task to run in the timer right after the welcome ("Start").
    @State private var timerTask: TaskItem?
    /// How the assistant opens next (keyboard, microphone). It goes back to `.home` by itself.
    @State private var assistantStart: AssistantStart = .home
    @State private var activeRoute: RouteItem?
    @State private var showsSpace = false
    @State private var showsTimer = false
    @State private var focusMinutes: Int?
    @State private var isKeyboardShown = false
    @State private var showsDayEnd = false
    @State private var lastActiveDay = Date()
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
            guard phase == .active else { return }
            // Opened again on another day: the day shown follows.
            if !Calendar.current.isDateInToday(lastActiveDay) { plannerModel.showToday() }
            lastActiveDay = Date()
            reloadAll()
            checkDayEnd()
        }
        .tint(DSColor.accent)
        .environment(\.adaptation, adaptation)
        .environment(\.progress, progress)
    }

    // MARK: Tabs

    private var tabs: some View {
        TabView(selection: $tab) {
            withBar(ListsView(services: organizer, onOpenSpace: { showsSpace = true }, onChanged: reloadAll))
                .tag(AppTab.lists)
            if let assistant {
                withBar(AssistantView(assistant: assistant, profileSession: profileSession, start: $assistantStart))
                    .tag(AppTab.assistant)
            }
            withBar(DayView(
                plannerModel: plannerModel, todayModel: todayModel, baseRange: plannerRange,
                onOpenSpace: { showsSpace = true }, onChanged: reloadAll))
                .tag(AppTab.day)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            isKeyboardShown = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            isKeyboardShown = false
        }
        .sheet(isPresented: $showsSpace, onDismiss: reloadAll) {
            PersonalSpaceView(
                services: organizer, profileSession: profileSession, assistant: assistant, progress: progress,
                baseRange: plannerRange, onChanged: reloadAll)
        }
        .sheet(isPresented: $showsTimer, onDismiss: reloadAll) {
            FocusView(store: organizer.taskStore, todayModel: todayModel, requestedMinutes: $focusMinutes)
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

    /// The bar of the app replaces the one of the system. It steps aside while the keyboard is open.
    private func withBar<Content: View>(_ content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !isKeyboardShown {
                    AppBar(
                        selection: $tab, assistantName: assistant?.displayName, onTalk: { assistantStart = .voice })
                }
            }
            .toolbar(.hidden, for: .tabBar)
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
        guard adaptation.dayEnd.layout != .none, tab != .assistant, !showsSpace, !showsTimer,
              activeRoute == nil, timerTask == nil,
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
            showsTimer = true
        } else {
            activeRoute = RouteItem(route: route)
        }
    }

    private func reloadAll() {
        todayModel.reload()
        plannerModel.reload()
        organizer.domainModel.reload()
        organizer.noteModel.reload()
        organizer.shoppingModel.reload()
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
