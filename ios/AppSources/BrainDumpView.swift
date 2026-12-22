import SwiftUI
import TriageCore

/// "Empty your head": type or dictate one idea, Return, the field empties, repeat.
/// Nothing is decided here; the ideas wait in the inbox.
struct BrainDumpView: View {
    let services: OrganizerServices
    @State private var model: BrainDumpViewModel
    @State private var text = ""
    @State private var askWhatNext = false
    @State private var goToTriage = false
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    init(services: OrganizerServices) {
        self.services = services
        _model = State(initialValue: BrainDumpViewModel(store: services.noteStore))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("dump.hint")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(alignment: .top) {
                TextField("dump.placeholder", text: $text, axis: .vertical)
                    .lineLimit(1...8)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit(submit)
                    .font(.title3)
                Button(action: submit) {
                    Image(systemName: "arrow.up.circle.fill").font(.largeTitle)
                }
                .frame(minWidth: 44, minHeight: 44)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel(Text("capture.add"))
            }
            if model.dumpedCount > 0 {
                Text("dump.count \(model.dumpedCount)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if model.lastSkippedTooLong > 0 {
                Label("note.tooLong", systemImage: "text.badge.minus")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding()
        .navigationTitle(Text("organize.dump"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("capture.done") { finish() }
            }
        }
        .navigationDestination(isPresented: $goToTriage) {
            TriageView(services: services)
        }
        .confirmationDialog(Text("dump.finish.title"), isPresented: $askWhatNext, titleVisibility: .visible) {
            Button("dump.finish.sortNow") { goToTriage = true }
            Button("dump.finish.later") { dismiss() }
        }
        .sensoryFeedback(.success, trigger: model.dumpedCount)
        .alert(Text("error.save.title"), isPresented: $model.saveFailed) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
        .onDisappear { services.noteModel.reload() }
        .task { focused = true }
    }

    private func submit() {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        model.submit(text)
        // Lines that were too long come back in the field: nothing is lost or cut.
        text = model.lastRejected.joined(separator: "\n")
        focused = true
    }

    private func finish() {
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { submit() }
        if model.dumpedCount > 0 {
            askWhatNext = true
        } else {
            dismiss()
        }
    }
}
