import SwiftUI
import CaptureCore

/// Sorted ideas: out of the inbox, never lost. Restore or delete for good.
struct ArchivesView: View {
    @State private var model: ArchiveViewModel
    @State private var noteToDelete: Note?
    let onChange: () -> Void

    init(store: NoteStore, onChange: @escaping () -> Void) {
        _model = State(initialValue: ArchiveViewModel(store: store))
        self.onChange = onChange
    }

    var body: some View {
        Group {
            if model.notes.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "archivebox")
                        .font(.system(size: 48))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("archives.empty.title")
                        .font(.title3.weight(.medium))
                        .multilineTextAlignment(.center)
                    Text("archives.empty.hint")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
                .accessibilityElement(children: .combine)
            } else {
                list
            }
        }
        .navigationTitle(Text("organize.archives"))
        .onAppear { model.reload() }
        .confirmationDialog(
            Text("archives.delete.title"), isPresented: deleteDialogBinding, titleVisibility: .visible
        ) {
            Button("archives.delete.confirm", role: .destructive) {
                if let note = noteToDelete {
                    model.deletePermanently(note)
                    onChange()
                }
                noteToDelete = nil
            }
            Button("task.form.cancel", role: .cancel) { noteToDelete = nil }
        } message: {
            Text("archives.delete.message")
        }
        .alert(Text("error.save.title"), isPresented: $model.saveFailed) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
    }

    private var deleteDialogBinding: Binding<Bool> {
        Binding(get: { noteToDelete != nil }, set: { if !$0 { noteToDelete = nil } })
    }

    private var list: some View {
        List(model.notes) { note in
            VStack(alignment: .leading, spacing: 4) {
                Text(note.text).lineLimit(6)
                if let date = note.archivedAt {
                    Text(date, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
            .swipeActions(edge: .leading) {
                Button { restore(note) } label: {
                    Label("archives.restore", systemImage: "arrow.uturn.backward")
                }
                .tint(DSColor.accent)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) { noteToDelete = note } label: {
                    Label("archives.delete", systemImage: "trash")
                }
            }
            .accessibilityAction(named: Text("archives.restore")) { restore(note) }
            .accessibilityAction(named: Text("archives.delete")) { noteToDelete = note }
        }
    }

    private func restore(_ note: Note) {
        model.restore(note)
        onChange()
    }
}
