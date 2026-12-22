import Foundation
import CompletionCore
import OnboardingCore

/// Local suggestions for the command bar while typing: sentences of the bank that start like what was typed, then
/// (optionally) goal endings from the completion banks. Deterministic, no network, no AI.
public struct CommandSuggester: Sendable {
    public static let maxSuggestions = 4

    private let examples: [Localized<String>]
    private let language: OnboardingLanguage
    private let goalCompletions: (@Sendable (String) -> [String])?

    /// `goalCompletions`: endings of goal sentences for the typed text (the app plugs the completion engine in).
    public init(
        bank: IntentBank, language: OnboardingLanguage,
        goalCompletions: (@Sendable (String) -> [String])? = nil
    ) {
        self.examples = bank.examples.map(\.text)
        self.language = language
        self.goalCompletions = goalCompletions
    }

    /// At most 4 sentences. Nothing for a blank field, and never the sentence already typed.
    public func suggestions(for typed: String) -> [String] {
        let words = CompletionText.fold(typed).split(separator: " ").map(String.init)
        guard !words.isEmpty, typed.count <= IntentResolver.maxCommandLength else { return [] }
        let done = Array(words.dropLast())
        let last = words[words.count - 1]

        var result: [String] = []
        for example in examples {
            let text = example[language]
            let exampleWords = CompletionText.fold(text).split(separator: " ").map(String.init)
            guard done.allSatisfy({ exampleWords.contains($0) }),
                  exampleWords.contains(where: { $0.hasPrefix(last) }),
                  exampleWords != words else { continue }
            result.append(text)
        }
        if let goalCompletions, words.joined().count >= 3 {
            for text in goalCompletions(typed) where !result.contains(text) && CompletionText.fold(text) != words.joined(separator: " ") {
                result.append(text)
            }
        }
        return Array(result.prefix(Self.maxSuggestions))
    }
}
