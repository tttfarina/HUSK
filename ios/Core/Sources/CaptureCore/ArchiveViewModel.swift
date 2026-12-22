import Foundation
import Observation

/// State of the "Archives" screen. No UI code here.
@MainActor
@Observable
public final class ArchiveViewModel {
    public private(set) var notes: [Note] = []
    /// Set when a disk operation failed; the view shows a calm message.
    public var saveFailed = false

    private let store: NoteStore

    public init(store: NoteStore) {
        self.store = store
        reload()
    }

    public func reload() {
        do { notes = try store.archivedNotes() } catch { saveFailed = true }
    }

    /// Back to the inbox, as it was.
    public func restore(_ note: Note) {
        perform { try store.unarchive(note) }
    }

    /// Final deletion (the view asks for confirmation first).
    public func deletePermanently(_ note: Note) {
        perform { _ = try store.delete(note) }
    }

    private func perform(_ work: () throws -> Void) {
        do { try work() } catch { saveFailed = true }
        reload()
    }
}
