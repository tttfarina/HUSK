import SwiftUI
import SwiftData
import AdaptationCore
import TaskCore

/// What the daily adaptation needs, built once in `AppStorage`: the fixed sentences, the duration history and the
/// end-of-day review. Everything is local (no network, no AI). Nil when the bank cannot be read: the app then works
/// without the adaptation features.
@MainActor
final class AdaptationServices {
    private static let memoryKey = "adaptation.dayEnd.memory"
    private static let promptKey = "adaptation.dayEnd.lastPrompt"

    let bank: AdaptationBank
    let history: DurationHistoryStore
    let dayEnd: DayEndReview
    private let defaults: UserDefaults

    init?(taskStore: TaskStore, context: ModelContext, defaults: UserDefaults = .standard) {
        guard let bank = try? AdaptationBank.loadBundled() else { return nil }
        self.bank = bank
        self.defaults = defaults
        self.history = DurationHistoryStore(context: context)
        self.dayEnd = DayEndReview(
            store: taskStore,
            loadMemory: { defaults.data(forKey: Self.memoryKey) },
            saveMemory: { data in
                if let data { defaults.set(data, forKey: Self.memoryKey) } else { defaults.removeObject(forKey: Self.memoryKey) }
            })
    }

    /// A fixed sentence of the bank, in the language of the app.
    func text(_ id: String, _ values: [String: String] = [:]) -> String {
        bank.text(id, language: AppLanguage.current, values: values)
    }

    /// "Erase what the app learned about my durations": the history and what was left as it is at the end of the day.
    func eraseLearning() throws {
        try history.clearAll()
        dayEnd.clearMemory()
    }

    // MARK: End of day, asked at most twice a day

    /// One prompt in the morning (what was left yesterday) and one from the end of the day: never more.
    func shouldPromptDayEnd(now: Date, bedtimeMinute: Int?, calendar: Calendar = .current) -> Bool {
        defaults.string(forKey: Self.promptKey) != promptStamp(now: now, bedtimeMinute: bedtimeMinute, calendar: calendar)
    }

    func markDayEndPrompted(now: Date, bedtimeMinute: Int?, calendar: Calendar = .current) {
        defaults.set(promptStamp(now: now, bedtimeMinute: bedtimeMinute, calendar: calendar), forKey: Self.promptKey)
    }

    private func promptStamp(now: Date, bedtimeMinute: Int?, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let evening = minute >= DayEndRules.triggerMinute(bedtimeMinute: bedtimeMinute)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)-\(evening ? "evening" : "morning")"
    }
}

// MARK: Environment

private struct AdaptationServicesKey: EnvironmentKey {
    static let defaultValue: AdaptationServices? = nil
}

extension EnvironmentValues {
    /// The adaptation services, when available (set once by the root view).
    var adaptation: AdaptationServices? {
        get { self[AdaptationServicesKey.self] }
        set { self[AdaptationServicesKey.self] = newValue }
    }
}
