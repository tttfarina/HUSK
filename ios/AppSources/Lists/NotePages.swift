import SwiftUI

/// The notes kept for themselves: a title, two lines.
struct NotePages: View {
    let model: ListsModel
    let onOpen: (NotePage) -> Void

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if model.pages.isEmpty {
                Text("lists.empty").font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary).frame(minHeight: 60)
            }
            ForEach(model.pages) { page in
                Button { onOpen(page) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: page.title).font(.system(.title3)).lineLimit(1)
                        if !page.excerpt.isEmpty {
                            Text(verbatim: page.excerpt).font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary)
                                .lineLimit(2)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .padding(.vertical, DSSpace.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("lists.makeTask", systemImage: "checkmark") { model.makeTask(of: page) }
                    Button("cal.delete", systemImage: "trash", role: .destructive) { model.deleteNote(page.id) }
                }
                Rectangle().fill(DSColor.separator).frame(height: 1)
            }
        }
        .animation(DSMotion.settle, value: model.pages)
    }
}

/// A note, full page. Saved when it is closed.
struct NoteEditor: View {
    let page: NotePage
    let onSave: (String) -> Void
    let onDelete: () -> Void

    @State private var text: String
    @State private var isDeleted = false
    @FocusState private var isWriting: Bool
    @Environment(\.dismiss) private var dismiss

    init(page: NotePage, onSave: @escaping (String) -> Void, onDelete: @escaping () -> Void) {
        self.page = page
        self.onSave = onSave
        self.onDelete = onDelete
        _text = State(initialValue: page.text)
    }

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .font(DSFont.body)
                .scrollContentBackground(.hidden)
                .focused($isWriting)
                .padding(.horizontal, DSSpace.page - 5)
                .background(DSColor.sheet.ignoresSafeArea())
                .accessibilityLabel(Text("lists.name.notes"))
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("cal.delete", role: .destructive) {
                            isDeleted = true
                            dismiss()
                            onDelete()
                        }
                        .tint(DSColor.textSecondary)
                    }
                    ToolbarItem(placement: .confirmationAction) { Button("lists.save") { dismiss() } }
                }
        }
        .onAppear { if page.excerpt.isEmpty { isWriting = true } }
        .onDisappear { if !isDeleted { onSave(text) } }
    }
}
