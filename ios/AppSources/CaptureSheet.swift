import SwiftUI
import CaptureCore

/// Quick entry: keyboard up immediately, Return saves and clears the field
/// so several notes can be added in a row.
struct CaptureSheet: View {
    let model: NoteListViewModel
    @State private var text = ""
    @State private var showConfirmation = false
    @FocusState private var isFocused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    TextField("capture.placeholder", text: $text, axis: .vertical)
                        .lineLimit(1...6)
                        .focused($isFocused)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .font(.title3)
                    Button(action: save) {
                        Image(systemName: "arrow.up.circle.fill").font(.largeTitle)
                    }
                    .disabled(!NoteText.isSavable(text))
                    .accessibilityLabel(Text("capture.add"))
                }
                if NoteText.isTooLong(text) {
                    Label("note.tooLong", systemImage: "text.badge.minus")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .accessibilityElement(children: .combine)
                }
                if showConfirmation {
                    Label("capture.confirmation", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(DSColor.done)
                        .transition(.opacity)
                }
                Spacer()
            }
            .padding()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("capture.done") { dismiss() }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .sensoryFeedback(.success, trigger: model.captureCount)
        .task { isFocused = true }
    }

    private func save() {
        // Blank: silently ignored. Too long: refused, the hint above explains it.
        guard NoteText.isSavable(text), model.capture(text) else { return }
        text = ""
        isFocused = true
        withAnimation(reduceMotion ? nil : .easeInOut) { showConfirmation = true }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation(reduceMotion ? nil : .easeInOut) { showConfirmation = false }
        }
    }
}
