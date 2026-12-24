import Foundation
import SwiftData

/// Lifecycle of a captured note.
public enum NoteState: String, Codable, Sendable {
    case toSort
    /// Legacy value, kept so old data still decodes. A sorted note is now `archived`.
    case convertedToTask
    /// Sorted (turned into a task or shopping item): out of the inbox, restorable, never lost.
    case archived
}

/// A raw thought captured quickly. Only the text matters.
@Model
public final class Note {
    @Attribute(.unique) public var id: UUID
    public var text: String
    public var createdAt: Date
    public var modifiedAt: Date
    /// Stored as a raw string so fetch predicates stay simple.
    public var stateRaw: String
    /// When the note was archived. Optional so existing stores migrate without any change.
    public var archivedAt: Date?
    /// True for a note kept for itself (the "Notes" tab): it is never offered for sorting. Nil is read as false.
    public var isPageFlag: Bool?

    public var isPage: Bool { isPageFlag ?? false }

    /// First line of the text.
    public var title: String {
        text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? text
    }

    /// What follows the first line.
    public var body: String {
        guard let cut = text.firstIndex(of: "\n") else { return "" }
        return String(text[text.index(after: cut)...])
    }

    public var state: NoteState {
        get { NoteState(rawValue: stateRaw) ?? .toSort }
        set { stateRaw = newValue.rawValue }
    }

    public init(
        id: UUID = UUID(),
        text: String,
        createdAt: Date = Date(),
        modifiedAt: Date? = nil,
        state: NoteState = .toSort
    ) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt ?? createdAt
        self.stateRaw = state.rawValue
        self.archivedAt = nil
        self.isPageFlag = nil
    }
}

/// Copy of a deleted note, kept so the deletion can be undone.
public struct DeletedNote: Equatable, Sendable {
    public let id: UUID
    public let text: String
    public let createdAt: Date
    public let modifiedAt: Date
}

extension DeletedNote {
    init(_ note: Note) {
        self.init(id: note.id, text: note.text, createdAt: note.createdAt, modifiedAt: note.modifiedAt)
    }
}
