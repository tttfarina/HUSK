import Foundation

/// The light local history of the assistant: the last requests and what was done. Erased in one gesture.
/// Only short texts are kept, never more than `capacity` entries.
public struct ConversationLog: Codable, Equatable, Sendable {
    public static let capacity = 30
    public static let maxTextLength = 200

    public struct Entry: Codable, Equatable, Identifiable, Sendable {
        public enum Kind: String, Codable, Sendable {
            /// What the person typed.
            case request
            /// What the assistant did (approved, cancelled, undone), as a String Catalog key.
            case action
        }

        public let id: UUID
        public let date: Date
        public let kind: Kind
        /// The typed text (`request`) or the key of the String Catalog (`action`).
        public let text: String
        /// Argument of the key (`%@`), for an `action`.
        public let argument: String?
    }

    public private(set) var entries: [Entry] = []

    public init() {}

    public var isEmpty: Bool { entries.isEmpty }

    public mutating func record(_ kind: Entry.Kind, text: String, argument: String? = nil, date: Date, id: UUID = UUID()) {
        let clean = Self.shortened(text)
        guard !clean.isEmpty else { return }
        entries.append(Entry(id: id, date: date, kind: kind, text: clean, argument: argument.map(Self.shortened)))
        if entries.count > Self.capacity { entries.removeFirst(entries.count - Self.capacity) }
    }

    public mutating func clear() { entries.removeAll() }

    /// Never fails: an unreadable history is an empty one.
    public static func decode(_ data: Data?) -> ConversationLog {
        guard let data, let log = try? JSONDecoder().decode(ConversationLog.self, from: data) else { return ConversationLog() }
        return log
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }

    private static func shortened(_ text: String) -> String {
        let collapsed = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        return collapsed.count > maxTextLength ? String(collapsed.prefix(maxTextLength)) : collapsed
    }
}
