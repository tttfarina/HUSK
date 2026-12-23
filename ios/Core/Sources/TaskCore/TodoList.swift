import Foundation

/// The lists of the "Lists" screen, in display order. The raw value remembers the last one opened: never rename it.
public enum TodoList: String, CaseIterable, Identifiable, Sendable {
    case todo, shopping, home, work, mind

    public var id: String { rawValue }

    /// The categories of tasks shown in this list. Empty for the lists that do not hold tasks (articles, ideas).
    public var domains: Set<TaskDomain> {
        switch self {
        case .todo: return [.other, .shopping]
        case .home: return [.housework]
        case .work: return [.work]
        case .shopping, .mind: return []
        }
    }

    /// The category given to a task written in this list. Nil when the list does not hold tasks.
    public var newTaskDomain: TaskDomain? {
        switch self {
        case .todo: return .other
        case .home: return .housework
        case .work: return .work
        case .shopping, .mind: return nil
        }
    }
}

/// Something that can be added to a list in one tap. Written in advance, the same for everyone: it is not AI and it is
/// never presented as such. The words are in the String Catalog, under `titleKey`.
public struct ListIdea: Identifiable, Equatable, Sendable {
    public let list: TodoList
    public let name: String
    /// Nil for an article or an idea.
    public let minutes: Int?

    public var id: String { titleKey }
    public var titleKey: String { "listidea.\(list.rawValue).\(name)" }

    public static let pageSize = 5

    public static func all(for list: TodoList) -> [ListIdea] {
        let entries: [(String, Int?)]
        switch list {
        case .todo:
            entries = [
                ("dishes", 15), ("walk", 20), ("paper", 20), ("appointment", 10), ("water", 5), ("friend", 15),
                ("bag", 10), ("bills", 15)
            ]
        case .shopping:
            entries = ["milk", "pasta", "rice", "eggs", "bread", "fruit", "vegetables", "toothpaste"].map { ($0, nil) }
        case .home:
            entries = [
                ("laundry", 15), ("vacuum", 20), ("sheets", 15), ("plants", 10), ("fridge", 20), ("sink", 10),
                ("bins", 5), ("entrance", 15)
            ]
        case .work:
            entries = [
                ("mails", 20), ("priorities", 10), ("meeting", 30), ("report", 45), ("desk", 10), ("followup", 15),
                ("reading", 25), ("break", 10)
            ]
        case .mind:
            entries = ["call", "question", "worry", "wish", "forget", "decision", "find"].map { ($0, nil) }
        }
        return entries.map { ListIdea(list: list, name: $0.0, minutes: $0.1) }
    }

    /// The ideas to show: those that are not in the list yet, a few at a time. Each `turn` shows the following ones,
    /// then starts again.
    public static func page(of ideas: [ListIdea], turn: Int, size: Int = pageSize) -> [ListIdea] {
        guard size > 0, ideas.count > size else { return ideas }
        let start = (max(turn, 0) * size) % ideas.count
        return (0..<size).map { ideas[(start + $0) % ideas.count] }
    }
}
