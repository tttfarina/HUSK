import Foundation

/// What must never leave the phone. Applied on the device BEFORE anything is sent: the sentence typed, the tasks put in
/// the context and the earlier turns. When something is found, that piece stays local (a task or a turn is left out,
/// a sentence is answered locally with a short honest note).
///
/// Rules (same family as the backend's content filter, plus what the backend cannot know): no e-mail, no link, no
/// phone or card number, no postal address, no health data, no name of the person, no control characters. This is a
/// safety net made of closed lists, not a promise of perfect detection: the context is also kept minimal on purpose.
public struct SensitiveDataFilter: Sendable {
    public enum Finding: Equatable, Sendable {
        case unsafeCharacters
        case email
        case link
        case phoneNumber
        case longNumber
        case address
        case health
        case personalName
    }

    private let protectedTokens: Set<String>

    /// `protectedNames`: the name of the person (and any other name that must never be sent). Compared word by word,
    /// without accents or case.
    public init(protectedNames: [String] = []) {
        var tokens = Set<String>()
        for name in protectedNames {
            for word in Self.words(Self.fold(name)) where word.count >= 2 { tokens.insert(word) }
        }
        self.protectedTokens = tokens
    }

    /// The first thing found, or nil when the text is fine to send.
    public func finding(in text: String) -> Finding? {
        if Self.hasUnsafeCharacters(text) { return .unsafeCharacters }
        if Self.containsEmail(text) { return .email }
        if Self.containsLink(text) { return .link }
        if Self.containsPhoneNumber(text) { return .phoneNumber }
        if Self.containsLongDigits(text) { return .longNumber }
        let folded = Self.fold(text)
        if Self.containsAddress(text, folded: folded) { return .address }
        let words = Self.words(folded)
        if Self.containsHealth(words, folded: folded) { return .health }
        if !protectedTokens.isEmpty, !protectedTokens.isDisjoint(with: words) { return .personalName }
        if Self.introducesName(folded) { return .personalName }
        return nil
    }

    public func isClean(_ text: String) -> Bool { finding(in: text) == nil }

    // MARK: Output (what the server sends back is also shown, so it gets the same basic checks)

    /// A text to show must hold no control character, e-mail, link or number. Health and names are not looked for
    /// here: the answer only repeats what was sent.
    public static func isSafeToShow(_ text: String) -> Bool {
        !hasUnsafeCharacters(text) && !containsEmail(text) && !containsLink(text) && !containsPhoneNumber(text)
    }

    // MARK: Cleaning

    /// Line breaks unified, invisible and control characters removed, spaces collapsed per line, at most one empty line.
    public static func tidy(_ text: String) -> String {
        let unified = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var view = String.UnicodeScalarView()
        view.append(contentsOf: unified.unicodeScalars.filter { $0 == "\n" || $0 == "\t" || !isUnsafe($0) })
        let lines = String(view).components(separatedBy: "\n")
            .map { $0.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ") }
        // No more than one empty line in a row.
        var result: [String] = []
        for line in lines {
            if line.isEmpty, result.last?.isEmpty == true { continue }
            result.append(line)
        }
        return result.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// One line, spaces collapsed, cut at `limit` characters (never in the middle of a character).
    public static func singleLine(_ text: String, limit: Int) -> String {
        let collapsed = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        guard collapsed.count > limit else { return collapsed }
        return String(collapsed.prefix(limit)).trimmingCharacters(in: .whitespaces)
    }

    // MARK: Control characters

    /// U+0000-0008, U+000B-001F, U+007F-009F, zero-width and bidirectional controls, U+2028/2029, U+FEFF.
    static func isUnsafe(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x00...0x08, 0x0B...0x1F, 0x7F...0x9F, 0x200B...0x200F, 0x2028...0x2029, 0x202A...0x202E,
             0x2060...0x2069, 0xFEFF:
            return true
        default:
            return false
        }
    }

    static func hasUnsafeCharacters(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isUnsafe)
    }

    // MARK: E-mail, link, numbers

