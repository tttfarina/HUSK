import Foundation
import OnboardingCore

// The banks are written by us in backend/banks/*.json (single source of truth, format owned by
// backend/src/contract/bank.ts). These types read them and check them the same way the backend does.
// Nothing here creates content: every label shown comes from a bank, with its fr/en translation.

/// A text written once per language.
public struct BankText: Codable, Hashable, Sendable {
    public let fr: String
    public let en: String

    public init(fr: String, en: String) {
        self.fr = fr
        self.en = en
    }

    public subscript(language: OnboardingLanguage) -> String {
        switch language {
        case .fr: return fr
        case .en: return en
        }
    }
}

public struct BankOption: Codable, Hashable, Sendable {
    public let id: String
    public let label: BankText
}

public enum DateDefaultRule: String, Codable, Sendable {
    case nextMonday = "next_monday"
    case today
    case none
}

public enum NumberUnit: String, Codable, Sendable {
    case none, minutes, hours, count, scale
}

public struct NumberSpec: Hashable, Sendable {
    public let min: Double
    public let max: Double
    public let step: Double
    public let unit: NumberUnit
    public let defaultValue: Double
    public let scaleLabels: [BankText]?
}

/// Times are minutes since midnight.
public struct TimeSpec: Hashable, Sendable {
    public let min: Int
    public let max: Int
    public let stepMinutes: Int
    public let defaultValue: Int
}

public struct TimeRangeSpec: Hashable, Sendable {
    public let min: Int
    public let max: Int
    public let defaultStart: Int
    public let defaultEnd: Int
}

public enum QuestionKind: Hashable, Sendable {
    case date(DateDefaultRule)
    case number(NumberSpec)
    case choice(options: [BankOption], defaultID: String)
    case multiChoice(options: [BankOption], defaultIDs: [String])
    case time(TimeSpec)
    case timeRange(TimeRangeSpec)
}

public struct Question: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: BankText
    /// Why the question is asked, shown under it.
    public let reason: BankText
    /// When false, an AI may never propose a default for this question.
    public let aiDefaultAllowed: Bool
    public let kind: QuestionKind

    public var options: [BankOption] {
        switch kind {
        case .choice(let options, _), .multiChoice(let options, _): return options
        default: return []
        }
    }
}

public struct Proposal: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: BankText
    /// Questions this proposal may ask, in default priority order.
    public let questionIDs: [String]
}

public struct ProgramTemplate: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: BankText
}

public struct Family: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: BankText
    /// Shows "organisation help, not medical advice" for this family.
    public let healthNotice: Bool
    public let proposals: [Proposal]
    public let templates: [ProgramTemplate]

    public func proposal(_ id: String) -> Proposal? { proposals.first { $0.id == id } }
}

/// Why a bank was refused. No user text, no file content.
public enum BankError: Error, Equatable, Sendable {
    case resourceMissing
    case invalidJSON(String)
    case unsupportedSchema(Int)
    case invalidIdentifier(String)
    case invalidText(String)
    case duplicateIdentifier(String)
    case unknownQuestion(proposal: String, question: String)
    case inconsistent(id: String, reason: String)
    case reservedFamilyID
    case noFamily
}

// MARK: - Decoding

private let supportedSchemaVersion = 1

private enum BankLimits {
    static let idMaxLength = 64
    static let shortIDMaxLength = 40
    static let textMaxLength = 200
    static let minProposalsPerFamily = 6
    static let maxQuestionsPerProposal = 12
    static let minOptions = 2
    static let maxOptions = 12
}

