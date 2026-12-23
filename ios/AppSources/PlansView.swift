import SwiftUI
import PlanCore
import ProfileCore
import CompletionCore

/// "My plans": active and paused plans, with pause / resume / delete, and a way to start a new one.
struct PlansView: View {
    let plan: PlanServices
    let profile: Profile?
    /// Called after any change so Today and the planner reload.
    let onChange: () -> Void

    @State private var plans: [PlanRecord] = []
    @State private var showsNew = false
    @State private var pendingDelete: PlanRecord?
    @State private var failed = false
    @State private var justCreated = false

    var body: some View {
        Group {
            if plans.isEmpty {
                emptyState
            } else {
                List {
                    if justCreated {
                        Label("plan.created", systemImage: "checkmark.circle")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(plans, id: \.id) { record in
                        row(record)
                    }
                }
                .dsScreenBackground()
            }
        }
        .navigationTitle(Text("plans.title"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showsNew = true } label: {
                    Label("plans.new", systemImage: "plus")
                }
            }
        }
        .onAppear(perform: reload)
        .sheet(isPresented: $showsNew) {
            NewPlanSheet(plan: plan, profile: profile) { created in
                showsNew = false
                justCreated = created
                reload()
                onChange()
            }
        }
        .confirmationDialog(
            Text("plans.delete.confirm.title"),
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("plans.delete", role: .destructive) {
                if let record = pendingDelete { delete(record) }
                pendingDelete = nil
            }
            Button("note.edit.cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("plans.delete.confirm.message")
        }
        .alert(Text("error.save.title"), isPresented: $failed) {
            Button("error.ok", role: .cancel) {}
        } message: {
            Text("error.save.message")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "list.bullet.rectangle")
                .font(.system(size: 52))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("plans.empty.title").font(.title3.bold()).multilineTextAlignment(.center)
            Text("plans.empty.hint").foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { showsNew = true } label: {
                Text("plans.new").frame(minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(32)
    }

    private func row(_ record: PlanRecord) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(record.goalText).font(.headline)
                if let start = record.startDay, let end = record.endDay {
                    Text("plans.range \(format(start)) \(format(end))")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if record.state == .paused {
                    Label("plans.state.paused", systemImage: "pause.circle")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Menu {
                if record.state == .paused {
                    Button { resume(record) } label: { Label("plans.resume", systemImage: "play") }
                } else {
                    Button { pause(record) } label: { Label("plans.pause", systemImage: "pause") }
                }
                Button(role: .destructive) { pendingDelete = record } label: {
                    Label("plans.delete", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(Text("plan.item.actions"))
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { pendingDelete = record } label: {
                Label("plans.delete", systemImage: "trash")
            }
        }
    }

    private func format(_ day: CalendarDay) -> String {
        day.startOfDay(calendar: .current).formatted(.dateTime.day().month(.abbreviated))
    }

    // MARK: Actions

    private func reload() {
        plans = (try? plan.planStore.plans()) ?? []
    }

    private func pause(_ record: PlanRecord) { run { try plan.planStore.pause(record) } }

    private func resume(_ record: PlanRecord) { run { _ = try plan.planStore.resume(record) } }

    private func delete(_ record: PlanRecord) { run { _ = try plan.planStore.removePlan(record) } }

    private func run(_ action: () throws -> Void) {
        do {
            try action()
            justCreated = false
            reload()
            onChange()
        } catch {
            failed = true
        }
    }
}

/// Asks for the goal in one line (with endings of the sentence proposed as it is typed), then runs the same journey
/// as the welcome.
private struct NewPlanSheet: View {
    let plan: PlanServices
    let profile: Profile?
    let onDone: (Bool) -> Void

    @State private var goal = ""
    @State private var model: PlanJourneyModel?
    /// Nil when the banks could not be read: the field is then a plain text field.
    @State private var assistant: CompletionAssistant?
    @FocusState private var focused: Bool

    init(plan: PlanServices, profile: Profile?, onDone: @escaping (Bool) -> Void) {
        self.plan = plan
        self.profile = profile
        self.onDone = onDone
        _assistant = State(initialValue: CompletionServices.makeAssistant(profile: profile))
    }

    var body: some View {
        NavigationStack {
            if let model {
                PlanJourneyView(model: model, storageKey: "plan.journey.new", onLeave: { self.model = nil }) { outcome in
                    if case .created = outcome { onDone(true) } else { onDone(false) }
                }
            } else {
                Form {
                    Section {
                        Text("welcome.goal.prefix").font(.headline)
                        TextField("welcome.goal.placeholder", text: $goal, axis: .vertical)
                            .focused($focused)
                            .submitLabel(.go)
                            .onSubmit(start)
                            .onChange(of: goal) { _, text in assistant?.textChanged(text) }
                    }
                    if let assistant, assistant.panel != .none {
                        Section {
                            CompletionPanelView(assistant: assistant) { text in goal = text }
                        }
                        .listRowBackground(Color.clear)
                    }
                    Section {
                        Button(action: start) {
                            Text("plans.goal.go").frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .disabled(trimmed.isEmpty)
                    }
                }
                .dsScreenBackground()
                .navigationTitle(Text("plans.new"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("note.edit.cancel") { onDone(false) }
                    }
                }
                .onAppear { focused = true }
            }
        }
    }

    private var trimmed: String {
        goal.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private func start() {
        guard !trimmed.isEmpty else { return }
        // While the closed questions are open, "Continue" keeps the best proposition found so far.
        if let text = assistant?.continueWithProvisional() { goal = text }
        let text = goal.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        model = plan.makeJourney(goal: text, suggestionID: nil, profile: profile, familyID: assistant?.planFamilyID)
    }
}
