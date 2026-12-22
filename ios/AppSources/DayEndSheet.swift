import SwiftUI
import AdaptationCore
import TaskCore

/// End of the day: what is still planned and not done, one calm question per task. Nothing here counts or judges:
/// only a choice per task (tomorrow, another day, split, edit, delete, leave as it is). The person decides everything.
struct DayEndSheet: View {
    let review: DayEndReview
    let adaptation: AdaptationServices
    let todayModel: TodayViewModel
    /// Bedtime from the profile (minutes since midnight), if any: it sets the end of the day.
    let bedtimeMinute: Int?
    let onChanged: () -> Void

    @State private var editing: TaskItem?
    @State private var picking: TaskItem?
    @State private var deleting: TaskItem?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if review.pending.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "moon.stars")
                                .font(.system(size: 44))
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            Text("dayend.done").font(.title3.weight(.medium)).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                    } else if review.layout == .grouped {
                        Text(adaptation.text(AdaptationMessage.dayEndGroup))
                        VStack(spacing: 10) {
                            ForEach(review.pending) { task in taskCard(task, showsQuestion: false) }
                        }
                    } else {
                        ForEach(review.pending) { task in taskCard(task, showsQuestion: true) }
                    }
                    if review.canUndo {
                        Button { review.undoLastPostpone(); onChanged() } label: {
                            Label("dayend.undo", systemImage: "arrow.uturn.backward").frame(minHeight: 44)
                        }
                    }
                }
                .padding()
            }
            .navigationTitle(Text("dayend.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Text(LocalizedStringKey(review.pending.isEmpty ? "assistant.close" : "dayend.later"))
                    }
                }
            }
            .sheet(item: $editing, onDismiss: refreshAfterEdit) { task in
                TaskEditSheet(model: todayModel, task: task)
            }
            .sheet(item: $picking) { task in
                DayPickerSheet(minimumDay: review.tomorrow()) { day in
                    review.postpone(task, to: day)
                    onChanged()
                }
            }
            .confirmationDialog(Text("dayend.delete.title"), isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible
            ) {
                Button("dayend.delete", role: .destructive) {
                    if let task = deleting { review.delete(task); onChanged() }
                    deleting = nil
                }
                Button("task.form.cancel", role: .cancel) { deleting = nil }
            }
        }
    }

    private func refreshAfterEdit() {
        review.refresh(bedtimeMinute: bedtimeMinute)
        onChanged()
    }

    // MARK: One task

    private func taskCard(_ task: TaskItem, showsQuestion: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsQuestion {
                Text(adaptation.text(AdaptationMessage.dayEndTask, ["title": task.title])).font(.body.weight(.medium))
            } else {
                Text(task.title).font(.body.weight(.medium))
            }
            HStack(spacing: 10) {
                Button {
                    review.postpone(task, to: review.tomorrow())
                    onChanged()
                } label: {
                    Text("dayend.tomorrow").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)

                Menu {
                    Button { picking = task } label: { Label("dayend.pick", systemImage: "calendar") }
                    Button { editing = task } label: { Label("dayend.split", systemImage: "list.bullet") }
                    Button { editing = task } label: { Label("dayend.edit", systemImage: "pencil") }
                    Button { review.leaveAsIs(task) } label: { Label("dayend.leave", systemImage: "checkmark") }
                    Button(role: .destructive) { deleting = task } label: { Label("dayend.delete", systemImage: "trash") }
                } label: {
                    Text("dayend.other").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
    }
}

/// Picks the day a task is moved to (from tomorrow on).
private struct DayPickerSheet: View {
    let minimumDay: Date
    let onPick: (Date) -> Void

    @State private var day: Date
    @Environment(\.dismiss) private var dismiss

    init(minimumDay: Date, onPick: @escaping (Date) -> Void) {
        self.minimumDay = minimumDay
        self.onPick = onPick
        _day = State(initialValue: minimumDay)
    }

    var body: some View {
        NavigationStack {
            DatePicker(selection: $day, in: minimumDay..., displayedComponents: .date) {
                Text("dayend.pick")
            }
            .datePickerStyle(.graphical)
            .padding()
            .navigationTitle(Text("dayend.pick"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("task.form.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("dayend.postpone") {
                        onPick(day)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.large])
    }
}