enum BankIdentifier {
    private static func isSegment(_ text: Substring, allowLeadingDigit: Bool) -> Bool {
        guard let first = text.first else { return false }
        if !allowLeadingDigit, !("a"..."z").contains(first) { return false }
        return text.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "_" }
    }

    /// `^[a-z][a-z0-9_]*(\.[a-z0-9_]+)+$`, 64 characters at most.
    static func isValid(_ id: String) -> Bool {
        guard id.count <= BankLimits.idMaxLength else { return false }
        let parts = id.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, isSegment(parts[0], allowLeadingDigit: false) else { return false }
        return parts.dropFirst().allSatisfy { isSegment($0, allowLeadingDigit: true) }
    }

    /// `^[a-z][a-z0-9_]*$`, 40 characters at most.
    static func isValidShort(_ id: String) -> Bool {
        id.count <= BankLimits.shortIDMaxLength && isSegment(Substring(id), allowLeadingDigit: false)
    }
}

enum BankTime {
    /// "HH:mm" to minutes since midnight. Nil when it is not a valid time.
    static func minutes(_ text: String) -> Int? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 2, parts[1].count == 2,
              let h = Int(parts[0]), let m = Int(parts[1]),
              (0...23).contains(h), (0...59).contains(m) else { return nil }
        return h * 60 + m
    }
}

extension Question: Decodable {
    private enum Keys: String, CodingKey {
        case id, label, reason, type, step, unit, options, min, max
        case aiDefaultAllowed = "ai_default_allowed"
        case defaultRule = "default_rule"
        case defaultValue = "default"
        case scaleLabels = "scale_labels"
        case stepMinutes = "step_minutes"
    }

    private struct RangeDefault: Decodable {
        let start: String
        let end: String
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let questionID = try c.decode(String.self, forKey: .id)
        id = questionID
        label = try c.decode(BankText.self, forKey: .label)
        reason = try c.decode(BankText.self, forKey: .reason)
        aiDefaultAllowed = try c.decode(Bool.self, forKey: .aiDefaultAllowed)
        let type = try c.decode(String.self, forKey: .type)
        func time(_ text: String) throws -> Int {
            guard let minutes = BankTime.minutes(text) else {
                throw BankError.inconsistent(id: questionID, reason: "invalid time")
            }
            return minutes
        }
        switch type {
        case "date":
            kind = .date(try c.decode(DateDefaultRule.self, forKey: .defaultRule))
        case "number":
            kind = .number(NumberSpec(
                min: try c.decode(Double.self, forKey: .min),
                max: try c.decode(Double.self, forKey: .max),
                step: try c.decode(Double.self, forKey: .step),
                unit: try c.decode(NumberUnit.self, forKey: .unit),
                defaultValue: try c.decode(Double.self, forKey: .defaultValue),
                scaleLabels: try c.decodeIfPresent([BankText].self, forKey: .scaleLabels)))
        case "choice":
            kind = .choice(
                options: try c.decode([BankOption].self, forKey: .options),
                defaultID: try c.decode(String.self, forKey: .defaultValue))
        case "multi_choice":
            kind = .multiChoice(
                options: try c.decode([BankOption].self, forKey: .options),
                defaultIDs: try c.decode([String].self, forKey: .defaultValue))
        case "time":
            kind = .time(TimeSpec(
                min: try time(try c.decode(String.self, forKey: .min)),
                max: try time(try c.decode(String.self, forKey: .max)),
                stepMinutes: try c.decode(Int.self, forKey: .stepMinutes),
                defaultValue: try time(try c.decode(String.self, forKey: .defaultValue))))
        case "time_range":
            let range = try c.decode(RangeDefault.self, forKey: .defaultValue)
            kind = .timeRange(TimeRangeSpec(
                min: try time(try c.decode(String.self, forKey: .min)),
                max: try time(try c.decode(String.self, forKey: .max)),
                defaultStart: try time(range.start),
                defaultEnd: try time(range.end)))
        default:
            throw BankError.inconsistent(id: questionID, reason: "unknown question type")
        }
    }
}

private struct QuestionsFile: Decodable {
    let schemaVersion: Int
    let bankVersion: Int
    let questions: [Question]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case bankVersion = "bank_version"
        case questions
    }
}

