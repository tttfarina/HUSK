import Foundation
import OnboardingCore

/// Why a bank could not be used. The app then keeps its simple suggestion list: a broken bank never blocks it.
public enum CompletionBankError: Error, Equatable {
    case resourceMissing
    case invalid(String)
}

/// Conditions of an entry. Soft: a matching profile lifts the suggestion; only `hasChildren` can exclude it.
public struct CompletionConditions: Equatable, Sendable {
    public let situation: [String]?
    public let hasChildren: Bool
    public let energyPeak: [String]?
}

public struct CompletionFamily: Equatable, Sendable {
    public let id: String
    public let label: Localized<String>
    /// The family of the plan bank (PlanCore) this family leads to, if any.
    public let planFamilyID: String?
}

/// One way to finish a sentence ("I'd like to" + `text`). Written in advance, never generated.
public struct CompletionEntry: Equatable, Sendable {
    public let id: String
    public let family: String
    public let subtheme: String
    /// The end of a sentence: no capital letter, no final punctuation.
    public let text: Localized<String>
    public let keywords: Localized<[String]>
    public let synonyms: Localized<[String]>
    /// 1 to 100.
    public let popularity: Int
    public let conditions: CompletionConditions?
    /// Proposals of the plan bank this choice implies (only when the family has a plan family).
    public let planProposalIDs: [String]
}

/// The bank of completions (`completions.json`), validated like the backend does
/// (backend/src/contract/completions.ts).
public struct CompletionBank: Sendable {
    public static let schemaVersion = 1

    public let version: Int
    public let families: [CompletionFamily]
    /// File order.
    public let entries: [CompletionEntry]
    private let entriesByID: [String: CompletionEntry]
    private let familiesByID: [String: CompletionFamily]

    public func entry(_ id: String) -> CompletionEntry? { entriesByID[id] }
    public func family(_ id: String) -> CompletionFamily? { familiesByID[id] }

