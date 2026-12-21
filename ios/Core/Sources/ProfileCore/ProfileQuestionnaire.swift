import Foundation
import Observation

/// Drives the welcome questionnaire: one question at a time, skippable (except the name),
/// resumable after an interruption. The views edit `profile` directly and call `next()` or `skip()`.
@MainActor
@Observable
public final class ProfileQuestionnaire {
    public let profile: Profile
    /// The question on screen. Nil once the questionnaire is finished.
    public private(set) var current: ProfileQuestion?

    @ObservationIgnored private let store: ProfileStore
    @ObservationIgnored private let now: () -> Date

    /// Resumes where the person stopped (progress is stored in the profile itself).
    public init(profile: Profile, store: ProfileStore, now: @escaping () -> Date = Date.init) {
        self.profile = profile
        self.store = store
        self.now = now
        if profile.isOnboarded {
            current = nil
        } else {
            let all = ProfileQuestion.visible(for: profile)
            let saved = profile.currentQuestionRaw.flatMap(ProfileQuestion.init(rawValue:))
            current = saved.flatMap { all.contains($0) ? $0 : nil } ?? all.first
        }
    }

    public var questions: [ProfileQuestion] { ProfileQuestion.visible(for: profile) }

    public var isFinished: Bool { current == nil }

    /// Index of the current question (0-based), or the question count once finished.
    public var position: Int {
        guard let current, let index = questions.firstIndex(of: current) else { return questions.count }
        return index
    }

    /// 0...1, for the discreet progress bar.
    public var progress: Double {
        let total = questions.count
        return total == 0 ? 1 : Double(position) / Double(total)
    }

    public var canGoBack: Bool { position > 0 && !isFinished }

    /// True when "Next" can be pressed. Only the name needs a valid value.
    public var canAdvance: Bool {
        guard let current else { return false }
        return current != .displayName || ProfileValidator.nameIssue(profile.displayName) == nil
    }

    /// Keeps the answer and goes on. Throws `ProfileError.nameRequired` / `.invalid` and stays
    /// on the same question when the answer is not acceptable.
    public func next() throws {
        guard let question = current else { return }
        if question == .displayName {
            if let issue = ProfileValidator.nameIssue(profile.displayName) {
                throw issue == .nameMissing ? ProfileError.nameRequired : ProfileError.invalid([issue])
            }
            profile.displayName = ProfileValidator.normalizedName(profile.displayName)
        }
        // No children: age bands would be meaningless.
        if question == .childrenCount, !profile.hasChildren {
            profile.childAgeBands = []
        }
        profile.skippedRaw.removeAll { $0 == question.rawValue }
        try move(from: question)
    }

    /// "Skip" / "I'd rather not say": forgets any answer to this question and goes on.
    /// Never blocks, except for the name.
    public func skip() throws {
        guard let question = current else { return }
        guard !question.isRequired else { throw ProfileError.nameRequired }
        profile.clearAnswer(for: question)
        if !profile.skippedRaw.contains(question.rawValue) {
            profile.skippedRaw.append(question.rawValue)
        }
        try move(from: question)
    }

    /// Goes back one question; answers are kept.
    public func back() throws {
        guard let question = current else { return }
        let list = questions
        guard let index = list.firstIndex(of: question), index > 0 else { return }
        let previous = list[index - 1]
        profile.currentQuestionRaw = previous.rawValue
        try store.save(profile)
        current = previous
    }

    /// Saves the answers typed so far (call when the app goes to the background).
    public func saveProgress() throws {
        try store.save(profile)
    }

    private func move(from question: ProfileQuestion) throws {
        let list = questions
        let index = list.firstIndex(of: question) ?? list.count - 1
        if index + 1 < list.count {
            let following = list[index + 1]
            profile.currentQuestionRaw = following.rawValue
            try store.save(profile)
            current = following
        } else {
            // Completing requires a valid name: `completedAt` makes `save` check it.
            profile.currentQuestionRaw = nil
            profile.completedAt = now()
            do {
                try store.save(profile)
            } catch {
                profile.completedAt = nil
                profile.currentQuestionRaw = question.rawValue
                throw error
            }
            current = nil
        }
    }
}