private struct FamilyFile: Decodable {
    struct Head: Decodable {
        let id: String
        let label: BankText
    }
    struct ProposalDTO: Decodable {
        let id: String
        let label: BankText
        let questionIDs: [String]
        enum CodingKeys: String, CodingKey {
            case id, label
            case questionIDs = "question_ids"
        }
    }
    struct TemplateDTO: Decodable {
        let id: String
        let label: BankText
    }

    let schemaVersion: Int
    let bankVersion: Int
    let family: Head
    let healthNotice: Bool
    let proposals: [ProposalDTO]
    let programTemplates: [TemplateDTO]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case bankVersion = "bank_version"
        case family
        case healthNotice = "health_notice"
        case proposals
        case programTemplates = "program_templates"
    }
}

// MARK: - Bank

/// The question and proposal banks, checked. Built only through `init(questionsData:familyData:)`,
/// so a `Bank` value is always consistent: unique ids, existing references, defaults inside their bounds.
public struct Bank: Sendable {
    public let version: Int
    /// In file order.
    public let questions: [Question]
    /// In file-name order.
    public let families: [Family]

    private let questionsByID: [String: Question]

    public func question(_ id: String) -> Question? { questionsByID[id] }
    public func family(_ id: String) -> Family? { families.first { $0.id == id } }

    /// The family that owns a proposal, with the proposal.
    public func proposal(_ id: String) -> (family: Family, proposal: Proposal)? {
        for family in families {
            if let proposal = family.proposal(id) { return (family, proposal) }
        }
        return nil
    }

    /// Reads and checks the banks. Any problem throws `BankError`: nothing is partially accepted.
    public init(questionsData: Data, familyData: [Data]) throws {
        let decoder = JSONDecoder()
        let questionsFile: QuestionsFile
        do {
            questionsFile = try decoder.decode(QuestionsFile.self, from: questionsData)
        } catch let error as BankError {
            throw error
        } catch {
            throw BankError.invalidJSON("questions")
        }
        guard questionsFile.schemaVersion == supportedSchemaVersion else {
            throw BankError.unsupportedSchema(questionsFile.schemaVersion)
        }
        guard questionsFile.bankVersion >= 1, !questionsFile.questions.isEmpty else {
            throw BankError.invalidJSON("questions")
        }

        var byID: [String: Question] = [:]
        var allIDs = Set<String>()
        for question in questionsFile.questions {
            guard BankIdentifier.isValid(question.id) else { throw BankError.invalidIdentifier(question.id) }
            guard byID[question.id] == nil else { throw BankError.duplicateIdentifier(question.id) }
            try Self.checkTexts(of: question)
            try Self.checkConsistency(of: question)
            byID[question.id] = question
            allIDs.insert(question.id)
        }

        var families: [Family] = []
        var familyIDs = Set<String>()
        for (index, data) in familyData.enumerated() {
            let file: FamilyFile
            do {
                file = try decoder.decode(FamilyFile.self, from: data)
            } catch {
                throw BankError.invalidJSON("family \(index)")
            }
            guard file.schemaVersion == supportedSchemaVersion else {
                throw BankError.unsupportedSchema(file.schemaVersion)
            }
            guard file.bankVersion >= 1 else { throw BankError.invalidJSON("family \(index)") }
            guard BankIdentifier.isValidShort(file.family.id) else { throw BankError.invalidIdentifier(file.family.id) }
            guard file.family.id != "unknown" else { throw BankError.reservedFamilyID }
            guard familyIDs.insert(file.family.id).inserted else { throw BankError.duplicateIdentifier(file.family.id) }
            try Self.checkText(file.family.label, id: file.family.id)
            guard file.proposals.count >= BankLimits.minProposalsPerFamily, !file.programTemplates.isEmpty else {
                throw BankError.inconsistent(id: file.family.id, reason: "too few proposals or templates")
            }

            var proposals: [Proposal] = []
            for dto in file.proposals {
                guard BankIdentifier.isValid(dto.id) else { throw BankError.invalidIdentifier(dto.id) }
                guard allIDs.insert(dto.id).inserted else { throw BankError.duplicateIdentifier(dto.id) }
                try Self.checkText(dto.label, id: dto.id)
                guard (1...BankLimits.maxQuestionsPerProposal).contains(dto.questionIDs.count),
                      Set(dto.questionIDs).count == dto.questionIDs.count else {
                    throw BankError.inconsistent(id: dto.id, reason: "question list")
                }
                for questionID in dto.questionIDs where byID[questionID] == nil {
                    throw BankError.unknownQuestion(proposal: dto.id, question: questionID)
                }
                proposals.append(Proposal(id: dto.id, label: dto.label, questionIDs: dto.questionIDs))
            }
            var templates: [ProgramTemplate] = []
            for dto in file.programTemplates {
                guard BankIdentifier.isValid(dto.id) else { throw BankError.invalidIdentifier(dto.id) }
                guard allIDs.insert(dto.id).inserted else { throw BankError.duplicateIdentifier(dto.id) }
                try Self.checkText(dto.label, id: dto.id)
                templates.append(ProgramTemplate(id: dto.id, label: dto.label))
            }
            families.append(Family(
                id: file.family.id, label: file.family.label, healthNotice: file.healthNotice,
                proposals: proposals, templates: templates))
        }
        guard !families.isEmpty else { throw BankError.noFamily }

        self.version = questionsFile.bankVersion
        self.questions = questionsFile.questions
        self.questionsByID = byID
        self.families = families
    }

