import SwiftUI
import TaskCore
import PrioritizationCore

/// One task of a domain list: tick, title, domain and room, and a menu to sort it.
/// Every menu choice is also a VoiceOver action, so nothing depends on dragging or colour.
struct OrganizedTaskRow: View {
    let task: TaskItem
    let model: DomainListViewModel
    let showsDomain: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button { model.toggleDone(task) } label: {
                Image(systemName: "circle")
                    .font(.title2)
                    .foregroundStyle(Color.secondary)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("task.done"))

            VStack(alignment: .leading, spacing: 4) {
                Text(task.title)
                HStack(spacing: 8) {
                    if showsDomain {
                        Label(task.domain.titleKey, systemImage: task.domain.systemImage)
                    }
                    if let room = task.room {
                        Label(room.titleKey, systemImage: room.systemImage)
                    }
                    Label {
                        Text("task.row.minutes \(task.estimatedMinutes)")
                    } icon: {
                        Image(systemName: "clock")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: onEdit)
            .accessibilityElement(children: .combine)
            // VoiceOver hears the domain and the box even when they are not written on the row.
            .accessibilityValue(Text(task.domain.titleKey) + Text(verbatim: ", ") + Text(task.quadrant.titleKey))

            Menu {
                sortMenu
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel(Text("task.sort.menu"))
        }
        .accessibilityAction(named: Text("task.edit"), onEdit)
        .accessibilityAction(named: Text("task.delete"), onDelete)
        .accessibilityAction(named: Text("task.moveUp")) { model.move(task, by: -1) }
        .accessibilityAction(named: Text("task.moveDown")) { model.move(task, by: 1) }
        .modifier(QuadrantActions(task: task, model: model))
    }

    @ViewBuilder
    private var sortMenu: some View {
        Picker(selection: quadrantBinding) {
            ForEach(PriorityQuadrant.allCases) { quadrant in
                Label(quadrant.titleKey, systemImage: quadrant.systemImage).tag(quadrant)
            }
        } label: {
            Text("task.quadrant")
        }
        .pickerStyle(.inline)

        Menu {
            Picker(selection: domainBinding) {
                ForEach(TaskDomain.allCases) { domain in
                    Label(domain.titleKey, systemImage: domain.systemImage).tag(domain)
                }
            } label: {
                Text("task.domain")
            }
            .pickerStyle(.inline)
        } label: {
            Label("task.domain", systemImage: task.domain.systemImage)
        }

        if task.domain == .housework {
            Menu {
                Picker(selection: roomBinding) {
                    Text("room.none").tag(HouseRoom?.none)
                    ForEach(HouseRoom.allCases) { room in
                        Label(room.titleKey, systemImage: room.systemImage).tag(HouseRoom?.some(room))
                    }
                } label: {
                    Text("task.room")
                }
                .pickerStyle(.inline)
            } label: {
                Label("task.room", systemImage: "door.left.hand.open")
            }
        }

        Button(role: .destructive, action: onDelete) {
            Label("task.delete", systemImage: "trash")
        }
    }

    private var quadrantBinding: Binding<PriorityQuadrant> {
        Binding(get: { task.quadrant }, set: { model.classify(task, as: $0) })
    }

    private var domainBinding: Binding<TaskDomain> {
        Binding(get: { task.domain }, set: { model.setDomain(task, $0) })
    }

    private var roomBinding: Binding<HouseRoom?> {
        Binding(get: { task.room }, set: { model.setRoom(task, $0) })
    }
}

/// "Move to <box>" for each of the four boxes, as VoiceOver actions.
private struct QuadrantActions: ViewModifier {
    let task: TaskItem
    let model: DomainListViewModel

    func body(content: Content) -> some View {
        content
            .accessibilityAction(named: Text("quadrant.now")) { model.classify(task, as: .now) }
            .accessibilityAction(named: Text("quadrant.plan")) { model.classify(task, as: .plan) }
            .accessibilityAction(named: Text("quadrant.quick")) { model.classify(task, as: .quick) }
            .accessibilityAction(named: Text("quadrant.later")) { model.classify(task, as: .later) }
    }
}

/// Edit (duration, steps, date) and delete of a task, shared by every list of tasks.
struct TaskEditingModifier: ViewModifier {
    let model: DomainListViewModel
    let todayModel: TodayViewModel
    @Binding var taskBeingEdited: TaskItem?
    @Binding var taskToDelete: TaskItem?

    func body(content: Content) -> some View {
        content
            .sheet(item: $taskBeingEdited, onDismiss: { model.reload() }) { task in
                TaskEditSheet(model: todayModel, task: task)
            }
            .confirmationDialog(
                Text("task.delete.confirm.title"), isPresented: deleteBinding, titleVisibility: .visible
            ) {
                Button("task.delete", role: .destructive) {
                    if let task = taskToDelete { model.delete(task) }
                    taskToDelete = nil
                }
                Button("task.form.cancel", role: .cancel) { taskToDelete = nil }
            } message: {
                Text("task.delete.confirm.message")
            }
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { taskToDelete != nil }, set: { if !$0 { taskToDelete = nil } })
    }
}
