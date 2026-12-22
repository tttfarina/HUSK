import Foundation
import OnboardingCore

/// What the starter chips depend on. Plain numbers: no task, no note, nothing personal.
public struct ChipContext: Equatable, Sendable {
    /// Hour of the day, 0...23.
    public var hour: Int
    /// Open tasks not placed in a priority box yet.
    public var unclassifiedTaskCount: Int
    /// Notes waiting to be sorted.
    public var inboxNoteCount: Int

    public init(hour: Int, unclassifiedTaskCount: Int = 0, inboxNoteCount: Int = 0) {
        self.hour = hour
        self.unclassifiedTaskCount = unclassifiedTaskCount
        self.inboxNoteCount = inboxNoteCount
    }
}

/// The starter chips of the assistant screen, adapted to the moment and to what is waiting. Ids match the `chips` of the
/// intent bank (the sentence a chip sends is read from the bank, and always resolves to its intention).
public enum StarterChips {
    /// The three quick actions of the day, shown as pills of the command bar and of the assistant screen.
    public static let quickActionIDs = ["tired", "shortOnTime", "unexpected"]

    public static let all = ["planDay", "prioritize", "organizeThoughts", "takeStock", "prepareTomorrow"] + quickActionIDs

    /// The pills "Tired", "Short on time", "Something came up", read from the bank (same sentences as the chips).
    public static func quickChips(bank: IntentBank) -> [IntentChip] {
        quickActionIDs.compactMap { id in bank.chips.first { $0.id == id } }
    }

    /// Three or four chips, most useful first. Same context, same list.
    public static func ids(for context: ChipContext) -> [String] {
        var order: [String]
        switch context.hour {
        case 5..<12: order = ["planDay", "organizeThoughts", "prioritize", "takeStock"]
        case 12..<18: order = ["takeStock", "prioritize", "organizeThoughts", "planDay"]
        default: order = ["prepareTomorrow", "organizeThoughts", "takeStock", "prioritize"]
        }
        // Unsorted tasks: prioritising comes first. Many notes waiting: emptying the head comes first.
        if context.unclassifiedTaskCount > 0 { order.moveToFront("prioritize") }
        if context.inboxNoteCount >= 3 { order.moveToFront("organizeThoughts") }
        return order
    }

    /// The chips to show, read from the bank.
    public static func chips(for context: ChipContext, bank: IntentBank) -> [IntentChip] {
        ids(for: context).compactMap { id in bank.chips.first { $0.id == id } }
    }
}

private extension Array where Element == String {
    mutating func moveToFront(_ value: String) {
        guard let index = firstIndex(of: value), index != 0 else { return }
        remove(at: index)
        insert(value, at: 0)
    }
}