    // MARK: Checks (same rules as backend/src/contract/bank.ts)

    private static func checkText(_ text: BankText, id: String) throws {
        for value in [text.fr, text.en] where value.isEmpty || value.count > BankLimits.textMaxLength {
            throw BankError.invalidText(id)
        }
    }

    private static func checkTexts(of question: Question) throws {
        try checkText(question.label, id: question.id)
        try checkText(question.reason, id: question.id)
        for option in question.options {
            guard BankIdentifier.isValidShort(option.id) else { throw BankError.invalidIdentifier(option.id) }
            try checkText(option.label, id: option.id)
        }
        if case .number(let spec) = question.kind, let labels = spec.scaleLabels {
            for label in labels { try checkText(label, id: question.id) }
        }
    }

    private static func checkConsistency(of question: Question) throws {
        func fail(_ reason: String) -> BankError { .inconsistent(id: question.id, reason: reason) }
        switch question.kind {
        case .date:
            break
        case .number(let spec):
            guard spec.step > 0, spec.min <= spec.max else { throw fail("number bounds") }
            guard spec.defaultValue >= spec.min, spec.defaultValue <= spec.max else { throw fail("default out of bounds") }
            if let labels = spec.scaleLabels {
                let expected = Int(((spec.max - spec.min) / spec.step).rounded(.down)) + 1
                guard labels.count == expected else { throw fail("scale labels") }
            }
        case .choice(let options, let defaultID):
            try checkOptions(options, question: question)
            guard options.contains(where: { $0.id == defaultID }) else { throw fail("unknown default") }
        case .multiChoice(let options, let defaultIDs):
            try checkOptions(options, question: question)
            let known = Set(options.map(\.id))
            guard defaultIDs.allSatisfy({ known.contains($0) }) else { throw fail("unknown default") }
        case .time(let spec):
            guard spec.min <= spec.max, (5...60).contains(spec.stepMinutes) else { throw fail("time bounds") }
            guard spec.defaultValue >= spec.min, spec.defaultValue <= spec.max else { throw fail("default out of bounds") }
        case .timeRange(let spec):
            guard spec.min <= spec.max, spec.defaultStart < spec.defaultEnd,
                  spec.defaultStart >= spec.min, spec.defaultEnd <= spec.max else { throw fail("default out of bounds") }
        }
    }

    private static func checkOptions(_ options: [BankOption], question: Question) throws {
        guard (BankLimits.minOptions...BankLimits.maxOptions).contains(options.count),
              Set(options.map(\.id)).count == options.count else {
            throw BankError.inconsistent(id: question.id, reason: "options")
        }
    }
}
