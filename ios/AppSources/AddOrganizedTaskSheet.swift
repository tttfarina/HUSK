import SwiftUI
import TaskCore
import PrioritizationCore

/// Quick add of a task with its domain and, if wanted, its box. Duration and steps can be
/// edited afterwards from the list.
struct AddOrganizedTaskSheet: View {
    let model: DomainListViewModel
    @State private var title = ""
    @State private var domain: TaskDomain
    @State private var quadrant: PriorityQuadrant = .unclassified
    @State private var room: HouseRoom?
    @FocusState private var titleFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(model: DomainListViewModel, initialDomain: TaskDomain) {
        self.model = model
        _domain = State(initialValue: initialDomain)
    }

    private var isSavable: Bool { (try? TaskValidation.validatedTitle(title)) != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("task.form.title.placeholder", text: $title, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($titleFocused)
                    if TaskValidation.normalizedTitle(title).count > TaskLimits.titleMaxLength
                        || model.lastError == .titleTooLong {
                        Label("task.form.titleTooLong", systemImage: "text.badge.minus")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Picker("task.domain", selection: $domain) {
                        ForEach(TaskDomain.allCases) { value in
                            Label(value.titleKey, systemImage: value.systemImage).tag(value)
                        }
                    }
                    if domain == .housework {
                        Picker("task.room", selection: $room) {
                            Text("room.none").tag(HouseRoom?.none)
                            ForEach(HouseRoom.allCases) { value in
                                Label(value.titleKey, systemImage: value.systemImage).tag(HouseRoom?.some(value))
                            }
                        }
                    }
                    Picker("task.quadrant", selection: $quadrant) {
                        ForEach(PriorityQuadrant.allCases) { value in
                            Label(value.titleKey, systemImage: value.systemImage).tag(value)
                        }
                    }
                }
            }
            .dsScreenBackground()
            .navigationTitle(Text("task.form.new.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("task.form.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("task.form.save") {
                        if model.create(title: title, domain: domain, quadrant: quadrant, room: room) { dismiss() }
                    }
                    .disabled(!isSavable)
                }
            }
            .task { titleFocused = true }
        }
    }
}
