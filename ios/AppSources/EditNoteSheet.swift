import SwiftUI
import CaptureCore

struct EditNoteSheet: View {
    let model: NoteListViewModel
    let note: Note
    @State private var text: String
    @Environment(\.dismiss) private var dismiss

    init(model: NoteListViewModel, note: Note) {
        self.model = model
        self.note = note
        _text = State(initialValue: note.text)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                TextEditor(text: $text)
                    .font(.title3)
                if NoteText.isTooLong(text) {
                    Label("note.tooLong", systemImage: "text.badge.minus")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .accessibilityElement(children: .combine)
                }
            }
                .padding()
                .navigationTitle(Text("note.edit.title"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("note.edit.cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("note.edit.save") {
                            if model.edit(note, text: text) { dismiss() }
                        }
                        .disabled(!NoteText.isSavable(text))
                    }
                }
        }
    }
}
