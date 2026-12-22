import Foundation
import SwiftData

/// Progress of a task. Deliberately neutral: there is no "late" state.
public enum TaskState: String, Codable, Sendable, CaseIterable {
    case todo
    case inProgress
    case done
}

/// A thing to do, with an estimated duration and optional steps.
/// Named `TaskItem` to avoid clashing with Swift Concurrency's `Task`.
@Model
public final class TaskItem {
    @Attribute(.unique) public var id: UUID
    public var title: String
    public var estimatedMinutes: Int
    /// Stored as a raw string so fetch predicates stay simple.
    public var stateRaw: String
    public var plannedDate: Date?
    public var createdAt: Date
    public var modifiedAt: Date
    /// Order is not guaranteed by SwiftData: use `orderedSteps`.
    @Relationship(deleteRule: .cascade, inverse: \TaskStep.task)
    public var steps: [TaskStep] = []

    public var state: TaskState {
        get { TaskState(rawValue: stateRaw) ?? .todo }
        set { stateRaw = newValue.rawValue }
    }

    public var orderedSteps: [TaskStep] {
        steps.sorted { $0.position < $1.position }
    }

    public var completedStepCount: Int { steps.filter(\.isDone).count }

    public init(
        id: UUID = UUID(),
        title: String,
        estimatedMinutes: Int = TaskLimits.defaultMinutes,
        state: TaskState = .todo,
        plannedDate: Date? = nil,
        createdAt: Date = Date(),
        modifiedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.estimatedMinutes = estimatedMinutes
        self.stateRaw = state.rawValue
        self.plannedDate = plannedDate
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt ?? createdAt
    }
}

/// One small concrete step of a task.
@Model
public final class TaskStep {
    @Attribute(.unique) public var id: UUID
    public var title: String
    public var position: Int
    public var isDone: Bool
    public var task: TaskItem?

    public init(id: UUID = UUID(), title: String, position: Int, isDone: Bool = false) {
        self.id = id
        self.title = title
        self.position = position
        self.isDone = isDone
    }
}

/// Editable copy of a step, used by forms. `id` is nil for a new step.
public struct StepDraft: Equatable, Sendable {
    public var id: UUID?
    public var title: String
    public var isDone: Bool

    public init(id: UUID? = nil, title: String, isDone: Bool = false) {
        self.id = id
        self.title = title
        self.isDone = isDone
    }
}
