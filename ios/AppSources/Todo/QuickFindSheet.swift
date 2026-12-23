import SwiftUI
import CaptureCore
import CompletionCore
import IntentCore
import TaskCore

/// One field to write something down or to find it again (also Cmd+K with a keyboard). Return adds the task to today.
struct QuickFindSheet: View {
    enum Pick {
        case task(TaskItem)
        case screen(TodoDestination)
    }

    let services: OrganizerServices
    /// The sheet closes itself first: the caller opens what was picked once it is gone.
    let onPick: (Pick) -> Void
    let onAdded: () -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool
    @Environment(\.dismiss) private var dismiss

    private static let maxResults = 8

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var words: [String] { CompletionText.fold(text).split(separator: " ").map(String.init) }

    private func matches(_ value: String) -> Bool {
        let folded = CompletionText.fold(value)
        return words.allSatisfy { folded.contains($0) }
    }

    private var tasks: [TaskItem] {
        guard !words.isEmpty else { return [] }
        return Array(
            services.domainModel.allTasks
                .filter { $0.state != .done && matches($0.title) }
                .prefix(Self.maxResults))
    }

    private var notes: [Note] {
        Array(NoteSearch.filter(services.noteModel.notes, query: text).prefix(Self.maxResults))
    }

    private var screens: [TodoDestination] {
        TodoDestination.allCases.filter { matches(L10n.string($0.titleID)) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DSSpace.xs) {
                    TextField("find.placeholder", text: $text)
                        .font(DSFont.title3)
                        .foregroundStyle(DSColor.textPrimary)
                        .focused($isFocused)
                        .submitLabel(.done)
                        .onSubmit(addTask)
                        .padding(.horizontal, DSSpace.l)
                        .frame(minHeight: 52)
                        .dsPaper(radius: DSRadius.m)
                        .padding(.bottom, DSSpace.s)
                    if !trimmed.isEmpty {
                        row("plus", Text("find.add \(trimmed)"), action: addTask)
                        row("note.text", Text("find.note"), action: keepNote)
                    }
                    if services.todayModel.lastError == .titleTooLong {
                        Text("task.form.titleTooLong").font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
                    }
                    if !tasks.isEmpty {
                        title("find.group.tasks")
                        ForEach(tasks) { task in
                            row(task.domain.systemImage, Text(task.title), ink: task.domain.ink) { pick(.task(task)) }
                        }
                    }
                    if !notes.isEmpty {
                        title("find.group.notes")
                        ForEach(notes) { note in
                            row("note.text", Text(note.text)) { pick(.screen(.notes)) }
                        }
                    }
                    if !screens.isEmpty {
                        title("find.group.screens")
                        ForEach(screens) { screen in
                            row(screen.systemImage, Text(screen.titleKey)) { pick(.screen(screen)) }
                        }
                    }
                }
                .padding(DSSpace.l)
            }
            .background(DSColor.background.ignoresSafeArea())
            .navigationTitle(Text("find.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("assistant.close") { dismiss() }
                }
            }
        }
        .onAppear {
            services.domainModel.reload()
            services.noteModel.reload()
        }
        .task { isFocused = true }
    }

    private func title(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(DSFont.headline)
            .foregroundStyle(DSColor.textSecondary)
            .padding(.top, DSSpace.l)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(
        _ symbol: String, _ label: Text, ink: Color = DSColor.textSecondary, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: DSSpace.m) {
                Image(systemName: symbol)
                    .font(DSFont.icon)
                    .foregroundStyle(ink)
                    .frame(minWidth: 28)
                    .accessibilityHidden(true)
                label
                    .font(DSFont.body)
                    .foregroundStyle(DSColor.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.vertical, DSSpace.s)
            .frame(minHeight: DSMetrics.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func pick(_ value: Pick) {
        onPick(value)
        dismiss()
    }

    private func addTask() {
        guard !trimmed.isEmpty, services.todayModel.create(
            title: trimmed, minutes: TaskLimits.defaultMinutes, plannedDate: Date(), steps: []) else { return }
        onAdded()
        dismiss()
    }

    private func keepNote() {
        guard services.noteModel.capture(trimmed) else { return }
        onAdded()
        dismiss()
    }
}
