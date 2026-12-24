import Foundation
import SwiftData
import TaskCore

/// One tab of the "Lists" screen. The raw value remembers the last one opened.
public enum ListTab: Hashable, Sendable, RawRepresentable {
    case list(TodoList)
    /// A list made by the person.
    case custom(UUID)
    case routines
    case notes

    public init?(rawValue: String) {
        if rawValue == "routines" { self = .routines }
        else if rawValue == "notes" { self = .notes }
        else if let list = TodoList(rawValue: rawValue) { self = .list(list) }
        else if let id = UUID(uuidString: rawValue) { self = .custom(id) }
        else { return nil }
    }

    public var rawValue: String {
        switch self {
        case .list(let list): return list.rawValue
        case .custom(let id): return id.uuidString
        case .routines: return "routines"
        case .notes: return "notes"
        }
    }
}

/// A copy of the lists, routines and tasks taken just before a gesture.
public struct ListBackup {
    struct List { let id: UUID, name: String, builtIn: String?, isHidden: Bool, position: Int, created: Date }
    struct Thread {
        let id: UUID, name: String, weekdays: [Int], steps: Data?, doneDay: Date?, done: [String], position: Int
        let created: Date
    }
    let lists: [List]
    let routines: [Thread]
    let tasks: TaskBackup
}

/// The lists of tasks and the routines. A task planned for today or later lives in the calendar; the others, and those
/// whose day has passed, are in their list.
@MainActor
public final class ListStore {
    public static let nameMaxLength = 40
    public static let maxRoutineSteps = 40

    public let store: TaskStore
    private let context: ModelContext
    private let now: () -> Date
    private let calendar: Calendar

    public init(
        store: TaskStore, context: ModelContext, now: @escaping () -> Date = Date.init, calendar: Calendar = .current
    ) {
        self.store = store
        self.context = context
        self.now = now
        self.calendar = calendar
    }

    // MARK: Lists

    private func settings() throws -> [UserList] {
        try context.fetch(FetchDescriptor<UserList>()).sorted { ($0.position, $0.createdAt) < ($1.position, $1.createdAt) }
    }

    /// The lists shown, in order, with the name the person gave them (nil = the usual name).
    public func tabs() throws -> [(tab: ListTab, name: String?)] {
        let all = try settings()
        var tabs: [(tab: ListTab, name: String?)] = []
        for list in TodoList.allCases {
            let own = all.first { $0.builtInRaw == list.rawValue }
            if own?.isHidden == true { continue }
            tabs.append((.list(list), own.flatMap { $0.name.isEmpty ? nil : $0.name }))
        }
        for list in all where list.builtInRaw == nil && !list.isHidden { tabs.append((.custom(list.id), list.name)) }
        return tabs
    }

    static func cleanName(_ name: String) throws -> String {
        let clean = TaskValidation.collapsingWhitespace(name)
        guard !clean.isEmpty else { throw TaskError.emptyTitle }
        guard clean.count <= nameMaxLength else { throw TaskError.titleTooLong }
        return clean
    }

    @discardableResult
    public func createList(_ name: String) throws -> ListTab {
        let position = (try settings().map(\.position).max() ?? -1) + 1
        let list = UserList(name: try Self.cleanName(name), position: position, createdAt: now())
        context.insert(list)
        try context.save()
        return .custom(list.id)
    }

    public func rename(_ tab: ListTab, _ name: String) throws {
        try own(tab)?.name = try Self.cleanName(name)
        try context.save()
    }

    /// Lists the app cannot do without are never removed.
    public static func canRemove(_ tab: ListTab) -> Bool {
        switch tab {
        case .custom, .list(.home), .list(.work): return true
        default: return false
        }
    }

