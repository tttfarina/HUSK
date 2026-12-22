import Foundation
import CaptureCore
import ShoppingCore
import TaskCore

/// A proposal of the assistant, as an inert value: a type and parameters, nothing is written until the person
/// approves. The title is a key of the String Catalog plus arguments, so it follows the language of the app.
public struct ActionCard: Identifiable, Equatable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// A new task.
        case createTask
        /// One article on the shopping list.
        case addShoppingItem
        /// Keeps a text as a simple note.
        case createNote
        /// Puts an existing task on a day.
        case planTask
    }

    public let id: UUID
    public var kind: Kind
    /// Task title, article name, note text, or (for `planTask`) the title of the task to move: read only.
    public var title: String
    /// Shopping quantity ("2", "2 kg").
    public var quantity: String?
    /// Duration of a new task, in minutes. Nil = the usual default.
    public var minutes: Int?
    public var day: DayReference?
    /// The task a `planTask` card moves.
    public var taskID: UUID?

    public init(
        id: UUID, kind: Kind, title: String, quantity: String? = nil, minutes: Int? = nil,
        day: DayReference? = nil, taskID: UUID? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.quantity = quantity
        self.minutes = minutes
        self.day = day
        self.taskID = taskID
    }

    /// Key of the String Catalog of the card title; the argument is `titleArgument`.
    public var titleKey: String { "assistant.card.\(kind.rawValue)" }

    /// The text put into the title (`%@`).
    public var titleArgument: String { title }

    /// Key of the String Catalog for the day, when there is one. Weekdays: `assistant.day.weekday.<1...7>`.
    public var dayKey: String? {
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
            return TaskValidation.isSavable(title: title, minutes: minutes ?? TaskLimits.defaultMinutes, steps: [])
        case .addShoppingItem:
            let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
            return !name.isEmpty && name.count <= ShoppingLimits.nameMaxLength
                && (quantity?.count ?? 0) <= ShoppingLimits.quantityMaxLength
        case .createNote:
            return NoteText.isSavable(title)
        case .planTask:
            return taskID != nil && day != nil
        }
    }

    /// The title, the quantity, the duration and the day can be changed before approving; a moved task keeps its title.
    public var canEditTitle: Bool { kind != .planTask }
    public var canEditQuantity: Bool { kind == .addShoppingItem }
    public var canEditMinutes: Bool { kind == .createTask }
    public var canEditDay: Bool { kind == .createTask || kind == .planTask }
}
