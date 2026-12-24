import SwiftUI
import TaskCore

/// A routine is a thread: the longer a step, the longer its stretch.
struct RoutinesView: View {
    let model: ListsModel
    let onStart: (String, Int) -> Void

    @State private var opened: Set<UUID> = []
    @State private var edited: RoutineThread?

    var body: some View {
        VStack(alignment: .leading, spacing: DSSpace.l) {
            if model.routines.isEmpty {
                Text("routines.empty").font(DSFont.subheadline).foregroundStyle(DSColor.textSecondary).frame(minHeight: 60)
            }
            ForEach(model.routines) { routine in thread(routine) }
        }
        .animation(DSMotion.settle, value: opened)
        .animation(DSMotion.calm, value: model.routines)
        .sheet(item: $edited) { routine in RoutineEditor(model: model, id: routine.id) }
    }

    private func thread(_ routine: RoutineThread) -> some View {
        let isOpen = opened.contains(routine.id)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: DSSpace.s) {
                Button { flip(routine.id) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Text(verbatim: routine.name).font(.system(.title3))
                        Text(verbatim: routine.when).font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(Text(isOpen ? "cal.unfolded" : "cal.folded"))
                if !routine.steps.isEmpty {
                    Button { start(routine) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill").font(.caption).foregroundStyle(DSColor.flameDeep)
                            Text(verbatim: PlannerFormat.minutes(routine.minutes)).font(DSFont.subheadline)
                        }
                        .frame(minHeight: DSMetrics.minTap)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("routines.start \(routine.name)"))
                }
            }
            .contextMenu {
                Button("routines.edit", systemImage: "pencil") { edited = routine }
                if !routine.steps.isEmpty {
                    Button("routines.startShort", systemImage: "play") { start(routine) }
                    Button("lists.toMyDay", systemImage: "calendar") {
                        model.addListToToday(
                            minutes: routine.minutes, title: String(localized: "routines.task \(routine.name)"))
                    }
                    Button("routines.reset", systemImage: "arrow.counterclockwise") {
                        model.editRoutine(routine.id) { $0.reset() }
                    }
                }
                Button("cal.delete", systemImage: "trash", role: .destructive) { model.deleteRoutine(routine) }
            }
            if isOpen { steps(routine) } else if !routine.steps.isEmpty { bar(routine) }
        }
    }

    private func flip(_ id: UUID) {
        if opened.contains(id) { opened.remove(id) } else { opened.insert(id) }
    }

    private func start(_ routine: RoutineThread) {
        onStart(String(localized: "routines.task \(routine.name)"), routine.minutes)
    }

    /// Folded: one bar whose parts are as long as the steps.
    private func bar(_ routine: RoutineThread) -> some View {
        let total = CGFloat(max(routine.minutes, 1))
        let gaps = CGFloat(routine.steps.count - 1) * 3
        return GeometryReader { space in
            HStack(spacing: 3) {
                ForEach(routine.steps) { step in
                    Capsule()
                        .fill(DSColor.flame.opacity(routine.done.contains(step.id) ? 1 : 0.26))
                        .frame(width: max(2, (space.size.width - gaps) * CGFloat(step.minutes) / total))
                }
            }
        }
        .frame(height: 6)
        .padding(.vertical, DSSpace.s)
        .contentShape(Rectangle())
        .onTapGesture { flip(routine.id) }
        .accessibilityHidden(true)
    }

    private func steps(_ routine: RoutineThread) -> some View {
        let current = routine.steps.first { !routine.done.contains($0.id) }?.id
        return VStack(spacing: 0) {
            ForEach(routine.steps) { step in
                stepRow(step, isDone: routine.done.contains(step.id), isCurrent: step.id == current,
                        isLast: step.id == routine.steps.last?.id) { model.toggle(step, of: routine.id) }
            }
            WritingLine(placeholder: "routines.addStep") { model.addStep($0, to: routine.id) }
        }
    }

    private func stepRow(
        _ step: RoutineStep, isDone: Bool, isCurrent: Bool, isLast: Bool, onToggle: @escaping () -> Void
    ) -> some View {
        Button(action: onToggle) {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    Circle().fill(isDone ? DSColor.flame : DSColor.sheet)
                    Circle().strokeBorder(
                        isDone || isCurrent ? DSColor.flame : DSColor.control, lineWidth: isCurrent ? 6 : 1.5)
                    if isDone { Drawing("ok", .line, size: 13).foregroundStyle(DSColor.onFlame) }
                }
                .frame(width: 22, height: 22)
                Text(verbatim: step.title).font(DSFont.body).multilineTextAlignment(.leading)
                    .foregroundStyle(isDone ? DSColor.textSecondary : DSColor.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: PlannerFormat.minutes(step.minutes))
                    .font(DSFont.footnote).foregroundStyle(DSColor.textSecondary)
            }
            .frame(minHeight: 42 + CGFloat(min(step.minutes, 90)) * 1.7, alignment: .top)
            .background(alignment: .leading) {
                if !isLast {
                    Rectangle().fill(isDone ? DSColor.flame : DSColor.separator).frame(width: 4).padding(.leading, 9)
                        .padding(.top, 11).padding(.bottom, -11)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isDone ? .isSelected : [])
        .sensoryFeedback(.success, trigger: isDone) { _, done in done }
    }
}

/// Name, days and steps of a routine.
private struct RoutineEditor: View {
    let model: ListsModel
    let id: UUID
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss

    private var routine: RoutineThread? { model.routines.first { $0.id == id } }

    var body: some View {
        NavigationStack {
            List {
                if let routine {
                    Section {
                        TextField(text: $name) { Text("cal.name") }.font(DSFont.title2)
                        WeekdayPicker(selection: routine.weekdays) { day in
                            model.editRoutine(id) { routine in
                                var days = routine.weekdays
                                if days.contains(day) { days.remove(day) } else { days.insert(day) }
                                if !days.isEmpty { routine.weekdays = days }
                            }
                        }
                    }
                    Section {
                        ForEach(routine.steps) { step in stepRow(step) }
                            .onDelete { offsets in model.editRoutine(id) { $0.steps.remove(atOffsets: offsets) } }
                            .onMove { from, to in model.editRoutine(id) { $0.steps.move(fromOffsets: from, toOffset: to) } }
                        WritingLine(placeholder: "routines.addStep") { model.addStep($0, to: id) }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle(Text("routines.edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("lists.save") { dismiss() } }
                ToolbarItem(placement: .topBarLeading) { EditButton() }
            }
        }
        .onAppear { name = routine?.name ?? "" }
        .onDisappear {
            let new = name.trimmingCharacters(in: .whitespaces)
            if !new.isEmpty, new != routine?.name { model.editRoutine(id) { $0.name = new } }
        }
    }

    private func stepRow(_ step: RoutineStep) -> some View {
        Stepper(value: Binding(
            get: { step.minutes },
            set: { minutes in
                model.editRoutine(id) { routine in
                    var steps = routine.steps
                    if let index = steps.firstIndex(where: { $0.id == step.id }) { steps[index].minutes = minutes }
                    routine.steps = steps
                }
            }), in: 1...180, step: step.minutes < 5 ? 1 : 5) {
            HStack {
                Text(verbatim: step.title)
                Spacer()
                Text(verbatim: PlannerFormat.minutes(step.minutes)).foregroundStyle(DSColor.textSecondary)
            }
        }
    }
}
