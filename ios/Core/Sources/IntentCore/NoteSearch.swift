import Foundation
import CaptureCore
import CompletionCore

/// "Find my note": local search by words. Case, accents and plurals do not matter; every word typed must be found
/// somewhere in the note (as the start or the inside of a word, so "vacanc" finds "vacances").
public enum NoteSearch {
    public static let maxResults = 50

    /// Notes that contain every word of `query`, most recent first. A query without any word matches nothing.
    public static func filter(_ notes: [Note], query: String) -> [Note] {
        let words = CompletionText.fold(query).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        let found = notes.filter { note in
            let text = CompletionText.fold(note.text)
            return words.allSatisfy { text.contains($0) }
        }
        let sorted = found.sorted { a, b in
            if a.modifiedAt != b.modifiedAt { return a.modifiedAt > b.modifiedAt }
            return a.id.uuidString < b.id.uuidString
        }
        return Array(sorted.prefix(maxResults))
    }
}