    /// Decodes and validates. Throws `CompletionBankError.invalid` with the first problem found.
    public init(data: Data) throws {
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: data)
        } catch {
            throw CompletionBankError.invalid("completions.json cannot be read")
        }
        guard file.schemaVersion == Self.schemaVersion else { throw CompletionBankError.invalid("schema_version") }
        guard file.bankVersion >= 1 else { throw CompletionBankError.invalid("bank_version") }
        guard (1...40).contains(file.families.count), (1...5000).contains(file.completions.count) else {
            throw CompletionBankError.invalid("sizes")
        }

        var families: [CompletionFamily] = []
        var familiesByID: [String: CompletionFamily] = [:]
        for f in file.families {
            guard Validation.isShortID(f.id), f.id != "unknown" else { throw CompletionBankError.invalid("family id \(f.id)") }
            guard familiesByID[f.id] == nil else { throw CompletionBankError.invalid("duplicate family \(f.id)") }
            guard Validation.isLabel(f.label.fr, max: 60), Validation.isLabel(f.label.en, max: 60) else {
                throw CompletionBankError.invalid("label of family \(f.id)")
            }
            if let plan = f.planFamilyID, !Validation.isShortID(plan) {
                throw CompletionBankError.invalid("plan family of \(f.id)")
            }
            let family = CompletionFamily(
                id: f.id, label: Localized(fr: f.label.fr, en: f.label.en), planFamilyID: f.planFamilyID)
            families.append(family)
            familiesByID[f.id] = family
        }

        var entries: [CompletionEntry] = []
        var byID: [String: CompletionEntry] = [:]
        var seenTexts: [OnboardingLanguage: Set<String>] = [.fr: [], .en: []]
        var usedFamilies = Set<String>()
        for e in file.completions {
            func fail(_ message: String) -> CompletionBankError { .invalid("\(e.id): \(message)") }
            guard Validation.isID(e.id) else { throw fail("id") }
            guard byID[e.id] == nil else { throw fail("duplicate id") }
            guard Validation.isShortID(e.subtheme) else { throw fail("subtheme") }
            guard let family = familiesByID[e.family] else { throw fail("unknown family \(e.family)") }
            guard (1...100).contains(e.popularity) else { throw fail("popularity") }

            for (language, text, keywords, synonyms) in [
                (OnboardingLanguage.fr, e.text.fr, e.keywords.fr, e.synonyms.fr),
                (OnboardingLanguage.en, e.text.en, e.keywords.en, e.synonyms.en)
            ] {
                let length = text.utf16.count
                guard (6...90).contains(length) else { throw fail("text length (\(language.rawValue))") }
                guard text == text.trimmingCharacters(in: .whitespacesAndNewlines) else { throw fail("text edges") }
                guard let last = text.last, !".!?…".contains(last) else { throw fail("final punctuation") }
                let folded = CompletionText.fold(text)
                guard !folded.isEmpty else { throw fail("empty text") }
                guard seenTexts[language]!.insert(folded).inserted else { throw fail("duplicate text") }
                guard !Validation.hasForbiddenContent(folded) else { throw fail("forbidden content") }
                guard !keywords.isEmpty else { throw fail("no keyword (\(language.rawValue))") }
                guard keywords.count <= 40, synonyms.count <= 40 else { throw fail("too many terms") }
                for term in keywords + synonyms {
                    guard (2...40).contains(term.utf16.count), !CompletionText.tokenize(term).isEmpty else {
                        throw fail("term \(term)")
                    }
                }
            }
            guard e.planProposalIDs.count <= 6, Set(e.planProposalIDs).count == e.planProposalIDs.count else {
                throw fail("plan links")
            }
            if !e.planProposalIDs.isEmpty, family.planFamilyID == nil { throw fail("plan links without plan family") }
            if let c = e.conditions, c.hasChildren != nil, c.hasChildren != true { throw fail("has_children") }

            let entry = CompletionEntry(
                id: e.id, family: e.family, subtheme: e.subtheme,
                text: Localized(fr: e.text.fr, en: e.text.en),
                keywords: Localized(fr: e.keywords.fr, en: e.keywords.en),
                synonyms: Localized(fr: e.synonyms.fr, en: e.synonyms.en),
                popularity: e.popularity,
                conditions: e.conditions.map {
                    CompletionConditions(situation: $0.situation, hasChildren: $0.hasChildren == true, energyPeak: $0.energyPeak)
                },
                planProposalIDs: e.planProposalIDs)
            entries.append(entry)
            byID[e.id] = entry
            usedFamilies.insert(e.family)
        }
        for family in families where !usedFamilies.contains(family.id) {
            throw CompletionBankError.invalid("family without completion: \(family.id)")
        }

        self.version = file.bankVersion
        self.families = families
        self.entries = entries
        self.entriesByID = byID
        self.familiesByID = familiesByID
    }

    // MARK: File format (snake_case, as written by the backend)

    private struct Pair<T: Decodable>: Decodable {
        let fr: T
        let en: T
    }

    private struct File: Decodable {
        let schemaVersion: Int
        let bankVersion: Int
        let families: [FileFamily]
        let completions: [FileEntry]

        enum CodingKeys: String, CodingKey {
            case schemaVersion = "schema_version", bankVersion = "bank_version", families, completions
        }
    }

    private struct FileFamily: Decodable {
        let id: String
        let label: Pair<String>
        let planFamilyID: String?

        enum CodingKeys: String, CodingKey { case id, label, planFamilyID = "plan_family_id" }
    }

    private struct FileConditions: Decodable {
        let situation: [String]?
        let hasChildren: Bool?
        let energyPeak: [String]?

        enum CodingKeys: String, CodingKey { case situation, hasChildren = "has_children", energyPeak = "energy_peak" }
    }

    private struct FileEntry: Decodable {
        let id: String
        let family: String
        let subtheme: String
        let text: Pair<String>
        let keywords: Pair<[String]>
        let synonyms: Pair<[String]>
        let popularity: Int
        let conditions: FileConditions?
        let planProposalIDs: [String]

        enum CodingKeys: String, CodingKey {
            case id, family, subtheme, text, keywords, synonyms, popularity, conditions
            case planProposalIDs = "plan_proposal_ids"
        }
    }

    // MARK: Checks shared with the refinement bank

    enum Validation {
        private static let idPattern = try! NSRegularExpression(pattern: "^[a-z][a-z0-9_]*(\\.[a-z0-9_]+)+$")
        private static let shortIDPattern = try! NSRegularExpression(pattern: "^[a-z][a-z0-9_]*$")
        /// Digits, promises and regulated medical vocabulary: never published (checked on folded text).
        private static let forbidden = try! NSRegularExpression(
            pattern: "[0-9]|garanti|guarante|medicament|medication|traitement|treatment|diagnosti|prescri|posolog|dosage|regime alimentaire|\\bdiet\\b|maigrir|lose weight|guerir|\\bcure\\b|miracle")

        private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
            regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }

        static func isID(_ text: String) -> Bool { text.utf16.count <= 64 && matches(idPattern, text) }
        static func isShortID(_ text: String) -> Bool { text.utf16.count <= 40 && matches(shortIDPattern, text) }
        static func hasForbiddenContent(_ foldedText: String) -> Bool { matches(forbidden, foldedText) }
        static func isLabel(_ text: String, max: Int) -> Bool { (1...max).contains(text.utf16.count) }
    }
}

/// Loads the banks embedded in the app (copied from backend/banks by `ios/scripts/sync-banks.py`).
public enum CompletionBankLoader {
    public static var bundledFolderURL: URL? {
        Bundle.module.url(forResource: "Banks", withExtension: nil)
    }

    /// Both banks, validated together. Throws `CompletionBankError`.
    public static func loadBundled() throws -> (completions: CompletionBank, refinement: RefinementBank) {
        guard let folder = bundledFolderURL else { throw CompletionBankError.resourceMissing }
        return try load(directory: folder)
    }

    public static func load(directory: URL) throws -> (completions: CompletionBank, refinement: RefinementBank) {
        let completionsData: Data
        let refinementData: Data
        do {
            completionsData = try Data(contentsOf: directory.appendingPathComponent("completions.json"))
            refinementData = try Data(contentsOf: directory.appendingPathComponent("refinement.json"))
        } catch {
            throw CompletionBankError.resourceMissing
        }
        let completions = try CompletionBank(data: completionsData)
        let refinement = try RefinementBank(data: refinementData, completions: completions)
        return (completions, refinement)
    }
}
