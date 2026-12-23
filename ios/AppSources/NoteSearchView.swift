import SwiftUI
import CaptureCore
import IntentCore

/// "Find a note": a search field over the notes kept on the device.
struct NoteSearchView: View {
    let model: NoteListViewModel
    @State private var query: String
    @Environment(\.dismiss) private var dismiss

    init(model: NoteListViewModel, query: String?) {
        self.model = model
        _query = State(initialValue: query ?? "")
    }

    var body: some View {
        NavigationStack {
            let results = NoteSearch.filter(model.notes, query: query)
            List {
                if results.isEmpty {
                    Text("search.empty").foregroundStyle(.secondary)
                } else {
                    ForEach(results) { note in NoteRow(note: note) }
                }
            }
            .dsScreenBackground()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("search.prompt"))
            .navigationTitle(Text("search.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("assistant.close") { dismiss() }
                }
            }
            .onAppear { model.reload() }
        }
    }
}
