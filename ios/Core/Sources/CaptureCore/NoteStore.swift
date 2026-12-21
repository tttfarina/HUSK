import Foundation
import SwiftData

/// Reads and writes notes on the device (no network).
@MainActor
public final class NoteStore {
    private let context: ModelContext
    private let now: () -> Date

    public init(context: ModelContext, now: @escaping () -> Date = Date.init) {
        self.context = context
        self.now = now
    }

    /// Creates a note. Returns nil (no error) when the text is empty or blank.
    /// Throws `NoteError.tooLong` above `NoteText.maxLength` (never truncates).
    /// The text is stored exactly as typed (newlines and emojis included).
    @discardableResult
    public func add(_ text: String) throws -> Note? {
        guard NoteText.isValid(text) else { return nil }
        guard !NoteText.isTooLong(text) else { throw NoteError.tooLong }
        let date = now()
        let note = Note(text: text, createdAt: date, modifiedAt: date)
        context.insert(note)
        try context.save()
        return note
    }

    /// Notes still to sort, newest first.
    public func notesToSort() throws -> [Note] {
        let toSort = NoteState.toSort.rawValue
        let descriptor = FetchDescriptor<Note>(
            predicate: #Predicate<Note> { $0.stateRaw == toSort },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        return try context.fetch(descriptor)
    }

    /// Changes the text. Returns false (note unchanged) if the new text is blank.
    /// Throws `NoteError.tooLong` (note unchanged) above `NoteText.maxLength`.
    @discardableResult
    public func update(_ note: Note, text: String) throws -> Bool {
        guard NoteText.isValid(text) else { return false }
        guard !NoteText.isTooLong(text) else { throw NoteError.tooLong }
        note.text = text
        note.modifiedAt = now()
        try context.save()
        return true
    }

    /// Deletes the note and returns a copy usable with `restore`.
    public func delete(_ note: Note) throws -> DeletedNote {
        let snapshot = DeletedNote(note)
        context.delete(note)
        try context.save()
        return snapshot
    }

    /// Puts back a deleted note with its original dates.
    /// Safe to call twice: if a note with this id already exists, it is returned as is.
    @discardableResult
    public func restore(_ deleted: DeletedNote) throws -> Note {
        let id = deleted.id
        let descriptor = FetchDescriptor<Note>(predicate: #Predicate<Note> { $0.id == id })
        if let existing = try context.fetch(descriptor).first {
            return existing
        }
        let note = Note(
            id: deleted.id,
            text: deleted.text,
            createdAt: deleted.createdAt,
            modifiedAt: deleted.modifiedAt
        )
        context.insert(note)
        try context.save()
        return note
    }

    /// Creates a task from the note, then removes the note (provisional decision:
    /// no archive). If task creation fails, the note is kept.
    public func convertToTask(_ note: Note, using creator: TaskCreating) throws {
        try creator.createTask(title: note.text)
        context.delete(note)
        try context.save()
    }
}
