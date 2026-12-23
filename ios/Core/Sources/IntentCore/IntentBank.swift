import Foundation
import CompletionCore
import OnboardingCore
import TaskCore

public enum IntentBankError: Error, Equatable, Sendable {
    case resourceMissing
    case invalidJSON
    case unsupportedSchema
    /// An intent of `IntentKind` is missing, duplicated or unknown. No content in the error (privacy).
    case badIntentList
    case badReference
    case emptyPhrase
}

/// A phrase of the bank, ready to compare: its words as keys.
typealias PhraseKeys = [String]

/// One intent of the bank, compiled.
struct BankIntent: Sendable {
    let kind: IntentKind
    /// Matched anywhere (the intent has no free text).
    let phrases: [PhraseKeys]
    /// Matched anywhere, only when a day was named ("prepare tomorrow").
    let phrasesWithDay: [PhraseKeys]
    /// Matched at the start; the rest of the text is the content ("add ...").
    let leads: [PhraseKeys]
    /// Leads that only count with the right container ("add ... to the shopping list").
    let weakLeads: [PhraseKeys]
    /// Leads that count with the container, or when everything that follows is a known grocery.
    let groceryLeads: [PhraseKeys]
    /// Leads so generic that a bare grocery word after them is ambiguous ("add milk").
    let genericLeads: [PhraseKeys]
    let containers: [PhraseKeys]
    let containerAsLead: Bool
}

/// What the person may say about their day in free words ("I'm wiped out", "my train is late"). See `SituationReader`.
/// Light words are kept in these phrases: "suis à la bourre" is not "suis bourre".
struct BankSituations: Sendable {
    let tired: [PhraseKeys]
    let shortOnTime: [PhraseKeys]
    let unexpected: [PhraseKeys]
    /// Right before a duration, they make it the time left ("il me reste 2 h").
    let timeLeftBefore: [PhraseKeys]
    /// Right after a duration ("2 hours left").
    let timeLeftAfter: [PhraseKeys]
    /// "Not tired", "no surprise": the opposite of a situation.
    let denials: [PhraseKeys]
    let fillers: [PhraseKeys]
    /// Words that make the sentence an explicit order, wherever they are.
    let orders: Set<String>
    /// The same, only at the start of a clause.
    let clauseOrders: Set<String>
    /// Infinitives that ask to adapt the day: not an order about something else.
    let adaptVerbs: Set<String>
    /// "Move ...": an order, unless what is moved is the whole day (`moveObjects`).
    let moveVerbs: Set<String>
    let moveObjects: Set<String>
    let dutyLeads: [PhraseKeys]
    let hypotheticals: Set<String>
    let joiners: Set<String>
}

struct BankAmbiguity: Sendable {
    let phrases: [PhraseKeys]
    let questionKey: String
    let options: [IntentKind]
}

struct BankDay: Sendable {
    let reference: DayReference
    /// Raw words (light words kept): "ce soir" is not "le soir".
    let phrases: [PhraseKeys]
}

/// A sentence the command bar can suggest, with the intention it must lead to.
public struct IntentExample: Equatable, Sendable {
    public let kind: IntentKind
    public let text: Localized<String>
}

/// A starter chip of the assistant screen: the sentence it sends, with the intention it must lead to.
public struct IntentChip: Equatable, Sendable {
    public let id: String
    public let kind: IntentKind
    public let text: Localized<String>
}

/// The closed bank of intentions (fr + en), read from `Banks/intents.json`. Pure data, no network, no AI.
/// The file is documented in itself (`doc`) and meant to move to backend/banks later.
public struct IntentBank: Sendable {
    public static let schemaVersion = 1

    public let version: Int
    let light: Set<String>
    let courtesy: [PhraseKeys]
    let goalLeads: [PhraseKeys]
    let about: [PhraseKeys]
    let days: [BankDay]
    let dayPrefixes: Set<String>
    let daySuffixes: Set<String>
    let durationPhrases: [(minutes: Int, phrases: [PhraseKeys])]
    let durationPrefixes: Set<String>
    let quantityUnits: Set<String>
    let groceries: [PhraseKeys]
    let payloadStrip: [PhraseKeys]
    let shoppingArticles: Set<String>
    let containerPrepositions: Set<String>
    let trailingConnectors: Set<String>
    let intents: [BankIntent]
    let situations: BankSituations
    let ambiguities: [BankAmbiguity]
    public let examples: [IntentExample]
    public let chips: [IntentChip]

