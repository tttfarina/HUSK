import SwiftUI
import CaptureCore
import PrioritizationCore
import TaskCore

struct ListTabInfo: Identifiable, Equatable {
    let tab: ListTab
    let name: String
    let count: Int
    var id: String { tab.rawValue }
}

/// One line of a list: a task, or a quick note of "En vrac". A copy, like `AgendaTask`.
struct ListLine: Identifiable, Equatable {
    let id: UUID
    let title: String
    let drawing: String
    let level: PriorityLevel
    let isDone: Bool
    let isNote: Bool
}

struct RoutineThread: Identifiable, Equatable {
    let id: UUID
    let name: String
    let weekdays: Set<Int>
    let steps: [RoutineStep]
    let done: Set<UUID>

    var minutes: Int { steps.reduce(0) { $0 + $1.minutes } }
    var when: String { RepeatRule(.weekly, weekdays: weekdays).label }
}

struct NotePage: Identifiable, Equatable {
    let id: UUID
    let title: String
    let excerpt: String
    let text: String
}

/// The state of the lists. Every gesture keeps a copy first, so that "Annuler" puts everything back.
@Observable
@MainActor
final class ListsModel {
    @ObservationIgnored let lists: ListStore
    @ObservationIgnored let notes: NoteStore
    @ObservationIgnored let undo: UndoCenter
    @ObservationIgnored var onChanged: () -> Void = {}
    private static let tabKey = "ui.listTab"

    private(set) var tab: ListTab
    /// Counts the changes of list: the sheet that leaves stays above the one that comes.
    private(set) var turn = 0
    private(set) var tabs: [ListTabInfo] = []
    /// By list: the sheet that leaves keeps showing its own lines.
    private var openLines: [ListTab: [ListLine]] = [:]
    private var doneLines: [ListTab: [ListLine]] = [:]
    private(set) var routines: [RoutineThread] = []
    private(set) var pages: [NotePage] = []
    /// A line is sliding under the finger: the sheet must not turn.
    @ObservationIgnored var isSwiping = false

    init(lists: ListStore, notes: NoteStore, undo: UndoCenter) {
        self.lists = lists
        self.notes = notes
        self.undo = undo
        tab = UserDefaults.standard.string(forKey: Self.tabKey).flatMap(ListTab.init(rawValue:)) ?? .list(.shopping)
        reload()
    }

    func open(in tab: ListTab) -> [ListLine] { openLines[tab] ?? [] }
    func done(in tab: ListTab) -> [ListLine] { doneLines[tab] ?? [] }

    var name: String { tabs.first { $0.tab == tab }?.name ?? "" }

    func reload() {
        var infos = ((try? lists.tabs()) ?? []).map { entry in
            ListTabInfo(tab: entry.tab, name: entry.name ?? Self.usualName(entry.tab), count: count(entry.tab))
        }
        infos.append(ListTabInfo(tab: .routines, name: Self.usualName(.routines), count: 0))
        infos.append(ListTabInfo(tab: .notes, name: Self.usualName(.notes), count: 0))
        tabs = infos
        if !infos.contains(where: { $0.tab == tab }) { tab = .list(.todo) }
        if tab == .list(.mind) {
            openLines[tab] = ((try? notes.notesToSort()) ?? []).map { Self.line($0) }
        } else {
            openLines[tab] = ((try? lists.open(in: tab)) ?? []).map { line($0) }
            doneLines[tab] = ((try? lists.done(in: tab)) ?? []).map { line($0) }
        }
        let today = Date()
        routines = ((try? lists.routines()) ?? []).map { routine in
            RoutineThread(
                id: routine.id, name: routine.name, weekdays: routine.weekdays, steps: routine.steps,
                done: Set(routine.steps.filter { routine.isDone($0, on: today) }.map(\.id)))
        }
        pages = ((try? notes.pages()) ?? []).map {
            NotePage(
                id: $0.id, title: $0.title, excerpt: $0.body.trimmingCharacters(in: .whitespacesAndNewlines),
                text: $0.text)
        }
    }

    private func count(_ tab: ListTab) -> Int {
        switch tab {
        case .list(.mind): return (try? notes.inboxCount()) ?? 0
        case .list(.shopping), .routines, .notes: return 0
        default: return (try? lists.open(in: tab).count) ?? 0
        }
    }

