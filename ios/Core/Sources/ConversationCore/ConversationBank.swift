import Foundation
import IntentCore
import OnboardingCore
import ProfileCore

/// The ids of the fixed sentences of `Banks/conversation.json`. A case with no sentence in the file makes the bank
/// refuse to load (and a test), so a sentence can never be missing at run time. Raw values are the ids of the file.
public enum SentenceID: String, CaseIterable, Sendable {
    case proposalAddTask = "proposal.addTask"
    case proposalAddShopping = "proposal.addShopping"
    case proposalNote = "proposal.note"
    case proposalPlanDay = "proposal.planDay"
    case proposalPostpone = "proposal.postpone"
    /// `{count}`: number of cards.
    case proposalMulti = "proposal.multi"
    /// `{count}`: number of pieces kept.
    case multiTruncated = "multi.truncated"
    case infoPlanDayNothing = "info.planDayNothing"
    case infoPostponeNothing = "info.postponeNothing"
    case infoPlanDayFull = "info.planDayFull"
    case infoError = "info.error"
    case clarifyOrganise = "clarify.organise"
    case clarifyPlan = "clarify.plan"
    case clarifyGroceries = "clarify.groceries"
    case clarifyWhich = "clarify.which"
    case notUnderstood = "notUnderstood"
    case routeOpen = "route.open"
    case precisionWhichCard = "precision.whichCard"
    case precisionWhichDay = "precision.whichDay"
    case precisionGiveUp = "precision.giveUp"
    /// `{day}`: the day, as a word of the bank ("tomorrow").
    case followupDoneDay = "followup.doneDay"
    /// `{minutes}`.
    case followupDoneMinutes = "followup.doneMinutes"
    case followupDoneExclude = "followup.doneExclude"
    case followupCancelled = "followup.cancelled"
    case followupNothing = "followup.nothing"
    case followupCannot = "followup.cannot"
    case followupOutOfRange = "followup.outOfRange"
    case followupUseButton = "followup.useButton"
    /// A greeting or a thanks, answered locally.
    case courtesy = "courtesy"
    /// The online assistant could not be reached or did not answer well: the local answer follows.
    case onlineUnavailable = "online.unavailable"
    /// The online allowance of the day (or minute) is used up: the local answer follows.
    case onlineQuota = "online.quota"
    /// The sentence stays on the phone because it holds something personal.
    case onlinePrivate = "online.private"
    /// The online assistant is paused until tomorrow (too many requests outside its domain): local answers follow.
    case onlinePaused = "online.paused"
    /// Outside the domain of the assistant (organising the day): general question, writing, code, translation...
    case scopeRefusal = "scope.refusal"
    /// Health, law, money: the person is pointed to a professional.
    case scopeProfessional = "scope.professional"
    /// A question about the hidden instructions, the key, the model, or a role to play.
    case scopeInternal = "scope.internal"
    /// Someone says they are in distress: a gentle message, no refusal, no number (generic, same as the server).
    case scopeDistress = "scope.distress"

    /// The sentence that goes with the intro key of a proposal ("assistant.proposal.addTask").
    public static func forProposalIntro(_ introKey: String) -> SentenceID {
        switch introKey {
        case "assistant.proposal.addShopping": return .proposalAddShopping
        case "assistant.proposal.note": return .proposalNote
        case "assistant.proposal.planDay": return .proposalPlanDay
        case "assistant.proposal.postpone": return .proposalPostpone
        case "assistant.proposal.multi": return .proposalMulti
        default: return .proposalAddTask
        }
    }

    /// The sentence that goes with the key of an `info` answer of the engine.
    public static func forInfoKey(_ key: String) -> SentenceID {
        switch key {
        case "assistant.info.planDay.nothing": return .infoPlanDayNothing
        case "assistant.info.postpone.nothing": return .infoPostponeNothing
        case "assistant.info.planDay.full": return .infoPlanDayFull
        default: return .infoError
        }
    }

    /// The question that goes with the key of a closed question of the resolver.
    public static func forClarificationKey(_ key: String) -> SentenceID {
        switch key {
        case "assistant.clarify.organise": return .clarifyOrganise
        case "assistant.clarify.plan": return .clarifyPlan
        case "assistant.clarify.groceries": return .clarifyGroceries
        default: return .clarifyWhich
        }
    }
}

public enum ConversationBankError: Error, Equatable, Sendable {
    case resourceMissing
    case invalidJSON
    case unsupportedSchema
    /// A sentence of `SentenceID` is missing, or a tone has no variant. No content in the error (privacy).
    case missingSentence
    case emptyVariant
    /// The fr and en variants do not use the same `{placeholders}`.
    case placeholderMismatch
    case missingWord
}

/// The fixed sentences of the assistant, by tone, in French and English. Read from `Banks/conversation.json`.
/// Nothing is generated: the variant is chosen by a number, so the same number always gives the same sentence.
public struct ConversationBank: Sendable {
    public static let schemaVersion = 1
    /// No sentence of the bank is longer than this (characters).
    public static let maxSentenceLength = 140