    // MARK: Loading

    /// The file embedded in the module (a copy of nothing yet: it is edited here, see the `doc` field of the file).
    public static var bundledFileURL: URL? {
        Bundle.module.url(forResource: "Banks", withExtension: nil)?.appendingPathComponent("intents.json")
    }

    /// The bank embedded in the module.
    public static func loadBundled() throws -> IntentBank {
        guard let url = bundledFileURL, let data = try? Data(contentsOf: url) else {
            throw IntentBankError.resourceMissing
        }
        return try IntentBank(data: data)
    }

    public init(data: Data) throws {
        let file: BankFile
        do { file = try JSONDecoder().decode(BankFile.self, from: data) } catch { throw IntentBankError.invalidJSON }
        guard file.schemaVersion == Self.schemaVersion else { throw IntentBankError.unsupportedSchema }

        let light = Set(file.lightWords.all.flatMap { CompletionText.fold($0).split(separator: " ").map(String.init) })
        self.light = light

        func compile(_ lists: LangLists, dropLight: Bool = true) throws -> [PhraseKeys] {
            var result: [PhraseKeys] = []
            for phrase in lists.all {
                let keys = IntentText.keys(of: phrase, light: light, dropLight: dropLight)
                guard !keys.isEmpty else { throw IntentBankError.emptyPhrase }
                if !result.contains(keys) { result.append(keys) }
            }
            // Longest first, so the most specific phrase wins; the order of the file breaks ties.
            return result.enumerated().sorted { a, b in
                a.element.count != b.element.count ? a.element.count > b.element.count : a.offset < b.offset
            }.map(\.element)
        }

        self.version = file.bankVersion
        self.courtesy = try compile(file.courtesy)
        self.goalLeads = try compile(file.goalLeads)
        self.about = try compile(file.about)
        self.quantityUnits = Set(file.quantityUnits.all.map { CompletionText.fold($0) })
        // Light words are kept: "the" (tea) and "pomme de terre" are groceries.
        self.groceries = try compile(file.groceryWords, dropLight: false)
        self.payloadStrip = try compile(file.payloadStrip, dropLight: false)
        self.shoppingArticles = Set(file.shoppingArticles.all.map { CompletionText.fold($0) })
        self.containerPrepositions = Set(file.containerPrepositions.all.map { CompletionText.fold($0) })
        self.trailingConnectors = Set(file.trailingConnectors.all.map { CompletionText.fold($0) })
        self.dayPrefixes = Set(file.days.prefixes.map { CompletionText.fold($0) })
        self.daySuffixes = Set(file.days.suffixes.map { CompletionText.fold($0) })
        self.durationPrefixes = Set(file.durations.prefixes.map { CompletionText.fold($0) })

        var days: [BankDay] = [
            BankDay(reference: .dayAfterTomorrow, phrases: try compile(file.days.dayAfterTomorrow, dropLight: false)),
            BankDay(reference: .tomorrow, phrases: try compile(file.days.tomorrow, dropLight: false)),
            BankDay(reference: .today, phrases: try compile(file.days.today, dropLight: false))
        ]
        for (number, lists) in file.days.weekdays.sorted(by: { $0.key < $1.key }) {
            guard let weekday = Int(number), (1...7).contains(weekday) else { throw IntentBankError.badReference }
            days.append(BankDay(reference: .weekday(weekday), phrases: try compile(lists, dropLight: false)))
        }
        self.days = days

        self.durationPhrases = try file.durations.phrases.map { entry -> (minutes: Int, phrases: [PhraseKeys]) in
            guard TaskLimits.validMinutes.contains(entry.minutes) else { throw IntentBankError.badReference }
            return (entry.minutes, try compile(LangLists(fr: entry.fr, en: entry.en), dropLight: false))
        }

        // Every kind exactly once.
        var seen = Set<IntentKind>()
        var intents: [BankIntent] = []
        for dto in file.intents {
            guard let kind = IntentKind(rawValue: dto.id), seen.insert(kind).inserted else {
                throw IntentBankError.badIntentList
            }
            intents.append(BankIntent(
                kind: kind,
                phrases: try compile(dto.phrases),
                phrasesWithDay: try compile(dto.phrasesWithDay),
                leads: try compile(dto.leads),
                weakLeads: try compile(dto.weakLeads),
                groceryLeads: try compile(dto.groceryLeads),
                genericLeads: try compile(dto.genericLeads),
                containers: try compile(dto.containers),
                containerAsLead: dto.containerAsLead ?? false))
        }
        guard seen.count == IntentKind.allCases.count else { throw IntentBankError.badIntentList }
        self.intents = intents

        let situations = file.situations
        func keySet(_ lists: LangLists) -> Set<String> {
            Set(lists.all.map { CompletionText.stem(CompletionText.fold($0)) })
        }
        self.situations = BankSituations(
            tired: try compile(situations.tired, dropLight: false),
            shortOnTime: try compile(situations.shortOnTime, dropLight: false),
            unexpected: try compile(situations.unexpected, dropLight: false),
            timeLeftBefore: try compile(situations.timeLeftBefore, dropLight: false),
            timeLeftAfter: try compile(situations.timeLeftAfter, dropLight: false),
            denials: try compile(situations.denials, dropLight: false),
            fillers: try compile(situations.fillers, dropLight: false),
            orders: keySet(situations.orders),
            clauseOrders: keySet(situations.clauseOrders),
            adaptVerbs: keySet(situations.adaptVerbs),
            moveVerbs: keySet(situations.moveVerbs),
            moveObjects: keySet(situations.moveObjects),
            dutyLeads: try compile(situations.dutyLeads, dropLight: false),
            hypotheticals: keySet(situations.hypotheticals),
            joiners: keySet(situations.joiners))

        self.ambiguities = try file.ambiguous.map { dto -> BankAmbiguity in
            let options = try dto.options.map { id -> IntentKind in
                guard let kind = IntentKind(rawValue: id) else { throw IntentBankError.badReference }
                return kind
            }
            guard options.count >= 2, options.count <= 4 else { throw IntentBankError.badReference }
            return BankAmbiguity(phrases: try compile(dto.phrases), questionKey: dto.questionKey, options: options)
        }

        self.examples = try file.examples.map { dto -> IntentExample in
            guard let kind = IntentKind(rawValue: dto.kind) else { throw IntentBankError.badReference }
            return IntentExample(kind: kind, text: Localized(fr: dto.fr, en: dto.en))
        }
        self.chips = try file.chips.map { dto -> IntentChip in
            guard let kind = IntentKind(rawValue: dto.kind) else { throw IntentBankError.badReference }
            return IntentChip(id: dto.id, kind: kind, text: Localized(fr: dto.fr, en: dto.en))
        }
    }

