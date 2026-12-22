import Foundation
import Observation
import CaptureCore
import TaskCore
import ShoppingCore

/// One gesture of the sorting screen.
public enum TriageChoice: Equatable, Sendable {
    case shopping
    case housework
    case work
    case otherTask
    case keepAsNote
    case delete

    var taskDomain: TaskDomain? {
        switch self {
        case .housework: return .housework
        case .work: return .work
        case .otherTask: return .other
        default: return nil
        }
    }
}

/// Why the last gesture was refused. Carries no user text.
public enum TriageIssue: Equatable, Sendable {
    /// The idea is too long to be a task title. It stays untouched in the inbox.
    case tooLongForTask
    /// No usable article in the idea.
    case nothingToBuy
}

/// Plain copy of a note taken when sorting starts, so the screen never holds
/// a note object that may have been deleted or replaced by an undo.
public struct TriageIdea: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let text: String
}

/// Sorting one idea at a time. Each gesture places the idea and moves to the next one;
/// every gesture can be undone. A sorted idea is archived, never deleted
/// (except with the explicit "Delete", which is undoable too). No UI code here.
@MainActor
@Observable
public final class TriageViewModel {
    public private(set) var queue: [TriageIdea]
    public private(set) var index = 0
    public private(set) var lastIssue: TriageIssue?
    /// Set when a disk operation failed; the view shows a calm message.
    public var saveFailed = false

    private enum Outcome {
        case shopping(added: [UUID], revived: [UUID])
        case task(UUID)
        case kept
        case deleted(DeletedNote)
    }
    private struct Record {
        let position: Int
        let noteID: UUID
        let choice: TriageChoice
        let outcome: Outcome
    }
    @ObservationIgnored private var history: [Record] = []

    private let noteStore: NoteStore
    private let taskStore: TaskStore
    private let shoppingStore: ShoppingStore

    /// Takes a snapshot of the inbox, oldest idea first.
    public init(noteStore: NoteStore, taskStore: TaskStore, shoppingStore: ShoppingStore) {
        self.noteStore = noteStore
        self.taskStore = taskStore
        self.shoppingStore = shoppingStore
        let notes = (try? noteStore.notesToSort()) ?? []
        self.queue = notes.reversed().map { TriageIdea(id: $0.id, text: $0.text) }
    }

    public var current: TriageIdea? { queue.indices.contains(index) ? queue[index] : nil }
    public var isFinished: Bool { current == nil }
    public var total: Int { queue.count }
    /// Ideas handled so far in this session (undone gestures are not counted).
    public var handledCount: Int { history.count }
    public var canUndo: Bool { !history.isEmpty }
    public var lastChoice: TriageChoice? { history.last?.choice }

    public func apply(_ choice: TriageChoice) {
        guard let idea = current else { return }
        lastIssue = nil
        do {
            guard let note = try noteStore.note(id: idea.id) else {
                // The note vanished (deleted elsewhere): just move on.
                index += 1
                return
            }
            let outcome = try perform(choice, on: note)
            history.append(Record(position: index, noteID: idea.id, choice: choice, outcome: outcome))
            index += 1
        } catch let error as TaskError {
            lastIssue = (error == .titleTooLong || error == .emptyTitle) ? .tooLongForTask : nil
            if lastIssue == nil { saveFailed = true }
        } catch ShoppingError.nothingToAdd {
            lastIssue = .nothingToBuy
        } catch {
            saveFailed = true
        }
    }

    /// Undoes the last gesture and shows that idea again.
    public func undo() {
        guard let record = history.last else { return }
        do {
            switch record.outcome {
            case .shopping(let added, let revived):
                try shoppingStore.deleteItems(ids: added)
                try shoppingStore.check(ids: revived)
                try unarchive(record.noteID)
            case .task(let taskID):
                if let task = try taskStore.task(id: taskID) { try taskStore.delete(task) }
                try unarchive(record.noteID)
            case .kept:
                break
            case .deleted(let snapshot):
                try noteStore.restore(snapshot)
            }
            history.removeLast()
            index = record.position
            lastIssue = nil
        } catch {
            saveFailed = true
        }
    }

    // MARK: Private

    private func perform(_ choice: TriageChoice, on note: Note) throws -> Outcome {
        switch choice {
        case .shopping:
            let result = try shoppingStore.add(text: note.text)
            do { try noteStore.archive(note) } catch {
                // Keep the data consistent: no articles without the archived note.
                try? shoppingStore.deleteItems(ids: result.addedIDs)
                try? shoppingStore.check(ids: result.revivedIDs)
                throw error
            }
            return .shopping(added: result.addedIDs, revived: result.revivedIDs)
        case .housework, .work, .otherTask:
            guard let domain = choice.taskDomain else { return .kept }
            let task = try taskStore.createOrganized(title: note.text, domain: domain)
            do { try noteStore.archive(note) } catch {
                try? taskStore.delete(task)
                throw error
            }
            return .task(task.id)
        case .keepAsNote:
            return .kept
        case .delete:
            return .deleted(try noteStore.delete(note))
        }
    }

    private func unarchive(_ id: UUID) throws {
        if let note = try noteStore.note(id: id) { try noteStore.unarchive(note) }
    }
}
