import SwiftUI
import TaskCore
import PrioritizationCore

/// Quick sort: one task at a time, four buttons (one per box). The same four choices
/// are also VoiceOver actions of the card.
struct QuickClassifyView: View {
    @State private var model: QuickClassifyViewModel
    @Environment(\.dismiss) private var dismiss

    init(store: TaskStore, domain: TaskDomain?) {
        _model = State(initialValue: QuickClassifyViewModel(store: store, domain: domain))
    }

    var body: some View {
        NavigationStack {
            Group {
                if let task = model.current {
                    content(task)
                } else {
                    finished
                }
            }
            .navigationTitle(Text("quick.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                        .disabled(!model.canUndo)
                        .accessibilityLabel(Text("triage.undo"))
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("capture.done") { dismiss() }
                }
            }
            .sensoryFeedback(.selection, trigger: model.index)
            .alert(Text("error.save.title"), isPresented: $model.saveFailed) {
                Button("error.ok", role: .cancel) {}
            } message: {
                Text("error.save.message")
            }
        }
    }

    private func content(_ task: TaskItem) -> some View {
        VStack(spacing: 16) {
            Text("triage.progress \(model.index + 1) \(model.total)")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(task.title)
                .font(.title2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
                .accessibilityElement(children: .combine)
                .accessibilityAction(named: Text("quadrant.now")) { model.classify(.now) }
                .accessibilityAction(named: Text("quadrant.plan")) { model.classify(.plan) }
                .accessibilityAction(named: Text("quadrant.quick")) { model.classify(.quick) }
                .accessibilityAction(named: Text("quadrant.later")) { model.classify(.later) }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(PriorityQuadrant.classified) { quadrant in
                        Button { model.classify(quadrant) } label: {
                            VStack(spacing: 4) {
                                Image(systemName: quadrant.systemImage)
                                    .font(.title2)
                                    .foregroundStyle(quadrant.tint)
                                Text(quadrant.titleKey).font(.headline)
                                Text(quadrant.hintKey).font(.caption).foregroundStyle(.secondary)
                            }
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: 88)
                        }
                        .buttonStyle(.bordered)
                        .tint(quadrant.tint)
                        .foregroundStyle(.primary)
                    }
                }
            }
            Button("quick.skip") { model.skip() }
                .frame(minHeight: 44)
        }
        .padding()
    }

    private var finished: some View {
        let title: LocalizedStringKey = model.total == 0 ? "quick.empty.title" : "quick.done.title"
        return VStack(spacing: 12) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title)
                .font(.title3.weight(.medium))
                .multilineTextAlignment(.center)
        }
        .padding()
        .accessibilityElement(children: .combine)
    }
}
