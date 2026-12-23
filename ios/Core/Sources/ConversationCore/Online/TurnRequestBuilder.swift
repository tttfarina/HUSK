import Foundation
import ProfileCore
import OnboardingCore

/// A task or a block of the day, as the app hands it to the builder. Only what the request may carry is read.
public struct OnlineItemSource: Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let plannedDate: Date?
    /// Start time in minutes since midnight: a block of the day planner (sent as an "event").
    public let startMinute: Int?
    public let minutes: Int
    public let isDone: Bool

    public init(id: UUID, title: String, plannedDate: Date?, startMinute: Int?, minutes: Int, isDone: Bool) {
        self.id = id
        self.title = title
        self.plannedDate = plannedDate
        self.startMinute = startMinute
        self.minutes = minutes
        self.isDone = isDone
    }
}

/// One earlier sentence of the conversation (the person's or the assistant's).
public struct OnlineHistoryTurn: Equatable, Sendable {
    public enum Role: Sendable { case user, assistant }
    public let role: Role
    public let text: String

    public init(role: Role, text: String) {
        self.role = role
        self.text = text
    }
}

/// What the builder produced.
public enum TurnRequestBuild: Equatable, Sendable {
    /// The request, and what each `ref` stands for (so the answer's references can be checked).
    case ready(TurnRequest, refs: [String: OnlineItemSource])
    /// The sentence holds something personal: it must stay on the phone.
    case blocked(SensitiveDataFilter.Finding)
}

/// Builds the MINIMAL context of a turn, on the phone: the sentence, the date, time zone, language and tone, at most
/// five tasks or events (the most useful ones), at most twelve earlier turns, every text cut short. Anything that looks
/// personal (see `SensitiveDataFilter`) is left out; if it is the sentence itself, nothing is sent at all.
public struct TurnRequestBuilder: Sendable {
    public let now: Date
    public let calendar: Calendar
    public let language: OnboardingLanguage
    public let tone: AssistantTone
    public let filter: SensitiveDataFilter

    public init(
        now: Date, calendar: Calendar, language: OnboardingLanguage, tone: AssistantTone,
        filter: SensitiveDataFilter = SensitiveDataFilter()
    ) {
        self.now = now
        self.calendar = calendar
        self.language = language
        self.tone = tone
        self.filter = filter
    }

    public func build(message: String, items: [OnlineItemSource], history: [OnlineHistoryTurn]) -> TurnRequestBuild {
        let text = Self.message(message)
        guard !text.isEmpty else { return .blocked(.unsafeCharacters) }
        if let finding = filter.finding(in: text) { return .blocked(finding) }

        let chosen = select(items)
        var refs: [String: OnlineItemSource] = [:]
        var wireItems: [TurnRequest.Item] = []
        var taskCount = 0
        var eventCount = 0
        for item in chosen {
            let isEvent = item.startMinute != nil
            let ref: String
            if isEvent {
                eventCount += 1
                ref = "e\(eventCount)"
            } else {
                taskCount += 1
                ref = "t\(taskCount)"
            }
            refs[ref] = item
            wireItems.append(
                TurnRequest.Item(
                    ref: ref, kind: isEvent ? .event : .task,
                    title: SensitiveDataFilter.singleLine(item.title, limit: OnlineLimits.maxItemTitleSent),
                    date: item.plannedDate.map { CivilDate(date: $0, calendar: calendar).iso },
                    startTime: item.startMinute.map(ClockText.text(fromMinutes:)),
                    durationMinutes: min(max(item.minutes, 1), 1440), done: item.isDone))
        }

        let context = TurnRequest.Context(
            today: CivilDate(date: now, calendar: calendar).iso,
            localTime: ClockText.text(fromMinutes: Self.minuteOfDay(now, calendar)),
            timezone: calendar.timeZone.identifier, language: language.rawValue, tone: Self.wireTone(tone),
            items: wireItems.isEmpty ? nil : wireItems)
        let turns = self.history(history, excluding: text)
        let request = TurnRequest(
            schemaVersion: OnlineLimits.schemaVersion, message: text, context: context,
            history: turns.isEmpty ? nil : turns)
        return .ready(request, refs: refs)
    }

    // MARK: Pieces

    /// The sentence as sent: unified line breaks, no control character, spaces tidied, at most 1000 characters.
    static func message(_ text: String) -> String {
        var tidy = SensitiveDataFilter.tidy(text)
        while tidy.utf16.count > OnlineLimits.maxMessageChars { tidy = String(tidy.dropLast()) }
        return tidy.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The five most useful items: not done first, the nearest days first, then the ones without a day. Items whose
    /// title looks personal are dropped before counting.
    func select(_ items: [OnlineItemSource]) -> [OnlineItemSource] {
        let today = calendar.startOfDay(for: now)
        let usable = items.filter { item in
            let title = SensitiveDataFilter.singleLine(item.title, limit: 200)
            return !title.isEmpty && filter.isClean(title)
        }
        func rank(_ item: OnlineItemSource) -> (Int, TimeInterval, String) {
            let group = item.isDone ? 2 : (item.plannedDate == nil ? 1 : 0)
            let distance = item.plannedDate.map { abs(calendar.startOfDay(for: $0).timeIntervalSince(today)) } ?? 0
            return (group, distance, item.id.uuidString)
        }
        return Array(usable.sorted { rank($0) < rank($1) }.prefix(OnlineLimits.maxItemsSent))
    }

    /// The last twelve turns that hold nothing personal, each cut short. The current sentence is not repeated.
    func history(_ turns: [OnlineHistoryTurn], excluding message: String) -> [TurnRequest.HistoryTurn] {
        var kept = turns.compactMap { turn -> TurnRequest.HistoryTurn? in
            let text = SensitiveDataFilter.singleLine(turn.text, limit: OnlineLimits.maxHistoryTextSent)
            guard !text.isEmpty, filter.isClean(text) else { return nil }
            return TurnRequest.HistoryTurn(role: turn.role == .user ? .user : .assistant, text: text)
        }
        if let last = kept.last, last.role == .user,
           SensitiveDataFilter.singleLine(message, limit: OnlineLimits.maxHistoryTextSent) == last.text {
            kept.removeLast()
        }
        return Array(kept.suffix(OnlineLimits.maxHistorySent))
    }

    /// The contract knows "gentle", "neutral" and "motivating"; the concise tone is a neutral one.
    static func wireTone(_ tone: AssistantTone) -> String {
        switch tone {
        case .warm: return "gentle"
        case .neutral, .concise: return "neutral"
        }
    }

    static func minuteOfDay(_ date: Date, _ calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}