    func intent(_ kind: IntentKind) -> BankIntent? { intents.first { $0.kind == kind } }
}

// MARK: File shape

/// A list written once per language. Both are read, whatever the language of the app.
struct LangLists: Decodable {
    var fr: [String]
    var en: [String]
    var all: [String] { fr + en }

    init(fr: [String] = [], en: [String] = []) {
        self.fr = fr
        self.en = en
    }

    private enum CodingKeys: String, CodingKey { case fr, en }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        fr = try container.decodeIfPresent([String].self, forKey: .fr) ?? []
        en = try container.decodeIfPresent([String].self, forKey: .en) ?? []
    }
}

private struct BankFile: Decodable {
    let schemaVersion: Int
    let bankVersion: Int
    let lightWords: LangLists
    let courtesy: LangLists
    let goalLeads: LangLists
    let about: LangLists
    let days: DaysDTO
    let durations: DurationsDTO
    let quantityUnits: LangLists
    let groceryWords: LangLists
    let payloadStrip: LangLists
    let shoppingArticles: LangLists
    let containerPrepositions: LangLists
    let trailingConnectors: LangLists
    let intents: [IntentDTO]
    let situations: SituationsDTO
    let ambiguous: [AmbiguousDTO]
    let examples: [ExampleDTO]
    let chips: [ChipDTO]

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case bankVersion = "bank_version"
        case lightWords = "light_words"
        case courtesy
        case goalLeads = "goal_leads"
        case about, days, durations
        case quantityUnits = "quantity_units"
        case groceryWords = "grocery_words"
        case payloadStrip = "payload_strip"
        case shoppingArticles = "shopping_articles"
        case containerPrepositions = "container_prepositions"
        case trailingConnectors = "trailing_connectors"
        case intents, situations, ambiguous, examples, chips
    }
}

