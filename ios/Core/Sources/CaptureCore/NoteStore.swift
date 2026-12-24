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
        // The flag is read here and not in the predicate: "nil" must count as false.
        return try context.fetch(descriptor).filter { !$0.isPage }
    }

    /// Notes kept for themselves, last changed first.
    public func pages() throws -> [Note] {
        try context.fetch(FetchDescriptor<Note>()).filter { $0.isPage && $0.state != .archived }
            .sorted { ($0.modifiedAt, $0.id.uuidString) > ($1.modifiedAt, $1.id.uuidString) }
    }

    /// Creates a note of the "Notes" tab. Same limits as `add`.
    @discardableResult
    public func addPage(_ text: String) throws -> Note? {
        guard let note = try add(text) else { return nil }
        note.isPageFlag = true
        try context.save()
        return note
    }

    /// Puts a note in the "Notes" tab, or takes it out.
    public func setPage(_ note: Note, _ isPage: Bool) throws {
        note.isPageFlag = isPage
        try context.save()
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

    /// Creates a task from the note, then archives the note (it is not deleted: it stays
    /// in the archives and can be restored). If task creation fails, the note is kept as is.
    public func convertToTask(_ note: Note, using creator: TaskCreating) throws {
        try creator.createTask(title: note.text)
        try archive(note)
    }

    // MARK: Archive

    /// Finds a note by id (nil if it no longer exists).
    public func note(id: UUID) throws -> Note? {
        let descriptor = FetchDescriptor<Note>(predicate: #Predicate<Note> { $0.id == id })
        return try context.fetch(descriptor).first
    }

    /// Takes the note out of the inbox without deleting it.
    public func archive(_ note: Note) throws {
        guard note.state != .archived else { return }
        let date = now()
        note.state = .archived
        note.archivedAt = date
        try context.save()
    }

    /// Puts an archived note back in the inbox, with its original dates.
    public func unarchive(_ note: Note) throws {
        guard note.state == .archived else { return }
        note.state = .toSort
        note.archivedAt = nil
        try context.save()
    }

    /// Archived notes, most recently archived first.
    public func archivedNotes() throws -> [Note] {
        let archived = NoteState.archived.rawValue
        let descriptor = FetchDescriptor<Note>(predicate: #Predicate<Note> { $0.stateRaw == archived })
        return try context.fetch(descriptor).sorted {
            ($0.archivedAt ?? $0.modifiedAt) > ($1.archivedAt ?? $1.modifiedAt)
        }
    }

    /// Number of notes waiting in the inbox.
    public func inboxCount() throws -> Int {
        try notesToSort().count
    }
}
