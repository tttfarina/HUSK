import Foundation
import Observation
import CaptureCore

/// "Empty your head": one idea per line, no decision. Reuses the notes of CaptureCore,
/// so every idea lands in the inbox. No UI code here.
@MainActor
@Observable
public final class BrainDumpViewModel {
    /// Ideas dumped since this screen opened. A discreet counter, never a goal.
    public private(set) var dumpedCount = 0
    /// Lines refused in the last entry because they are over `NoteText.maxLength`.
    /// The view puts them back in the field so no text is lost.
    public private(set) var lastRejected: [String] = []
    public var lastSkippedTooLong: Int { lastRejected.count }
    /// Set when a disk operation failed; the view shows a calm message.
    public var saveFailed = false

    private let store: NoteStore

    public init(store: NoteStore) {
        self.store = store
    }

    /// Saves each non-blank line as a note (a paste of several lines gives several notes).
    /// Returns how many notes were saved. Over-long lines are not saved and not cut.
    @discardableResult
    public func submit(_ text: String) -> Int {
        lastRejected = []
        var saved = 0
        for raw in text.split(whereSeparator: { $0.isNewline }) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard NoteText.isValid(line) else { continue }
            if NoteText.isTooLong(line) {
                lastRejected.append(line)
                continue
            }
            do {
                if try store.add(line) != nil { saved += 1 }
            } catch {
                saveFailed = true
                break
            }
        }
        dumpedCount += saved
        return saved
    }

    /// Notes waiting in the inbox (for "Sort now").
    public func inboxCount() -> Int {
        (try? store.inboxCount()) ?? 0
    }
}
