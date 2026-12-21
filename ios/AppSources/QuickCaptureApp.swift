import SwiftUI
import SwiftData
import CaptureCore
import ProfileCore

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
                RootView(model: opened.model, profileSession: opened.profileSession)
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
    let profileSession: ProfileSession

    /// Opens the on-device store (works offline, survives restarts). Throws if it cannot be opened.
    static func open() throws -> AppStorage {
        let container = try ModelContainer(for: Note.self, Profile.self)
        let store = NoteStore(context: container.mainContext)
        let model = NoteListViewModel(store: store, taskCreator: PlaceholderTaskCreator())
        let profileStore = ProfileStore(context: container.mainContext)
        let profileSession = try ProfileSession(store: profileStore)
        return AppStorage(container: container, model: model, profileSession: profileSession)
    }
}

/// The welcome questionnaire until it is completed, then the notes.
struct RootView: View {
    let model: NoteListViewModel
    let profileSession: ProfileSession

    var body: some View {
        if profileSession.needsOnboarding {
            QuestionnaireView(questionnaire: profileSession.questionnaire)
        } else {
            NoteListView(model: model, profileSession: profileSession)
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

/// Stand-in until the "daily planning" feature exists. Does nothing for now.
struct PlaceholderTaskCreator: TaskCreating {
    func createTask(title: String) throws {}
}