    private static let emailRegex = try? NSRegularExpression(pattern: #"[^\s@]+@[^\s@]+\.[^\s@]+"#)

    static func containsEmail(_ text: String) -> Bool {
        matches(emailRegex, text)
    }

    private static let topLevelDomains =
        "com|net|org|fr|io|app|dev|co|me|ly|xyz|ru|cn|tk|info|biz|eu|de|uk|us|ch|be|it|es|ai|gg|to|cc|tv|link|click|site|online|shop|top|pro|live|store|tech|page|ws|su"
    private static let schemeRegex =
        try? NSRegularExpression(pattern: #"\b(?:https?|ftp|file|mailto|javascript|tel|sms):"#, options: .caseInsensitive)
    private static let domainRegex = try? NSRegularExpression(
        pattern: #"\b[a-z0-9][a-z0-9-]{0,62}\.(?:"# + topLevelDomains + #")\b"#, options: .caseInsensitive)
    private static let wwwRegex = try? NSRegularExpression(pattern: #"\bwww\."#, options: .caseInsensitive)
    private static let htmlRegex = try? NSRegularExpression(pattern: #"</?[a-z!]"#, options: .caseInsensitive)

    static func containsLink(_ text: String) -> Bool {
        matches(schemeRegex, text) || matches(wwwRegex, text) || matches(domainRegex, text)
            || text.contains("](") || matches(htmlRegex, text)
    }

    /// Digits separated by one space, dot, hyphen, parenthesis or plus, nine or more in a row. A date ("2026-12-25",
    /// "15/12/2026") is not a phone number. Same walk as the backend (`containsPhoneNumber`).
    static func containsPhoneNumber(_ text: String) -> Bool {
        var digits = 0
        var lastSimple = false
        for character in text.unicodeScalars {
            switch character {
            case "0"..."9":
                digits += 1
                lastSimple = false
            case " ", ".", "-":
                if lastSimple {
                    if digits >= 9 { return true }
                    digits = 0
                }
                lastSimple = true
            case "(", ")", "+":
                lastSimple = false
            default:
                if digits >= 9 { return true }
                digits = 0
                lastSimple = false
            }
        }
        return digits >= 9
    }

    /// Seven or more digits in a row (card, account, social security number...), or a chain of short groups
    /// ("4970 1012 3456 7890") of fourteen digits or more. A date has eight digits at most: it passes.
    static func containsLongDigits(_ text: String) -> Bool {
        var run = 0
        var chainDigits = 0
        var chainGroups = 0
        var lastWasDigit = false
        var scalars = Array(text.unicodeScalars)
        scalars.append(" ")
        for scalar in scalars {
            if scalar.value >= 0x30 && scalar.value <= 0x39 {
                run += 1
                if run >= 7 { return true }
                lastWasDigit = true
                continue
            }
            if run > 0 {
                if run <= 4 {
                    chainDigits += run
                    chainGroups += 1
                } else {
                    chainDigits = 0
                    chainGroups = 0
                }
                if chainGroups >= 3, chainDigits >= 14 { return true }
                run = 0
            }
            let isSeparator = scalar == " " || scalar == "-"
            if !(isSeparator && lastWasDigit) {
                chainDigits = 0
                chainGroups = 0
            }
            lastWasDigit = false
        }
        return false
    }

    // MARK: Address

    private static let streetWords =
        "rue|avenue|av|boulevard|bd|chemin|impasse|allee|quai|street|road|rd|lane|blvd"
    private static let numberedStreet = try? NSRegularExpression(
        pattern: #"\b\d{1,4}\s*(?:bis|ter)?[,\s]+(?:"# + streetWords + #")\b"#, options: .caseInsensitive)
    private static let namedStreet = try? NSRegularExpression(
        pattern: #"\b(?:rue|avenue|boulevard|impasse|chemin|allee)\s+(?:de|du|des|d|la|le|l)\b"#,
        options: .caseInsensitive)
    private static let postalCity = try? NSRegularExpression(pattern: #"\b\d{5}\s+\p{Lu}\p{L}+"#)
    private static let addressLeads = [
        "mon adresse", "j habite", "j'habite", "ma rue", "my address", "i live at", "i live in", "my street",
        "mon code postal", "my postcode", "my zip"
    ]

    static func containsAddress(_ text: String, folded: String) -> Bool {
        let flat = folded.replacingOccurrences(of: "'", with: " ").replacingOccurrences(of: "\u{2019}", with: " ")
        return matches(numberedStreet, flat) || matches(namedStreet, flat) || matches(postalCity, text)
            || addressLeads.contains { flat.contains($0.replacingOccurrences(of: "'", with: " ")) }
    }

    // MARK: Health

    /// Whole words of a health condition or treatment (folded: no accent, no case).
    private static let healthWords: Set<String> = [
        "cancer", "vih", "sida", "hiv", "diabete", "diabetes", "diabetique", "insuline", "insulin", "asthme", "asthma",
        "epilepsie", "epilepsy", "handicap", "disability", "burnout", "migraine", "migraines", "tdah", "adhd", "autisme",
        "autism", "bipolaire", "bipolar", "schizophrenie", "anorexie", "boulimie", "hepatite", "tumeur", "tumor",
        "avc", "covid", "enceinte", "pregnant", "ivg", "chimio", "chemo", "radiotherapie", "dialyse", "dialysis"
    ]
    /// Beginnings of words (folded) that name a condition, a treatment or a medical file.
    private static let healthPrefixes = [
        "medicament", "ordonnance", "diagnos", "maladie", "depress", "deprim", "anxiolyt", "antidepress", "psychiatr",
        "psycholog", "therapi", "therapeut", "symptom", "chimiotherap", "chemotherap", "grossesse", "pregnan",
        "prescription", "medication", "illness", "disease", "chirurg", "surgery", "allergi", "allergy", "handicap",
        "hospitalis", "contracept", "overdose"
    ]
    private static let healthPhrases = [
        " burn out ", "tension arterielle", "blood pressure", "prise de sang", "blood test", " mal de ", "sante mentale",
        "mental health", "problemes de sante", "health issue", "health problem", "etat de sante"
    ]

    static func containsHealth(_ words: [String], folded: String) -> Bool {
        for word in words {
            if healthWords.contains(word) { return true }
            if healthPrefixes.contains(where: { word.hasPrefix($0) }) { return true }
        }
        let flat = " " + folded + " "
        return healthPhrases.contains { flat.contains($0) }
    }

    // MARK: Names

    private static let nameIntroductions = [
        "je m appelle", "mon nom est", "mon prenom est", "my name is", "i am called", "mon nom de famille"
    ]

    static func introducesName(_ folded: String) -> Bool {
        let flat = " " + folded.replacingOccurrences(of: "\u{2019}", with: "'") + " "
        let spaced = flat.replacingOccurrences(of: "'", with: " ")
        return nameIntroductions.contains { spaced.contains(" " + $0.replacingOccurrences(of: "'", with: " ")) }
    }

    // MARK: Helpers

    /// Lowercase, no accent.
    static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .lowercased()
    }

    /// Words made of letters and digits.
    static func words(_ folded: String) -> [String] {
        folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    private static func matches(_ regex: NSRegularExpression?, _ text: String) -> Bool {
        guard let regex else { return false }
        let range = NSRange(text.startIndex..., in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }
}
