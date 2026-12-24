import Foundation
import SwiftData

/// A copy of every task taken just before a gesture, so that "Annuler" puts everything back: what was moved, pushed,
/// changed, deleted or added.
public struct TaskBackup {
    struct Step { let id: UUID, title: String, position: Int, isDone: Bool }
    struct Row {
        let id: UUID, title: String, minutes: Int, state: String, planned: Date?, created: Date, modified: Date
        let start: Int?, icon: String?, color: String?, replan: Bool?, domain: String?, quadrant: String?, room: String?
        let order: Int?, plan: UUID?, planKey: String?, due: Date?, drawing: String?, series: UUID?, list: UUID?
        let steps: [Step]
    }
    struct Series {
        let id: UUID, title: String, minutes: Int, start: Int?, drawing: String?, color: String?, domain: String?
        let frequency: String, weekdays: [Int], anchor: Date, through: Date
    }
    let rows: [Row]
    let series: [Series]
}

extension TaskStore {
    public func backup() throws -> TaskBackup {
        TaskBackup(
            rows: try allTasks().map { task in
                TaskBackup.Row(
                    id: task.id, title: task.title, minutes: task.estimatedMinutes, state: task.stateRaw,
                    planned: task.plannedDate, created: task.createdAt, modified: task.modifiedAt,
                    start: task.startMinuteOfDay, icon: task.blockIconRaw, color: task.blockColorRaw,
                    replan: task.needsReplanningFlag, domain: task.domainRaw, quadrant: task.quadrantRaw, room: task.roomRaw,
                    order: task.manualOrder, plan: task.planID, planKey: task.planOccurrenceKey, due: task.dueDate,
                    drawing: task.drawingRaw, series: task.seriesID, list: task.listID,
                    steps: task.orderedSteps.map {
                        TaskBackup.Step(id: $0.id, title: $0.title, position: $0.position, isDone: $0.isDone)
                    })
            },
            series: try context.fetch(FetchDescriptor<RepeatSeries>()).map {
                TaskBackup.Series(
                    id: $0.id, title: $0.title, minutes: $0.minutes, start: $0.startMinute, drawing: $0.drawingRaw,
                    color: $0.colorRaw, domain: $0.domainRaw, frequency: $0.frequencyRaw, weekdays: $0.weekdaysRaw,
                    anchor: $0.anchor, through: $0.writtenThrough)
            })
    }

    /// Puts every task back as it was. A task created since is removed, a deleted one comes back.
    public func restore(_ backup: TaskBackup) throws {
        var present: [UUID: TaskItem] = [:]
        for task in try allTasks() { present[task.id] = task }
        for row in backup.rows {
            let task: TaskItem
            if let found = present.removeValue(forKey: row.id) {
                task = found
            } else {
                task = TaskItem(id: row.id, title: row.title, createdAt: row.created)
                context.insert(task)
            }
            task.title = row.title
            task.estimatedMinutes = row.minutes
            task.stateRaw = row.state
            task.plannedDate = row.planned
            task.modifiedAt = row.modified
            task.startMinuteOfDay = row.start
            task.blockIconRaw = row.icon
            task.blockColorRaw = row.color
            task.needsReplanningFlag = row.replan
            task.domainRaw = row.domain
            task.quadrantRaw = row.quadrant
            task.roomRaw = row.room
            task.manualOrder = row.order
            task.planID = row.plan
            task.planOccurrenceKey = row.planKey
            task.dueDate = row.due
            task.drawingRaw = row.drawing
            task.seriesID = row.series
            task.listID = row.list
            restore(row.steps, of: task)
        }
        for added in present.values { context.delete(added) }
        try restore(backup.series)
        try context.save()
    }

    private func restore(_ steps: [TaskBackup.Step], of task: TaskItem) {
        var present: [UUID: TaskStep] = [:]
        for step in task.steps { present[step.id] = step }
        for step in steps {
            if let found = present.removeValue(forKey: step.id) {
                found.title = step.title
                found.position = step.position
                found.isDone = step.isDone
            } else {
                let new = TaskStep(id: step.id, title: step.title, position: step.position, isDone: step.isDone)
                context.insert(new)
                new.task = task
            }
        }
        for added in present.values { context.delete(added) }
    }

    private func restore(_ series: [TaskBackup.Series]) throws {
        var present: [UUID: RepeatSeries] = [:]
        for found in try context.fetch(FetchDescriptor<RepeatSeries>()) { present[found.id] = found }
        for copy in series {
            let target: RepeatSeries
            if let found = present.removeValue(forKey: copy.id) {
                target = found
            } else {
                target = RepeatSeries(
                    id: copy.id, rule: RepeatRule(.weekly), task: TaskItem(title: copy.title), anchor: copy.anchor)
                context.insert(target)
            }
            target.title = copy.title
            target.minutes = copy.minutes
            target.startMinute = copy.start
            target.drawingRaw = copy.drawing
            target.colorRaw = copy.color
            target.domainRaw = copy.domain
            target.frequencyRaw = copy.frequency
            target.weekdaysRaw = copy.weekdays
            target.anchor = copy.anchor
            target.writtenThrough = copy.through
        }
        for added in present.values { context.delete(added) }
    }
}