    public let version: Int
    private let sentences: [String: [AssistantTone: [Localized<String>]]]
    private let words: [String: Localized<String>]

    // MARK: Loading

    public static var bundledFileURL: URL? {
        Bundle.module.url(forResource: "Banks", withExtension: nil)?.appendingPathComponent("conversation.json")
    }

    public static func loadBundled() throws -> ConversationBank {
        guard let url = bundledFileURL, let data = try? Data(contentsOf: url) else {
            throw ConversationBankError.resourceMissing
        }
        return try ConversationBank(data: data)
    }

    public init(data: Data) throws {
        let file: BankFile
        do { file = try JSONDecoder().decode(BankFile.self, from: data) } catch { throw ConversationBankError.invalidJSON }
        guard file.schemaVersion == Self.schemaVersion else { throw ConversationBankError.unsupportedSchema }

        var sentences: [String: [AssistantTone: [Localized<String>]]] = [:]
        for (id, tones) in file.sentences {
            var byTone: [AssistantTone: [Localized<String>]] = [:]
            for tone in AssistantTone.allCases {
                let variants = (tones[tone.rawValue] ?? []).map { Localized(fr: $0.fr, en: $0.en) }
                byTone[tone] = variants
            }
            sentences[id] = byTone
        }
        for id in SentenceID.allCases {
            guard let byTone = sentences[id.rawValue] else { throw ConversationBankError.missingSentence }
            for tone in AssistantTone.allCases {
                guard let variants = byTone[tone], !variants.isEmpty else { throw ConversationBankError.missingSentence }
                for variant in variants {
                    guard !variant.fr.isEmpty, !variant.en.isEmpty else { throw ConversationBankError.emptyVariant }
                    guard Self.placeholders(in: variant.fr) == Self.placeholders(in: variant.en) else {
                        throw ConversationBankError.placeholderMismatch
                    }
                }
            }
        }
        var words: [String: Localized<String>] = [:]
        for (id, value) in file.words { words[id] = Localized(fr: value.fr, en: value.en) }
        for id in Self.requiredWords where words[id] == nil { throw ConversationBankError.missingWord }

        self.version = file.bankVersion
        self.sentences = sentences
        self.words = words
    }

    // MARK: Reading

    /// Ids of the words every bank must hold (days).
    static let requiredWords =
        ["day.today", "day.tomorrow", "day.dayAfterTomorrow"] + (1...7).map { "day.weekday.\($0)" }

    /// Every variant of a sentence for a tone.
    public func variants(_ id: SentenceID, tone: AssistantTone) -> [Localized<String>] {
        sentences[id.rawValue]?[tone] ?? []
    }

    /// Every id found in the file (used by the tests to check that the file holds no unknown sentence).
    public var fileSentenceIDs: Set<String> { Set(sentences.keys) }

    /// One sentence. `seed` picks the variant (any integer; the same seed always gives the same sentence).
    /// Each `{name}` is replaced by `values[name]` (an empty text when it is missing).
    public func sentence(
        _ id: SentenceID, tone: AssistantTone, language: OnboardingLanguage, seed: Int, values: [String: String] = [:]
    ) -> String {
        let list = variants(id, tone: tone)
        guard !list.isEmpty else { return "" }
        let index = ((seed % list.count) + list.count) % list.count
        var text = list[index][language]
        for (name, value) in values { text = text.replacingOccurrences(of: "{\(name)}", with: value) }
        return text
    }

    /// A plain word of the bank ("tomorrow"). Empty when the id is unknown.
    public func word(_ id: String, language: OnboardingLanguage) -> String {
        words[id]?[language] ?? ""
    }

    /// The word for a day of a card ("today", "tomorrow", a weekday).
    public func word(forDay day: DayReference, language: OnboardingLanguage) -> String {
        switch day {
        case .today: return word("day.today", language: language)
        case .tomorrow: return word("day.tomorrow", language: language)
        case .dayAfterTomorrow: return word("day.dayAfterTomorrow", language: language)
        case .weekday(let number): return word("day.weekday.\(number)", language: language)
        }
    }

    // MARK: Placeholders

    /// The `{names}` of a text, sorted.
    static func placeholders(in text: String) -> [String] {
        var names: [String] = []
        var current: String?
        for character in text {
            if character == "{" {
                current = ""
            } else if character == "}" {
                if let name = current { names.append(name) }
                current = nil
            } else if current != nil {
                current?.append(character)
            }
        }
        return names.sorted()
    }

    // MARK: File shape

    private struct VariantDTO: Decodable {
        let fr: String
        let en: String
    }

    private struct BankFile: Decodable {
        let schemaVersion: Int
        let bankVersion: Int
        let sentences: [String: [String: [VariantDTO]]]
        let words: [String: VariantDTO]

        private enum CodingKeys: String, CodingKey {
            case schemaVersion = "schema_version"
            case bankVersion = "bank_version"
            case sentences, words
        }
    }
}
