import SwiftUI
import CaptureCore
import TaskCore

/// An entry point shown at the top of a task list (kept for "All tasks", which can still show shortcuts).
struct TaskShortcut: Identifiable {
    let id: String
    let titleKey: LocalizedStringKey
    let systemImage: String
    var count = 0
    let destination: AnyView
}

/// The screens reached from the personal space and the search.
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

/// The screen of a destination, to be pushed in a `NavigationStack`.
struct TodoDestinationView: View {
    let target: TodoDestination
    let services: OrganizerServices

    var body: some View {
        switch target {
        case .allTasks:
            DomainTasksView(model: services.domainModel, todayModel: services.todayModel)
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
