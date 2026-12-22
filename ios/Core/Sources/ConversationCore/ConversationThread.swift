import Foundation
import IntentCore

/// The messages of the current conversation, in order. Pure state: no clock (dates are given), no view.
///
/// Rules:
/// - only the last message can hold tappable answers: adding any message removes the older answers;
/// - a proposal that is shown again (after a follow-up changed it) moves to the end, so the card stays under the
///   conversation instead of being copied;
/// - at most `capacity` messages are kept (the oldest go first).
@MainActor
public struct ConversationThread {
    public static let capacity = 200
    /// Messages of the same author closer than this (seconds) form one group.
    public static let groupGap: TimeInterval = 120
    /// A discreet time is shown after a pause of at least this many seconds.
    public static let timestampGap: TimeInterval = 300

    public private(set) var messages: [ConversationMessage] = []

    public init() {}

    public var isEmpty: Bool { messages.isEmpty }

    /// Adds a message at the end and returns its id.
    @discardableResult
    public mutating func append(_ content: ConversationMessage.Content, date: Date, id: UUID = UUID()) -> UUID {
        messages.removeAll { $0.quickReplies != nil }
        if case .proposal(let proposal) = content {
            messages.removeAll { $0.proposal === proposal }
        }
        messages.append(ConversationMessage(id: id, date: date, content: content))
        if messages.count > Self.capacity { messages.removeFirst(messages.count - Self.capacity) }
        return id
    }

    /// Forgets every message.
    public mutating func clear() { messages.removeAll() }

    /// The proposals still waiting for an answer, in the order shown.
    public var pendingProposals: [Proposal] {
        messages.compactMap { $0.proposal }.filter { $0.state == .pending }
    }

    /// The answers to tap under the last message, if any.
    public var quickReplies: [QuickReply] {
        messages.last?.quickReplies ?? []
    }

    public func message(id: UUID) -> ConversationMessage? { messages.first { $0.id == id } }

    // MARK: Grouping

    /// How a message sits in the thread: where a group of messages of one author starts and ends, and whether a
    /// discreet time is shown above it.
    public struct Layout: Equatable, Sendable {
        public let startsGroup: Bool
        public let endsGroup: Bool
        public let showsTimestamp: Bool
    }

    public func layout(at index: Int) -> Layout {
        guard messages.indices.contains(index) else {
            return Layout(startsGroup: true, endsGroup: true, showsTimestamp: false)
        }
        let message = messages[index]
        let previous: ConversationMessage? = index > 0 ? messages[index - 1] : nil
        var next: ConversationMessage? = index + 1 < messages.count ? messages[index + 1] : nil
        // The answers under the last message are not a bubble of the group.
        if next?.quickReplies != nil { next = nil }

        let startsGroup = !Self.sameGroup(previous, message)
        let endsGroup = !Self.sameGroup(message, next)
        let showsTimestamp: Bool
        if let previous {
            showsTimestamp = message.date.timeIntervalSince(previous.date) >= Self.timestampGap
        } else {
            showsTimestamp = true
        }
        return Layout(startsGroup: startsGroup, endsGroup: endsGroup, showsTimestamp: showsTimestamp)
    }

    private static func sameGroup(_ first: ConversationMessage?, _ second: ConversationMessage?) -> Bool {
        guard let first, let second else { return false }
        guard first.author == second.author, first.author != .system else { return false }
        return second.date.timeIntervalSince(first.date) < groupGap
    }
}