    static func usualName(_ tab: ListTab) -> String { L10n.string("lists.name.\(tab.rawValue)") }

    private func line(_ task: TaskItem) -> ListLine {
        ListLine(
            id: task.id, title: task.title, drawing: task.drawing, level: ListStore.level(of: task),
            isDone: task.state == .done, isNote: false)
    }

    private static func line(_ note: Note) -> ListLine {
        ListLine(
            id: note.id, title: note.text, drawing: TaskDrawing.guess(note.text), level: .medium, isDone: false,
            isNote: true)
    }

    // MARK: Tabs

    func select(_ new: ListTab) {
        guard new != tab else { return }
        turn += 1
        tab = new
        UserDefaults.standard.set(new.rawValue, forKey: Self.tabKey)
        reload()
    }

    /// The next or previous list, by sliding the sheet.
    func turnPage(_ step: Int) {
        guard let index = tabs.firstIndex(where: { $0.tab == tab }), tabs.indices.contains(index + step) else { return }
        select(tabs[index + step].tab)
    }

    func createList(_ name: String) {
        if let new = act({ try $0.createList(name) }, message: { _ in nil }) { select(new) }
    }

    func rename(_ name: String) {
        let tab = tab
        act({ try $0.rename(tab, name) }, message: { _ in nil })
    }

    func removeList() {
        let tab = tab
        act({ try $0.remove(tab) }, message: { _ in L10n.string("lists.removed") })
    }

    // MARK: Gestures

    /// Runs a change. `message` nil = nothing to say, nothing to undo.
    @discardableResult
    func act<Result>(_ change: (ListStore) throws -> Result, message: (Result) -> String?) -> Result? {
        undo.run(
            copy: try? lists.backup(), { try change(lists) }, message: message, changed: { changed() },
            restore: { [weak self] copy in
                try? self?.lists.restore(copy)
                self?.changed()
            })
    }

    private func changed() {
        reload()
        onChanged()
    }

    private func task(_ line: ListLine) -> TaskItem? { try? lists.store.task(id: line.id) }
    private func note(_ id: UUID) -> Note? { try? notes.note(id: id) }

    func add(_ text: String) {
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let tab = tab
        switch tab {
        case .notes: writeNote { try $0.addPage(title) }
        case .list(.mind): writeNote { try $0.add(title) }
        case .routines: act({ try $0.createRoutine(title) }, message: { _ in nil })
        default: act({ try $0.add(title, to: tab) }, message: { _ in nil })
        }
    }

    func keep(_ title: String, minutes: Int?) {
        let tab = tab
        if tab == .list(.mind) { return add(title) }
        act({ try $0.add(title, to: tab, minutes: minutes ?? TaskLimits.defaultMinutes) }, message: { _ in nil })
    }

    func toggle(_ line: ListLine) {
        if line.isNote {
            settle(line) { note in try self.notes.archive(note) } message: { String(localized: "undo.done \(line.title)") }
        } else if let task = task(line) {
            act({ try $0.store.setState(task, line.isDone ? .todo : .done) }, message: { _ in
                line.isDone ? nil : String(localized: "undo.done \(line.title)")
            })
        }
    }

    func setLevel(_ line: ListLine, _ level: PriorityLevel) {
        guard let task = task(line) else { return }
        act({ try $0.setLevel(task, level) }, message: { _ in nil })
    }

    func rename(_ line: ListLine, _ title: String) {
        if line.isNote, let note = note(line.id) {
            writeNote { try $0.update(note, text: title) }
        } else if let task = task(line) {
            act({
                try $0.store.update(
                    task, title: title, estimatedMinutes: task.estimatedMinutes, plannedDate: task.plannedDate,
                    steps: task.orderedSteps.map { StepDraft(id: $0.id, title: $0.title, isDone: $0.isDone) })
            }, message: { _ in nil })
        }
    }

    func plan(_ line: ListLine, inDays days: Int) {
        let text = L10n.string(days == 0 ? "lists.toToday" : "lists.toTomorrow")
        send(line, to: .list(.todo), message: text) { store, task in try store.plan(task, inDays: days) }
    }

    func move(_ line: ListLine, to info: ListTabInfo) {
        send(line, to: info.tab, message: String(localized: "lists.movedTo \(info.name)")) { store, task in
            try store.move(task, to: info.tab)
        }
    }

