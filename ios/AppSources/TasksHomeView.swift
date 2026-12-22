import SwiftUI
import CaptureCore
import PrioritizationCore

/// An entry point shown at the top of the task list.
struct TaskShortcut: Identifiable {
    let id: String
    let titleKey: LocalizedStringKey
    let systemImage: String
    var count = 0
    let destination: AnyView
}

/// The "Tasks" tab: the priority list (high, medium, low), the domain filter, and the shortcuts
/// (empty my head, to sort, notes, shopping, archives).
struct TasksHomeView: View {
    let services: OrganizerServices
    let onChanged: () -> Void

    var body: some View {
        NavigationStack {
            DomainTasksView(model: services.domainModel, todayModel: services.todayModel, shortcuts: shortcuts)
                .onAppear { services.noteModel.reload() }
        }
    }

    private var shortcuts: [TaskShortcut] {
        [
            TaskShortcut(
                id: "dump", titleKey: "organize.dump", systemImage: "square.and.pencil",
                destination: AnyView(BrainDumpView(services: services))),
            TaskShortcut(
                id: "triage", titleKey: "organize.triage", systemImage: "tray.full",
                count: services.noteModel.notes.count,
                destination: AnyView(TriageView(services: services))),
            TaskShortcut(
                id: "notes", titleKey: "tasks.shortcut.notes", systemImage: "note.text",
                destination: AnyView(NoteListView(model: services.noteModel))),
            TaskShortcut(
                id: "shopping", titleKey: "domain.shopping", systemImage: "cart",
                destination: AnyView(ShoppingView(model: services.shoppingModel))),
            TaskShortcut(
                id: "archives", titleKey: "organize.archives", systemImage: "archivebox",
                destination: AnyView(ArchivesView(store: services.noteStore, onChange: { services.noteModel.reload() }))),
        ]
    }
}
