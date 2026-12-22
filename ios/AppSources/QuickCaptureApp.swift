import SwiftUI
import SwiftData
import CaptureCore
import ProfileCore
import TaskCore
import PlannerCore
import ShoppingCore
import PrioritizationCore
import PlanCore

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
                    organizer: opened.organizer)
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

    /// Opens the on-device store (works offline, survives restarts). Throws if it cannot be opened.
    static func open() throws -> AppStorage {
        let container = try ModelContainer(for: Note.self, Profile.self, TaskItem.self, TaskStep.self, ShoppingItem.self, PlanRecord.self)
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
        return AppStorage(
            container: container, model: model, todayModel: todayModel,
            plannerModel: plannerModel, profileSession: profileSession, organizer: organizer)
    }
}

/// The short welcome until the profile is completed, then the tabs.
struct RootView: View {
    let model: NoteListViewModel
    let todayModel: TodayViewModel
    let plannerModel: PlannerViewModel
    let profileSession: ProfileSession
    let organizer: OrganizerServices
    /// The first-action task to run in the timer right after the welcome ("Start").
    @State private var timerTask: TaskItem?

    /// Hours of the timeline: wake and bed times from the profile when set, else 07:00 to 22:00.
    private var plannerRange: TimelineRange {
        let profile = profileSession.profile
        return TimelineRange.fromProfile(
            wakeMinute: profile.wake.map { $0.hour * 60 + $0.minute },
            sleepMinute: profile.sleep.map { $0.hour * 60 + $0.minute })
    }

    var body: some View {
        Group {
            if profileSession.needsOnboarding {
                // The long questionnaire is no longer asked here: other answers are given later,
                // from "My profile". Until then the app uses default values.
                WelcomeView(
                    profile: profileSession.profile,
                    profileStore: profileSession.store,
                    taskStore: organizer.taskStore,
                    plan: organizer.plan
                ) { task, startTimer in
                    todayModel.reload()
                    plannerModel.reload()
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
    }

    private var tabs: some View {
        TabView {
            TodayView(model: todayModel)
                .tabItem { Label("tab.today", systemImage: "sun.max") }
            PlannerView(
                model: plannerModel,
                greetingName: profileSession.profile.displayName,
                baseRange: plannerRange)
                .tabItem { Label("tab.planner", systemImage: "calendar") }
            OrganizeHomeView(services: organizer, profile: profileSession.profile) {
                todayModel.reload()
                plannerModel.reload()
            }
                .tabItem { Label("tab.organize", systemImage: "square.grid.2x2") }
            NoteListView(model: model, profileSession: profileSession)
                .tabItem { Label("tab.toSort", systemImage: "tray") }
        }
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