    /// A quick note first becomes a task; the note is put away.
    private func send(
        _ line: ListLine, to tab: ListTab, message: String, _ change: @escaping (ListStore, TaskItem) throws -> Void
    ) {
        guard line.isNote else {
            guard let task = task(line) else { return }
            act({ try change($0, task) }, message: { _ in message })
            return
        }
        settle(line) { note in
            let title = String(note.title.prefix(TaskLimits.titleMaxLength))
            try change(self.lists, try self.lists.add(title, to: tab))
            try self.notes.archive(note)
        } message: { message }
    }

    /// A gesture on a quick note: undoing it also brings the note back.
    private func settle(_ line: ListLine, _ change: (Note) throws -> Void, message: () -> String) {
        guard let note = note(line.id) else { return }
        let copy = try? lists.backup()
        do {
            try change(note)
            undo.show(message()) { [weak self] in
                guard let self else { return }
                if let copy { try? self.lists.restore(copy) }
                if let note = self.note(line.id) { try? self.notes.unarchive(note) }
                self.changed()
            }
        } catch {
            undo.show(L10n.string("error.save"))
        }
        changed()
    }

    func delete(_ line: ListLine) {
        if line.isNote { return deleteNote(line.id) }
        guard let task = task(line) else { return }
        act({ try $0.store.delete(task) }, message: { _ in String(localized: "undo.deleted \(line.title)") })
    }

    func clearDone() {
        let tab = tab
        act({ try $0.clearDone(in: tab) }, message: { _ in L10n.string("lists.cleared") })
    }

    /// The whole list becomes one task of today.
    func addListToToday(minutes: Int? = nil, title: String? = nil) {
        let title = title ?? name
        act({ store in
            try store.plan(try store.add(title, to: .list(.todo), minutes: minutes ?? TaskLimits.defaultMinutes), inDays: 0)
        }, message: { _ in L10n.string("lists.toToday") })
    }

    func addAll(_ titles: [String]) {
        let tab = tab
        if tab == .list(.mind) {
            writeNote { store in try titles.addEach { _ = try store.add($0) } }
        } else {
            act({ store in try titles.addEach { _ = try store.add($0, to: tab) } }, message: { count in
                String(localized: "lists.scanned \(count)")
            })
        }
    }

    // MARK: Routines

    private func routine(_ id: UUID) -> Routine? { try? lists.routines().first { $0.id == id } }

    func toggle(_ step: RoutineStep, of id: UUID) {
        guard let routine = routine(id) else { return }
        act({ try $0.toggle(step, of: routine) }, message: { _ in nil })
    }

    func addStep(_ title: String, to id: UUID) {
        guard let routine = routine(id) else { return }
        act({ try $0.addStep(title, to: routine) }, message: { _ in nil })
    }

    func editRoutine(_ id: UUID, _ change: (Routine) -> Void) {
        guard let routine = routine(id) else { return }
        act({ try $0.edit(routine, change) }, message: { _ in nil })
    }

    func deleteRoutine(_ thread: RoutineThread) {
        guard let routine = routine(thread.id) else { return }
        act({ try $0.deleteRoutine(routine) }, message: { _ in String(localized: "undo.deleted \(thread.name)") })
    }

    // MARK: Notes

    private func writeNote<Result>(_ change: (NoteStore) throws -> Result) {
        do { _ = try change(notes) } catch { undo.show(L10n.string("error.save")) }
        changed()
    }

    func write(_ text: String, in id: UUID) {
        guard let note = note(id), note.text != text else { return }
        writeNote { try $0.update(note, text: text) }
    }

    func deleteNote(_ id: UUID) {
        guard let note = note(id) else { return }
        let isPage = note.isPage
        do {
            let copy = try notes.delete(note)
            undo.show(L10n.string("lists.noteDeleted")) { [weak self] in
                guard let self else { return }
                if let back = try? self.notes.restore(copy) { try? self.notes.setPage(back, isPage) }
                self.changed()
            }
        } catch {
            undo.show(L10n.string("error.save"))
        }
        changed()
    }

    func makeTask(of page: NotePage) {
        act({ try $0.add(String(page.title.prefix(TaskLimits.titleMaxLength)), to: .list(.todo)) }, message: { _ in
            String(localized: "lists.movedTo \(self.tabs.first?.name ?? "")")
        })
    }
}
