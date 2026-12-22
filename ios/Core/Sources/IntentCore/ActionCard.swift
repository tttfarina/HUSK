import Foundation
import CaptureCore
import ShoppingCore
import TaskCore

/// A proposal of the assistant, as an inert value: a type and parameters, nothing is written until the person
/// approves. The title is a key of the String Catalog plus arguments, so it follows the language of the app.
public struct ActionCard: Identifiable, Equatable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// A new task (optionally with steps, an exact day and a start time).
        case createTask
        /// One article on the shopping list.
        case addShoppingItem
        /// Keeps a text as a simple note.
        case createNote
        /// Puts an existing task on a day (and, if asked, at a time).
        case planTask
        /// Adds steps to an existing task.
        case addSteps
    }

    public let id: UUID
    public var kind: Kind
    /// Task title, article name, note text, or (for `planTask` / `addSteps`) the title of the task concerned: read only.
    public var title: String
    /// Shopping quantity ("2", "2 kg").
    public var quantity: String?
    /// Duration of a new task, in minutes. Nil = the usual default (for `planTask`: nil = keep the task's duration).
    public var minutes: Int?
    /// A day named relatively ("tomorrow"). Setting it replaces an exact day.
    public var day: DayReference? {
        didSet { if day != nil { exactDay = nil } }
    }
    /// A precise day (start of the day in the calendar of the app), for plans with dated milestones. Wins over `day`.
    public var exactDay: Date?
    /// Start time as minutes since local midnight: the task becomes a block of the day planner.
    public var startMinute: Int?
    /// Titles of the steps of a new task, or the steps to add (`addSteps`).
    public var steps: [String]
    /// A short sentence shown under the title (the reason of a move).
    public var note: String?
    /// The task a `planTask` / `addSteps` card concerns.
    public var taskID: UUID?

    public init(
        id: UUID, kind: Kind, title: String, quantity: String? = nil, minutes: Int? = nil,
        day: DayReference? = nil, taskID: UUID? = nil, exactDay: Date? = nil, startMinute: Int? = nil,
        steps: [String] = [], note: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.quantity = quantity
        self.minutes = minutes
        self.day = day
        self.taskID = taskID
        self.exactDay = day == nil ? exactDay : nil
        self.startMinute = startMinute
        self.steps = steps
        self.note = note
    }

    /// Key of the String Catalog of the card title; the argument is `titleArgument`.
    public var titleKey: String { "assistant.card.\(kind.rawValue)" }

    /// The text put into the title (`%@`).
    public var titleArgument: String { title }

    /// Key of the String Catalog for the day, when there is one. Weekdays: `assistant.day.weekday.<1...7>`.
    /// Nil for an exact day (the screen formats the date itself).
    public var dayKey: String? {
        guard exactDay == nil else { return nil }
        switch day {
        case .none: return nil
        case .today: return "assistant.day.today"
        case .tomorrow: return "assistant.day.tomorrow"
        case .dayAfterTomorrow: return "assistant.day.dayAfterTomorrow"
        case .weekday(let n): return "assistant.day.weekday.\(n)"
        }
    }

    /// False while a required text is missing (the card cannot be approved yet).
    public var isComplete: Bool {
        switch kind {
        case .createTask:
            return TaskValidation.isSavable(
                title: title, minutes: minutes ?? TaskLimits.defaultMinutes, steps: stepDrafts)
                && (startMinute.map { (0..<1440).contains($0) } ?? true)
        case .addShoppingItem:
            let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
            return !name.isEmpty && name.count <= ShoppingLimits.nameMaxLength
                && (quantity?.count ?? 0) <= ShoppingLimits.quantityMaxLength
        case .createNote:
            return NoteText.isSavable(title)
        case .planTask:
            return taskID != nil && (day != nil || exactDay != nil)
                && (minutes.map(TaskValidation.isValidDuration) ?? true)
                && (startMinute.map { (0..<1440).contains($0) } ?? true)
        case .addSteps:
            return taskID != nil && !stepDrafts.isEmpty && (try? TaskValidation.validatedSteps(stepDrafts)) != nil
        }
    }

    /// The steps as drafts for the task store.
    public var stepDrafts: [StepDraft] { steps.map { StepDraft(title: $0) } }

    /// The title, the quantity, the duration and the day can be changed before approving; a moved task keeps its title.
    public var canEditTitle: Bool { kind != .planTask && kind != .addSteps }
    public var canEditQuantity: Bool { kind == .addShoppingItem }
    public var canEditMinutes: Bool { kind == .createTask }
    public var canEditDay: Bool { kind == .createTask || kind == .planTask }
}
