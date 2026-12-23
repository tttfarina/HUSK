import SwiftUI
import TaskCore

/// The drawer of tools: everything that is not needed at every moment, in three groups that fold.
struct ToolsSheet: View {
    let services: OrganizerServices
    /// The drawer closes itself first: the caller opens the screen once it is gone.
    let onOpen: (TodoDestination) -> Void
    let onAdded: () -> Void

    @SwiftUI.AppStorage("tools.sort.open") private var isSortOpen = true
    @SwiftUI.AppStorage("tools.routines.open") private var isRoutinesOpen = true
    @State private var minutes: [String: Int] = [:]
    @Environment(\.dismiss) private var dismiss

    private static let captureItems: [TodoDestination] = [.brainDump, .notes]
    private static let sortItems: [TodoDestination] = [.allTasks, .toSort, .shopping, .archives]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DSSpace.l) {
                    ForEach(Self.captureItems) { item in row(item) }
                    Divider().overlay(DSColor.separator)
                    DisclosureGroup(isExpanded: $isSortOpen) {
                        ForEach(Self.sortItems) { item in row(item) }
                    } label: {
                        groupTitle("tools.group.sort")
                    }
                    Divider().overlay(DSColor.separator)
                    DisclosureGroup(isExpanded: $isRoutinesOpen) {
                        ForEach(RoutinePreset.all) { preset in routine(preset) }
                    } label: {
                        groupTitle("tools.group.routines")
                    }
                }
                .tint(DSColor.textSecondary)
                .padding(DSSpace.l)
            }
            .background(DSColor.background.ignoresSafeArea())
            .navigationTitle(Text("tools.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("assistant.close") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func groupTitle(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(DSFont.headline)
            .foregroundStyle(DSColor.textPrimary)
            .frame(minHeight: DSMetrics.minTap)
    }

    private func row(_ item: TodoDestination) -> some View {
        Button {
            onOpen(item)
            dismiss()
        } label: {
            HStack(spacing: DSSpace.m) {
                Image(systemName: item.systemImage)
                    .font(DSFont.icon)
                    .foregroundStyle(DSColor.textSecondary)
                    .frame(minWidth: 28)
                    .accessibilityHidden(true)
                Text(item.titleKey)
                    .font(DSFont.body)
                    .foregroundStyle(DSColor.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: DSSpace.s)
                if item == .toSort, !services.noteModel.notes.isEmpty {
                    Text("\(services.noteModel.notes.count)")
                        .font(DSFont.footnote.monospacedDigit())
                        .foregroundStyle(DSColor.textSecondary)
                }
            }
            .frame(minHeight: DSMetrics.minTap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func routine(_ preset: RoutinePreset) -> some View {
        let value = minutes[preset.id] ?? preset.minutes
        return VStack(alignment: .leading, spacing: DSSpace.s) {
            Text(LocalizedStringKey(preset.titleKey))
                .font(DSFont.body)
                .foregroundStyle(DSColor.textPrimary)
            Text(preset.steps.joined(separator: " · "))
                .font(DSFont.footnote)
                .foregroundStyle(DSColor.textSecondary)
            Stepper(value: Binding(get: { value }, set: { minutes[preset.id] = $0 }), in: 5...120, step: 5) {
                Text("task.row.minutes \(value)")
                    .font(DSFont.body.monospacedDigit())
                    .foregroundStyle(DSColor.textPrimary)
            }
            SoftButton(title: "tools.routine.add", systemImage: "plus", kind: .secondary) {
                if services.todayModel.create(
                    title: L10n.string(preset.titleKey), minutes: value, plannedDate: Date(),
                    steps: preset.steps.map { StepDraft(title: $0) }) {
                    onAdded()
                    dismiss()
                }
            }
        }
        .padding(.vertical, DSSpace.m)
        .accessibilityElement(children: .contain)
    }
}

/// A ready-made routine: a title, a duration to adjust in one tap and three small steps. Texts are in the catalogue.
struct RoutinePreset: Identifiable {
    let id: String
    let minutes: Int

    var titleKey: String { "routine.\(id)" }
    var steps: [String] { (1...3).map { L10n.string("routine.\(id).\($0)") } }

    static let all = [
        RoutinePreset(id: "morning", minutes: 20),
        RoutinePreset(id: "kitchen", minutes: 15),
        RoutinePreset(id: "evening", minutes: 15)
    ]
}
