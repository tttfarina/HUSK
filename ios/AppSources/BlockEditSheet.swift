import SwiftUI
import PlannerCore
import TaskCore

/// Create or edit a block. Start and duration are plain fields: the accessible alternative to dragging.
struct BlockEditSheet: View {
    let model: PlannerViewModel
    let block: PlannerBlock?

    @State private var title: String
    @State private var start: Date
    @State private var duration: Int
    @State private var icon: BlockIcon
    @State private var color: BlockColor
    @FocusState private var titleFocused: Bool
    @Environment(\.dismiss) private var dismiss

    private static let quickMinutes = [15, 30, 45, 60]

    init(model: PlannerViewModel, block: PlannerBlock?, defaultStart: Int) {
        self.model = model
        self.block = block
        _title = State(initialValue: block?.title ?? "")
        _start = State(initialValue: model.date(atMinute: block?.startMinute ?? defaultStart))
        _duration = State(initialValue: block?.durationMinutes ?? PlannerLogic.defaultDuration)
        _icon = State(initialValue: block?.icon ?? .default)
        _color = State(initialValue: block?.color ?? .default)
    }

    private var startMinute: Int { model.minute(of: start) }
    private var endsAfterMidnight: Bool { startMinute + duration > PlannerLogic.minutesPerDay }

    private var isSavable: Bool {
        TaskValidation.isSavable(title: title, minutes: duration, steps: []) && !endsAfterMidnight
    }

    /// Gentle hint only: overlapping is allowed.
    private var overlapsAnother: Bool {
        let candidate = PlannerBlock(title: "", startMinute: startMinute, durationMinutes: max(duration, 1))
        return model.blocks.contains { other in
            other.id != block?.id && !other.isDone && !other.needsReplanning && other.overlaps(candidate)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("task.form.title.placeholder", text: $title, axis: .vertical)
                        .lineLimit(1...3)
                        .focused($titleFocused)
                }
                Section {
                    DatePicker("planner.form.start", selection: $start, displayedComponents: .hourAndMinute)
                    quickDurations
                    Stepper(value: $duration, in: TaskLimits.validMinutes, step: 5) {
                        Text("task.form.duration.value \(duration)")
                    }
                    if endsAfterMidnight {
                        Label("planner.form.pastMidnight", systemImage: "moon")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if overlapsAnother {
                        Label("planner.form.overlap", systemImage: "square.on.square")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Section(header: Text("planner.form.icon")) { iconGrid }
                Section(header: Text("planner.form.color")) { colorGrid }
            }
            .dsScreenBackground()
            .navigationTitle(Text(block == nil ? "planner.form.new" : "planner.form.edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("task.form.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("task.form.save", action: save).disabled(!isSavable)
                }
            }
            .task { if block == nil { titleFocused = true } }
        }
    }

    private var quickDurations: some View {
        HStack {
            ForEach(Self.quickMinutes, id: \.self) { value in
                Button { duration = value } label: {
                    Text("task.form.duration.value \(value)").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(duration == value ? DSColor.accent : Color.secondary)
            }
        }
    }

    private var iconGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 8)], spacing: 8) {
            ForEach(BlockIcon.allCases, id: \.self) { value in
                Button { icon = value } label: {
                    Image(systemName: value.systemName)
                        .font(.title3)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(icon == value ? color.color.opacity(0.25) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(icon == value ? Color.primary : Color.secondary.opacity(0.3), lineWidth: icon == value ? 2 : 1)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(value.label))
                .accessibilityAddTraits(icon == value ? .isSelected : [])
            }
        }
    }

    private var colorGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 8)], spacing: 8) {
            ForEach(BlockColor.allCases, id: \.self) { value in
                Button { color = value } label: {
                    ZStack {
                        Circle().fill(value.color).frame(width: 36, height: 36)
                        if color == value {
                            Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(.white)
                        }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(value.label))
                .accessibilityAddTraits(color == value ? .isSelected : [])
            }
        }
    }

    private func save() {
        let ok: Bool
        if let block {
            ok = model.updateBlock(id: block.id, title: title, startMinute: startMinute, duration: duration, icon: icon, color: color)
        } else {
            ok = model.addBlock(title: title, startMinute: startMinute, duration: duration, icon: icon, color: color)
        }
        if ok { dismiss() }
    }
}

/// Existing tasks that are not on the timeline yet.
struct PlaceableTasksSheet: View {
    let model: PlannerViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if model.placeable.isEmpty {
                    Text("planner.placeable.empty")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                } else {
                    List(model.placeable) { task in
                        Button {
                            model.place(task, at: Date())
                            dismiss()
                        } label: {
                            HStack {
                                Text(task.title).foregroundStyle(.primary)
                                Spacer()
                                Text(PlannerFormat.minutes(task.estimatedMinutes)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle(Text("planner.placeable.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("timer.close") { dismiss() }
                }
            }
        }
    }
}
