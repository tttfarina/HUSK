import SwiftUI
import TriageCore

/// Sorting: one idea at a time, full screen, one tap to place it.
struct TriageView: View {
    let services: OrganizerServices
    @State private var model: TriageViewModel

    init(services: OrganizerServices) {
        self.services = services
        _model = State(initialValue: TriageViewModel(
            noteStore: services.noteStore, taskStore: services.taskStore,
            shoppingStore: services.shoppingStore))
    }

    fileprivate struct Option: Identifiable {
        let choice: TriageChoice
        let title: LocalizedStringKey
        let image: String
        var id: String { "\(choice)" }
    }

    private let options: [Option] = [
        Option(choice: .shopping, title: "domain.shopping", image: "cart"),
        Option(choice: .housework, title: "domain.housework", image: "house"),
        Option(choice: .work, title: "domain.work", image: "briefcase"),
        Option(choice: .otherTask, title: "triage.otherTask", image: "checklist"),
        Option(choice: .keepAsNote, title: "triage.keep", image: "note.text"),
        Option(choice: .delete, title: "triage.delete", image: "trash")
    ]

    var body: some View {
        Group {
            if let idea = model.current {
                content(idea)
            } else {
                finished
            }
        }
        .navigationTitle(Text("organize.triage"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .disabled(!model.canUndo)
                    .accessibilityLabel(Text("triage.undo"))
            }
        }
        .sensoryFeedback(.selection, trigger: model.handledCount)
        .alert(Text("error.save.title"), isPresented: $model.saveFailed) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
        .onDisappear { services.noteModel.reload() }
    }

    private func content(_ idea: TriageIdea) -> some View {
        VStack(spacing: 16) {
            Text("triage.progress \(model.index + 1) \(model.total)")
                .font(.footnote)
                .foregroundStyle(.secondary)
            ScrollView {
                Text(idea.text)
                    .font(.title2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
            .accessibilityElement(children: .combine)
            .modifier(TriageActions(options: options, apply: model.apply))
            if let issue = model.lastIssue {
                Label(issueKey(issue), systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(options) { option in
                    Button { model.apply(option.choice) } label: {
                        Label(option.title, systemImage: option.image)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
        }
        .padding()
    }

    private func issueKey(_ issue: TriageIssue) -> LocalizedStringKey {
        switch issue {
        case .tooLongForTask: return "triage.issue.tooLong"
        case .nothingToBuy: return "triage.issue.nothingToBuy"
        }
    }

    private var finished: some View {
        let isEmpty = model.total == 0
        let title: LocalizedStringKey = isEmpty ? "triage.empty.title" : "triage.done.title"
        let hint: LocalizedStringKey = isEmpty ? "triage.empty.hint" : "triage.done.hint"
        return VStack(spacing: 12) {
            Image(systemName: isEmpty ? "tray" : "checkmark.circle")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title)
                .font(.title3.weight(.medium))
                .multilineTextAlignment(.center)
            Text(hint)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .accessibilityElement(children: .combine)
    }
}

/// The six choices are also actions of the idea itself (VoiceOver rotor).
private struct TriageActions: ViewModifier {
    let options: [TriageView.Option]
    let apply: (TriageChoice) -> Void

    func body(content: Content) -> some View {
        options.reduce(AnyView(content)) { view, option in
            AnyView(view.accessibilityAction(named: Text(option.title)) { apply(option.choice) })
        }
    }
}