    /// Removes a list. Nothing is lost: what it held is shown in "To do".
    public func remove(_ tab: ListTab) throws {
        guard Self.canRemove(tab), let list = try own(tab) else { return }
        if list.builtInRaw == nil {
            for task in try store.allTasks() where task.listID == list.id { task.listID = nil }
            context.delete(list)
        } else {
            list.isHidden = true
        }
        try context.save()
    }

    /// The stored settings of a list, created when needed.
    private func own(_ tab: ListTab) throws -> UserList? {
        switch tab {
        case .custom(let id): return try settings().first { $0.id == id }
        case .list(let builtIn):
            if let found = try settings().first(where: { $0.builtInRaw == builtIn.rawValue }) { return found }
            let list = UserList(name: "", builtInRaw: builtIn.rawValue, createdAt: now())
            context.insert(list)
            return list
        case .routines, .notes: return nil
        }
    }

    // MARK: Tasks

    /// Open tasks of a list: the most important first.
    public func open(in tab: ListTab) throws -> [TaskItem] {
        let start = calendar.startOfDay(for: now())
        return try members(of: tab).filter { $0.state != .done && ($0.plannedDate ?? .distantPast) < start }
            .sorted { a, b in
                let (ra, rb) = (Self.rank(a), Self.rank(b))
                return ra != rb ? ra < rb : (a.createdAt, a.id.uuidString) < (b.createdAt, b.id.uuidString)
            }
    }

    /// What was finished, last first. A day of the calendar keeps its own finished tasks.
    public func done(in tab: ListTab, limit: Int = 20) throws -> [TaskItem] {
        let start = calendar.startOfDay(for: now())
        return Array(try members(of: tab).filter { $0.state == .done && ($0.plannedDate ?? .distantPast) < start }
            .sorted { ($0.modifiedAt, $0.id.uuidString) > ($1.modifiedAt, $1.id.uuidString) }.prefix(limit))
    }

    private func members(of tab: ListTab) throws -> [TaskItem] {
        let all = try settings()
        let hidden = Set(all.filter { $0.builtInRaw != nil && $0.isHidden }.compactMap(\.builtInRaw))
        let known = Set(all.filter { $0.builtInRaw == nil }.map(\.id))
        return try store.allTasks().filter { task in
            guard task.seriesID == nil, task.planID == nil else { return false }
            if let id = task.listID, known.contains(id) { return tab == .custom(id) }
            guard case .list(let list) = tab else { return false }
            if list.domains.contains(task.domain) { return true }
            // The tasks of a removed list are in "To do".
            return list == .todo && TodoList.allCases.contains {
                hidden.contains($0.rawValue) && $0.domains.contains(task.domain)
            }
        }
    }

    private static func rank(_ task: TaskItem) -> Int {
        switch level(of: task) {
        case .high: return 0
        case .medium: return 1
        case .low: return 2
        }
    }

    /// Not sorted yet = normal.
    public static func level(of task: TaskItem) -> PriorityLevel { PriorityLevel(quadrant: task.quadrant) ?? .medium }

    /// Important, when you can, normal, and again.
    public static func next(after level: PriorityLevel) -> PriorityLevel {
        switch level {
        case .high: return .low
        case .medium: return .high
        case .low: return .medium
        }
    }

    public func setLevel(_ task: TaskItem, _ level: PriorityLevel) throws {
        try store.setQuadrant(task, level.defaultQuadrant)
    }

    @discardableResult
    public func add(_ title: String, to tab: ListTab, minutes: Int = TaskLimits.defaultMinutes) throws -> TaskItem {
        var domain = TaskDomain.other
        if case .list(let list) = tab { domain = list.newTaskDomain ?? .other }
        let task = try store.createOrganized(title: title, domain: domain, estimatedMinutes: minutes)
        if case .custom(let id) = tab {
            task.listID = id
            try context.save()
        }
        return task
    }

    public func move(_ task: TaskItem, to tab: ListTab) throws {
        switch tab {
        case .custom(let id):
            task.listID = id
        case .list(let list):
            guard let domain = list.newTaskDomain else { return }
            task.listID = nil
            try store.setDomain(task, domain)
        case .routines, .notes: return
        }
        try context.save()
    }

