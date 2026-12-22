import SwiftUI
import CaptureCore
import ProfileCore

struct NoteListView: View {
    @Bindable var model: NoteListViewModel
    let profileSession: ProfileSession
    @State private var isShowingProfile = false
    @State private var isCapturing = false
    @State private var noteBeingEdited: Note?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            Group {
                if model.notes.isEmpty {
                    EmptyStateView()
                } else {
                    list
                }
            }
            .navigationTitle(Text("list.title"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { isShowingProfile = true } label: {
                        Image(systemName: "person.crop.circle")
                    }
                    .accessibilityLabel(Text("profile.open"))
                }
            }
            .overlay(alignment: .bottomTrailing) { addButton }
            .overlay(alignment: .bottom) { undoBanner }
            .animation(reduceMotion ? nil : .default, value: model.lastDeleted)
        }
        // The inbox can change elsewhere (sorting, archives): refresh when coming back.
        .onAppear { model.reload() }
        .sheet(isPresented: $isCapturing) {
            CaptureSheet(model: model)
        }
        .sheet(isPresented: $isShowingProfile) {
            MyProfileView(session: profileSession)
        }
        .sheet(item: $noteBeingEdited) { note in
            EditNoteSheet(model: model, note: note)
        }
        .alert(Text("error.save.title"), isPresented: $model.saveFailed) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
    }

    private var list: some View {
        List {
            ForEach(model.notes) { note in
                NoteRow(note: note)
                    .contentShape(Rectangle())
                    .onTapGesture { noteBeingEdited = note }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) { model.delete(note) } label: {
                            Label("note.delete", systemImage: "trash")
                        }
                    }
                    .swipeActions(edge: .leading) {
                        Button { model.convertToTask(note) } label: {
                            Label("note.convert", systemImage: "checkmark.circle")
                        }
                        .tint(.green)
                    }
                    .accessibilityAction(named: Text("note.edit")) { noteBeingEdited = note }
                    .accessibilityAction(named: Text("note.convert")) { model.convertToTask(note) }
                    .accessibilityAction(named: Text("note.delete")) { model.delete(note) }
            }
        }
        // Keeps the last rows clear of the floating button.
        .safeAreaPadding(.bottom, 80)
    }

    private var addButton: some View {
        Button { isCapturing = true } label: {
            Image(systemName: "plus")
                .font(.title.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(Circle().fill(Color.accentColor))
                .shadow(radius: 4, y: 2)
        }
        .padding(20)
        .accessibilityLabel(Text("capture.fab.label"))
    }

    @ViewBuilder
    private var undoBanner: some View {
        if model.lastDeleted != nil {
            UndoBanner(model: model)
                .padding(.horizontal)
                .padding(.bottom, 100)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }
}

private struct EmptyStateView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("list.empty.title")
                .font(.title3.weight(.medium))
                .multilineTextAlignment(.center)
            Text("list.empty.hint")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .accessibilityElement(children: .combine)
    }
}

private struct UndoBanner: View {
    let model: NoteListViewModel

    var body: some View {
        HStack {
            Text("undo.deleted")
            Spacer()
            Button("undo.action") { model.undoDelete() }
                .bold()
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        // Disappears by itself; a new deletion restarts the timer.
        .task(id: model.lastDeleted?.id) {
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { model.dismissUndo() }
        }
    }
}
