import SwiftUI
import TaskCore

/// Create (task == nil) or edit a task, with its steps typed by hand.
struct TaskEditSheet: View {
    let model: TodayViewModel
    let task: TaskItem?

    /// Local copy of a step for editing; `localID` only serves the list.
    private struct StepField: Identifiable {
        let localID = UUID()
        var id: UUID { localID }
        var stepID: UUID?
        var title: String
        var isDone: Bool
    }

    @State private var title: String
    @State private var minutes: Int
    @State private var hasDate: Bool
    @State private var date: Date
    @State private var steps: [StepField]
    @FocusState private var titleFocused: Bool
    @Environment(\.dismiss) private var dismiss

    private static let quickMinutes = [5, 15, 30, 60]

    /// `newTaskDate` is the day proposed for a new task.
    init(model: TodayViewModel, task: TaskItem?, newTaskDate: Date = Date()) {
        self.model = model
        self.task = task
        _title = State(initialValue: task?.title ?? "")
        _minutes = State(initialValue: task?.estimatedMinutes ?? TaskLimits.defaultMinutes)
        // New task: planned by default. Existing task: keep its own choice.
        _hasDate = State(initialValue: task == nil ? true : task?.plannedDate != nil)
        _date = State(initialValue: task?.plannedDate ?? newTaskDate)
        _steps = State(initialValue: (task?.orderedSteps ?? []).map {
            StepField(stepID: $0.id, title: $0.title, isDone: $0.isDone)
        })
    }

    private var drafts: [StepDraft] {
        steps.map { StepDraft(id: $0.stepID, title: $0.title, isDone: $0.isDone) }
    }

    private var isSavable: Bool {
        TaskValidation.isSavable(title: title, minutes: minutes, steps: drafts)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("task.form.title.placeholder", text: $title, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($titleFocused)
                    if TaskValidation.normalizedTitle(title).count > TaskLimits.titleMaxLength {
                        hint("task.form.titleTooLong")
                    }
                }
                durationSection
                dateSection
                stepsSection
            }
            .dsScreenBackground()
            .navigationTitle(Text(task == nil ? "task.form.new.title" : "task.form.edit.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("task.form.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("task.form.save", action: save).disabled(!isSavable)
                }
            }
            .task { if task == nil { titleFocused = true } }
        }
    }

    private var durationSection: some View {
        Section(header: Text("task.form.duration")) {
            HStack {
                ForEach(Self.quickMinutes, id: \.self) { value in
                    Button { minutes = value } label: {
                        Text("task.form.duration.value \(value)")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(minutes == value ? DSColor.accent : Color.secondary)
                }
            }
            Stepper(value: $minutes, in: TaskLimits.validMinutes, step: 5) {
                Text("task.form.duration.value \(minutes)")
            }
        }
    }

    private var dateSection: some View {
        Section {
            Toggle("task.form.date", isOn: $hasDate)
            if hasDate {
                DatePicker("task.form.date", selection: $date, displayedComponents: .date)
            }
        }
    }

    private var stepsSection: some View {
        Section(header: HStack {
            Text("task.form.steps")
            Spacer()
            if steps.count > 1 { EditButton().textCase(nil) }
        }) {
            ForEach($steps) { $step in
                HStack {
                    Image(systemName: step.isDone ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(step.isDone ? DSColor.accent : Color.secondary)
                        .onTapGesture { step.isDone.toggle() }
                        .accessibilityHidden(true)
                    TextField("task.form.step.placeholder", text: $step.title, axis: .vertical)
                }
                .accessibilityElement(children: .contain)
            }
            .onDelete { steps.remove(atOffsets: $0) }
            .onMove { steps.move(fromOffsets: $0, toOffset: $1) }

            if steps.count < TaskLimits.maxSteps {
                Button {
                    steps.append(StepField(stepID: nil, title: "", isDone: false))
                } label: {
                    Label("task.form.step.add", systemImage: "plus.circle")
                }
            } else {
                hint("task.form.tooManySteps")
            }
            if steps.contains(where: { $0.title.trimmingCharacters(in: .whitespacesAndNewlines).count > TaskLimits.stepTitleMaxLength }) {
                hint("task.form.stepTooLong")
            }
        }
    }

    private func hint(_ key: LocalizedStringKey) -> some View {
        Label(key, systemImage: "text.badge.minus")
            .font(.callout)
            .foregroundStyle(.secondary)
    }

    private func save() {
        let plannedDate = hasDate ? date : nil
        let saved: Bool
        if let task {
            saved = model.update(task, title: title, minutes: minutes, plannedDate: plannedDate, steps: drafts)
        } else {
            saved = model.create(title: title, minutes: minutes, plannedDate: plannedDate, steps: drafts)
        }
        if saved { dismiss() }
    }
}
