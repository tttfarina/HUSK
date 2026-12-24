import Foundation
import Observation
import TaskCore

/// "Quick sort": one unsorted task at a time, one tap per box. No UI code here.
@MainActor
@Observable
public final class QuickClassifyViewModel {
    public private(set) var queue: [TaskItem]
    public private(set) var index = 0
    /// Set when a disk operation failed; the view shows a calm message.
    public var saveFailed = false

    private struct Step {
        let task: TaskItem
        let classified: Bool
    }
    @ObservationIgnored private var history: [Step] = []
    private let store: TaskStore

    /// Takes a snapshot of the unsorted tasks (oldest first) of a domain (nil = all).
    public init(store: TaskStore, domain: TaskDomain? = nil) {
        self.store = store
        let all = (try? store.allTasks().withoutRepeats) ?? []
        self.queue = Prioritizer.toClassify(all, domain: domain)
    }

    public var current: TaskItem? { queue.indices.contains(index) ? queue[index] : nil }
    public var isFinished: Bool { current == nil }
    public var total: Int { queue.count }
    public var classifiedCount: Int { history.filter(\.classified).count }
    public var canUndo: Bool { !history.isEmpty }

    /// Puts the current task in a box, then shows the next one.
    public func classify(_ quadrant: PriorityQuadrant) {
        guard let task = current, quadrant.isClassified else { return }
        do {
            try store.setQuadrant(task, quadrant)
            history.append(Step(task: task, classified: true))
            index += 1
        } catch {
            saveFailed = true
        }
    }

    /// "Not now": leaves the task unsorted and shows the next one.
    public func skip() {
        guard let task = current else { return }
        history.append(Step(task: task, classified: false))
        index += 1
    }

    /// Undoes the last gesture and shows that task again.
    public func undo() {
        guard let step = history.last else { return }
        do {
            if step.classified { try store.setQuadrant(step.task, .unclassified) }
            history.removeLast()
            index -= 1
        } catch {
            saveFailed = true
        }
    }
}
