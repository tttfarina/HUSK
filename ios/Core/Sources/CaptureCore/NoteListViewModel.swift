import Foundation
import Observation

/// State of the "To sort" screen. No UI code here.
@MainActor
@Observable
public final class NoteListViewModel {
    public private(set) var notes: [Note] = []
    /// Last deleted note, offered for undo until dismissed or replaced.
    public private(set) var lastDeleted: DeletedNote?
    /// Incremented on each successful capture (drives the discreet confirmation).
    public private(set) var captureCount = 0
    /// Set when a disk operation failed; the view shows a calm message.
    public var saveFailed = false
    /// Set when the last attempt was refused because the text exceeds `NoteText.maxLength`.
    /// The text is never truncated; the view shows a gentle hint.
    public private(set) var textTooLong = false

    private let store: NoteStore
    private let taskCreator: TaskCreating

    public init(store: NoteStore, taskCreator: TaskCreating) {
        self.store = store
        self.taskCreator = taskCreator
        reload()
    }

    public func reload() {
        do { notes = try store.notesToSort() } catch { saveFailed = true }
    }

    /// Returns true if a note was saved; false for blank text or on failure.
    @discardableResult
    public func capture(_ text: String) -> Bool {
        textTooLong = false
        do {
            guard try store.add(text) != nil else { return false }
            captureCount += 1
            reload()
            return true
        } catch NoteError.tooLong {
            textTooLong = true
            return false
        } catch {
            saveFailed = true
            return false
        }
    }

    /// Returns true if the change was saved; false for blank/too long text or on failure.
    @discardableResult
    public func edit(_ note: Note, text: String) -> Bool {
        textTooLong = false
        var saved = false
        do {
            saved = try store.update(note, text: text)
        } catch NoteError.tooLong {
            textTooLong = true
        } catch {
            saveFailed = true
        }
        reload()
        return saved
    }

    public func delete(_ note: Note) {
        perform { lastDeleted = try store.delete(note) }
    }

    public func undoDelete() {
        guard let deleted = lastDeleted else { return }
        perform {
            try store.restore(deleted)
            lastDeleted = nil
        }
    }

    public func dismissUndo() {
        lastDeleted = nil
    }

    public func convertToTask(_ note: Note) {
        perform { try store.convertToTask(note, using: taskCreator) }
    }

    private func perform(_ work: () throws -> Void) {
        do { try work() } catch { saveFailed = true }
        reload()
    }
}