private struct SituationsDTO: Decodable {
    let tired: LangLists
    let shortOnTime: LangLists
    let unexpected: LangLists
    let timeLeftBefore: LangLists
    let timeLeftAfter: LangLists
    let denials: LangLists
    let fillers: LangLists
    let orders: LangLists
    let clauseOrders: LangLists
    let adaptVerbs: LangLists
    let moveVerbs: LangLists
    let moveObjects: LangLists
    let dutyLeads: LangLists
    let hypotheticals: LangLists
    let joiners: LangLists

    private enum CodingKeys: String, CodingKey {
        case tired, shortOnTime, unexpected, denials, fillers, orders, hypotheticals, joiners
        case timeLeftBefore = "time_left_before"
        case timeLeftAfter = "time_left_after"
        case clauseOrders = "clause_orders"
        case adaptVerbs = "adapt_verbs"
        case moveVerbs = "move_verbs"
        case moveObjects = "move_objects"
        case dutyLeads = "duty_leads"
    }
}

private struct DaysDTO: Decodable {
    let today: LangLists
    let tomorrow: LangLists
    let dayAfterTomorrow: LangLists
    let weekdays: [String: LangLists]
    let prefixes: [String]
    let suffixes: [String]
}

private struct DurationsDTO: Decodable {
    struct Phrase: Decodable {
        let minutes: Int
        let fr: [String]
        let en: [String]
    }
    let phrases: [Phrase]
    let prefixes: [String]
}

private struct IntentDTO: Decodable {
    let id: String
    let phrases: LangLists
    let phrasesWithDay: LangLists
    let leads: LangLists
    let weakLeads: LangLists
    let groceryLeads: LangLists
    let genericLeads: LangLists
    let containers: LangLists
    let containerAsLead: Bool?

    private enum CodingKeys: String, CodingKey {
        case id, phrases, leads, containers
        case phrasesWithDay = "phrases_with_day"
        case weakLeads = "weak_leads"
        case groceryLeads = "grocery_leads"
        case genericLeads = "generic_leads"
        case containerAsLead = "container_as_lead"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        phrases = try c.decodeIfPresent(LangLists.self, forKey: .phrases) ?? LangLists()
        phrasesWithDay = try c.decodeIfPresent(LangLists.self, forKey: .phrasesWithDay) ?? LangLists()
        leads = try c.decodeIfPresent(LangLists.self, forKey: .leads) ?? LangLists()
        weakLeads = try c.decodeIfPresent(LangLists.self, forKey: .weakLeads) ?? LangLists()
        groceryLeads = try c.decodeIfPresent(LangLists.self, forKey: .groceryLeads) ?? LangLists()
        genericLeads = try c.decodeIfPresent(LangLists.self, forKey: .genericLeads) ?? LangLists()
        containers = try c.decodeIfPresent(LangLists.self, forKey: .containers) ?? LangLists()
        containerAsLead = try c.decodeIfPresent(Bool.self, forKey: .containerAsLead)
    }
}

private struct AmbiguousDTO: Decodable {
    let phrases: LangLists
    let questionKey: String
    let options: [String]

    private enum CodingKeys: String, CodingKey {
        case phrases, options
        case questionKey = "question_key"
    }
}

private struct ExampleDTO: Decodable {
    let kind: String
    let fr: String
    let en: String
}

private struct ChipDTO: Decodable {
    let id: String
    let kind: String
    let fr: String
    let en: String
}
