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
    // Day planner fields. All optional so existing stores migrate without any change (lightweight migration).
    /// Start time as minutes since local midnight (wall clock, so "08:00" stays "08:00" across a DST change).
    /// A task is a block of the day planner when both `plannedDate` and this are set.
    public var startMinuteOfDay: Int?
    /// Raw value of the block icon (a closed list owned by PlannerCore). Nil = default.
    public var blockIconRaw: String?
    /// Raw value of the block colour (a closed list owned by PlannerCore). Nil = default.
    public var blockColorRaw: String?
    /// "To replan": the person chose "not today". Nil is read as false.
    public var needsReplanningFlag: Bool?
    // Organisation fields (domain, priority square). Optional for the same reason: nil = not set.
    /// Raw value of `TaskDomain`. Nil is read as `.other`.
    public var domainRaw: String?
    /// Raw value of `PriorityQuadrant`. Nil is read as `.unclassified`.
    public var quadrantRaw: String?
    /// Raw value of `HouseRoom`, housework only. Nil = no room.
    public var roomRaw: String?
    /// Manual position inside the quadrant. Nil = not moved by hand (order of creation).
    public var manualOrder: Int?
    // Plan fields (PlanCore). Optional so existing stores migrate without any change (lightweight migration).
    /// Plan this task was created by (nil = an ordinary task). Lets "Delete this plan" find it again.
    public var planID: UUID?
    /// Stable key of the plan occurrence this task stands for (nil = not from a plan).
    public var planOccurrenceKey: String?
    // Adaptation field (AdaptationCore). Optional so existing stores migrate without any change (lightweight migration).
    /// Day by which the task must be done. Nil = no deadline. A deadline today (or before) makes the task a commitment.
    public var dueDate: Date?
    // Calendar fields. Optional so existing stores migrate without any change (lightweight migration).
    /// Drawing chosen by hand (key of the drawing set). Nil = guessed from the title.
    public var drawingRaw: String?
    /// Series this task is an occurrence of (see `RepeatSeries`). Nil = a task that happens once.
    public var seriesID: UUID?
    /// List made by the person this task is written in (see `UserList`). Nil = the list of its domain.
    public var listID: UUID?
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

    public var needsReplanning: Bool { needsReplanningFlag ?? false }

    public var domain: TaskDomain {
        get { domainRaw.flatMap(TaskDomain.init(rawValue:)) ?? .other }
        set { domainRaw = newValue.rawValue }
    }

    public var quadrant: PriorityQuadrant {
        get { quadrantRaw.flatMap(PriorityQuadrant.init(rawValue:)) ?? .unclassified }
        set { quadrantRaw = newValue == .unclassified ? nil : newValue.rawValue }
    }

    public var room: HouseRoom? {
        get { roomRaw.flatMap(HouseRoom.init(rawValue:)) }
        set { roomRaw = newValue?.rawValue }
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
        self.startMinuteOfDay = nil
        self.blockIconRaw = nil
        self.blockColorRaw = nil
        self.needsReplanningFlag = nil
        self.domainRaw = nil
        self.quadrantRaw = nil
        self.roomRaw = nil
        self.manualOrder = nil
        self.planID = nil
        self.planOccurrenceKey = nil
        self.dueDate = nil
        self.drawingRaw = nil
        self.seriesID = nil
        self.listID = nil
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