    /// Today or tomorrow, without an hour: it appears in the calendar.
    public func plan(_ task: TaskItem, inDays days: Int) throws {
        let day = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: now())) ?? now()
        try store.setSchedule(task, plannedDate: day, startMinute: nil)
    }

    public func clearDone(in tab: ListTab) throws {
        for task in try done(in: tab, limit: .max) { context.delete(task) }
        try context.save()
    }

    // MARK: Routines

    public func routines() throws -> [Routine] {
        try context.fetch(FetchDescriptor<Routine>()).sorted { ($0.position, $0.createdAt) < ($1.position, $1.createdAt) }
    }

    @discardableResult
    public func createRoutine(_ name: String) throws -> Routine {
        let position = (try routines().map(\.position).max() ?? -1) + 1
        let routine = Routine(name: try Self.cleanName(name), position: position, createdAt: now())
        context.insert(routine)
        try context.save()
        return routine
    }

    public func addStep(_ title: String, to routine: Routine, minutes: Int = 10) throws {
        let clean = try TaskValidation.validatedTitle(TaskValidation.collapsingWhitespace(title))
        guard routine.steps.count < Self.maxRoutineSteps else { throw TaskError.tooManySteps }
        routine.steps.append(RoutineStep(title: clean, minutes: try TaskValidation.validatedMinutes(minutes)))
        try context.save()
    }

    public func edit(_ routine: Routine, _ change: (Routine) -> Void) throws {
        change(routine)
        routine.name = (try? Self.cleanName(routine.name)) ?? String(routine.name.prefix(Self.nameMaxLength))
        try context.save()
    }

    public func toggle(_ step: RoutineStep, of routine: Routine) throws {
        routine.toggle(step, on: now(), calendar: calendar)
        try context.save()
    }

    public func deleteRoutine(_ routine: Routine) throws {
        context.delete(routine)
        try context.save()
    }

    // MARK: Undo

    public func backup() throws -> ListBackup {
        ListBackup(
            lists: try settings().map {
                ListBackup.List(
                    id: $0.id, name: $0.name, builtIn: $0.builtInRaw, isHidden: $0.isHidden, position: $0.position,
                    created: $0.createdAt)
            },
            routines: try routines().map {
                ListBackup.Thread(
                    id: $0.id, name: $0.name, weekdays: $0.weekdaysRaw, steps: $0.stepsData, doneDay: $0.doneDay,
                    done: $0.doneRaw, position: $0.position, created: $0.createdAt)
            },
            tasks: try store.backup())
    }

    public func restore(_ backup: ListBackup) throws {
        var lists: [UUID: UserList] = [:]
        for list in try settings() { lists[list.id] = list }
        for copy in backup.lists {
            let found = lists.removeValue(forKey: copy.id)
            let list = found ?? UserList(id: copy.id, name: copy.name, createdAt: copy.created)
            if found == nil { context.insert(list) }
            list.name = copy.name
            list.builtInRaw = copy.builtIn
            list.isHidden = copy.isHidden
            list.position = copy.position
        }
        for added in lists.values { context.delete(added) }
        var threads: [UUID: Routine] = [:]
        for routine in try routines() { threads[routine.id] = routine }
        for copy in backup.routines {
            let found = threads.removeValue(forKey: copy.id)
            let routine = found ?? Routine(id: copy.id, name: copy.name, createdAt: copy.created)
            if found == nil { context.insert(routine) }
            routine.name = copy.name
            routine.weekdaysRaw = copy.weekdays
            routine.stepsData = copy.steps
            routine.doneDay = copy.doneDay
            routine.doneRaw = copy.done
            routine.position = copy.position
        }
        for added in threads.values { context.delete(added) }
        try context.save()
        try store.restore(backup.tasks)
    }
}
