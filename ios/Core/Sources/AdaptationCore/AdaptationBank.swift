import Foundation
import OnboardingCore

public enum AdaptationBankError: Error, Equatable, Sendable {
    case resourceMissing
    case invalidJSON
    case unsupportedSchema
    /// A required sentence is missing, empty or written twice. No content in the error (privacy).
    case badMessages
}

/// Ids of the fixed sentences of the bank (`Banks/adaptation.json`). Never rename them.
public enum AdaptationMessage {
    public static let loadLight = "load.light"
    public static let loadBalanced = "load.balanced"
    public static let loadHeavy = "load.heavy"
    public static let loadHeavyNothing = "load.heavy.nothing"
    public static let restAfterDemanding = "rest.afterDemanding"
    public static let proposalTired = "proposal.tired"
    public static let proposalShortOnTime = "proposal.shortOnTime"
    public static let proposalUnexpected = "proposal.unexpected"
    public static let proposalLighten = "proposal.lighten"
    public static let reasonTired = "reason.tired.demanding"
    public static let reasonShortOnTime = "reason.shortOnTime.noRoom"
    public static let reasonUnexpectedOverlap = "reason.unexpected.overlap"
    public static let reasonUnexpectedNoRoom = "reason.unexpected.noRoom"
    public static let reasonLighten = "reason.lighten"
    public static let infoEmptyDay = "info.emptyDay"
    public static let infoOnlyCommitments = "info.onlyCommitments"
    public static let infoNothingToMove = "info.nothingToMove"
    public static let askTimeLeft = "ask.timeLeft"
    public static let askDuration = "ask.duration"
    public static let askStart = "ask.start"
    public static let feltQuestion = "felt.question"
    public static let learnedProposal = "learned.proposal"
    public static let dayEndGroup = "dayEnd.group"
    public static let dayEndTask = "dayEnd.task"

    /// Every sentence the code can ask for: the bank must hold all of them.
    public static let all: [String] = [
        loadLight, loadBalanced, loadHeavy, loadHeavyNothing, restAfterDemanding,
        proposalTired, proposalShortOnTime, proposalUnexpected, proposalLighten,
        reasonTired, reasonShortOnTime, reasonUnexpectedOverlap, reasonUnexpectedNoRoom, reasonLighten,
        infoEmptyDay, infoOnlyCommitments, infoNothingToMove,
        askTimeLeft, askDuration, askStart, feltQuestion, learnedProposal, dayEndGroup, dayEndTask
    ]
}

/// The closed bank of fixed sentences (fr + en) and of the "demanding task" rules, read from `Banks/adaptation.json`.
/// Pure data: no network, no AI. The app never shows a sentence that is not here (or a label of the String Catalog).
public struct AdaptationBank: Sendable {
    public static let schemaVersion = 1

    public let version: Int
    public let demanding: DemandingRules
    public let messages: [String: Localized<String>]

    // MARK: Loading

    public static var bundledFileURL: URL? {
        Bundle.module.url(forResource: "Banks", withExtension: nil)?.appendingPathComponent("adaptation.json")
    }

    public static func loadBundled() throws -> AdaptationBank {
        guard let url = bundledFileURL, let data = try? Data(contentsOf: url) else {
            throw AdaptationBankError.resourceMissing
        }
        return try AdaptationBank(data: data)
    }

    public init(data: Data) throws {
        let file: BankFile
        do { file = try JSONDecoder().decode(BankFile.self, from: data) } catch { throw AdaptationBankError.invalidJSON }
        guard file.schemaVersion == Self.schemaVersion else { throw AdaptationBankError.unsupportedSchema }

        var messages: [String: Localized<String>] = [:]
        for entry in file.messages {
            let fr = entry.fr.trimmingCharacters(in: .whitespacesAndNewlines)
            let en = entry.en.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !fr.isEmpty, !en.isEmpty, messages[entry.id] == nil else { throw AdaptationBankError.badMessages }
            messages[entry.id] = Localized(fr: fr, en: en)
        }
        guard AdaptationMessage.all.allSatisfy({ messages[$0] != nil }) else { throw AdaptationBankError.badMessages }
        guard file.demanding.minutes >= 1 else { throw AdaptationBankError.badMessages }

        self.version = file.bankVersion
        self.messages = messages
        self.demanding = DemandingRules(minutes: file.demanding.minutes, domainRaws: Set(file.demanding.domains))
    }

    // MARK: Reading

    /// The sentence in the language, with `{name}` placeholders replaced by `values`. Empty for an unknown id.
    public func text(_ id: String, language: OnboardingLanguage, values: [String: String] = [:]) -> String {
        guard let message = messages[id] else { return "" }
        var result = message[language]
        for (name, value) in values { result = result.replacingOccurrences(of: "{\(name)}", with: value) }
        return result
    }

    // MARK: File shape

    private struct BankFile: Decodable {
        struct DemandingDTO: Decodable {
            let minutes: Int
            let domains: [String]
        }
        struct MessageDTO: Decodable {
            let id: String
            let fr: String
            let en: String
        }

        let schemaVersion: Int
        let bankVersion: Int
        let demanding: DemandingDTO
        let messages: [MessageDTO]

        private enum CodingKeys: String, CodingKey {
            case schemaVersion = "schema_version"
            case bankVersion = "bank_version"
            case demanding, messages
        }
    }
}
