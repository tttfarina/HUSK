import Foundation

/// Every number of the engine, in thousandths (integers only: no floating point in any score).
/// A copy of CONSTANTS and REFINE_CONSTANTS of backend/src/completion (engine.ts, refine.ts, normalize.ts).
/// The test `testConstantsMatchTheReferenceEngine` compares this list with the shared test cases.
public enum CompletionConstants {
    // Weight of a term of an entry, by source.
    static let termKeyword = 1000
    static let termSynonym = 900
    static let termTextWord = 600
    // Multiplier by kind of match.
    static let matchExact = 1000
    static let matchPrefix = 850
    static let matchFuzzy = 700
    static let matchFuzzyPrefix = 600
    static let minPrefixLength = 2
    static let minFuzzyPrefixLength = 4
    // An unmatched word of the query counts for unmatchedNum / unmatchedDen of a word.
    static let unmatchedNum = 1
    static let unmatchedDen = 2
    static let minMatch = 400
    // Weights of the final score (percent, sum 100).
    static let weightMatch = 70
    static let weightPopularity = 15
    static let weightProfile = 10
    static let weightRecent = 5
    static let fitNeutral = 500
    static let fitYes = 1000
    static let fitNo = 0
    // Diversity penalties.
    static let diversitySameSubtheme = 300
    static let diversitySameFamily = 60
    public static let maxResults = 5
    /// The best match must reach this level for a local completion.
    public static let localThreshold = 600
    static let ambiguityMargin = 100
    static let ambiguityMinFamilies = 3
    static let ambiguityMinEntriesPerFamily = 2
    static let maxClarificationOptions = 4
    // Refinement.
    static let signalPoints = 1000
    static let recentFamilyPoints = 500
    static let priorFactor = 10
    static let maxExtraTokens = 3
    static let fuzzyMinLength = 5
    static let maxPlanProposals = 6
    // Normalisation.
    public static let maxInputChars = 200
    public static let maxQueryTokens = 6
    /// Same limit as the request of the backend (UTF-16 units).
    public static let maxTextChars = 1000
    /// Words must total at least this many letters before any cache or selector step.
    public static let minSelectorChars = 4
    /// Closed tree: at most this many questions before a precise result.
    public static let maxQuestions = 3
    public static let recentIDsUsed = 20

    /// Name used by the shared test cases -> value.
    static let all: [String: Int] = [
        "TERM_KEYWORD": termKeyword, "TERM_SYNONYM": termSynonym, "TERM_TEXT_WORD": termTextWord,
        "MATCH_EXACT": matchExact, "MATCH_PREFIX": matchPrefix, "MATCH_FUZZY": matchFuzzy,
        "MATCH_FUZZY_PREFIX": matchFuzzyPrefix, "MIN_PREFIX_LEN": minPrefixLength,
        "MIN_FUZZY_PREFIX_LEN": minFuzzyPrefixLength, "UNMATCHED_NUM": unmatchedNum, "UNMATCHED_DEN": unmatchedDen,
        "MIN_MATCH": minMatch, "W_MATCH": weightMatch, "W_POPULARITY": weightPopularity, "W_PROFILE": weightProfile,
        "W_RECENT": weightRecent, "FIT_NEUTRAL": fitNeutral, "FIT_YES": fitYes, "FIT_NO": fitNo,
        "DIV_SAME_SUBTHEME": diversitySameSubtheme, "DIV_SAME_FAMILY": diversitySameFamily,
        "MAX_RESULTS": maxResults, "LOCAL_THRESHOLD": localThreshold, "AMBIGUITY_MARGIN": ambiguityMargin,
        "AMBIGUITY_MIN_FAMILIES": ambiguityMinFamilies,
        "AMBIGUITY_MIN_ENTRIES_PER_FAMILY": ambiguityMinEntriesPerFamily,
        "MAX_CLARIFICATION_OPTIONS": maxClarificationOptions, "SIGNAL_POINTS": signalPoints,
        "RECENT_FAMILY_POINTS": recentFamilyPoints, "PRIOR_FACTOR": priorFactor, "MAX_EXTRA_TOKENS": maxExtraTokens,
        "FUZZY_MIN_LEN": fuzzyMinLength, "MAX_PLAN_PROPOSALS": maxPlanProposals,
        "MAX_INPUT_CHARS": maxInputChars, "MAX_QUERY_TOKENS": maxQueryTokens
    ]
}

/// Text normalisation, identical to backend/src/completion/normalize.ts.
/// Case, accents, plural `s`, punctuation and emoji do not matter. Everything is ASCII afterwards.
public enum CompletionText {
    private static let stopwordList = """
    je tu il elle on nous vous ils elles me te se ne ce ca cela ces cet cette
    mon ma mes ton ta tes son sa ses notre nos votre vos leur leurs
    le la les un une des du de au aux en et ou pour avec sur dans par que qui quoi
    est suis es sommes sont ai as avons ont etre avoir
    aimerais aimerai aimer voudrais voudrai veux veut vouloir souhaite souhaiterais souhaiter envie besoin sens faut dois doit peux peut pourrais pourrait
    faire aller
    the an of to and in on for with is am are be would like want wish need that this it its can could should
    my mine we you your
    do make get go have
    """

    /// Words that carry no meaning (pronouns, articles, "I'd like", "faire", "do"...).
    public static let stopwords: Set<String> = Set(stopwordList.split(whereSeparator: \.isWhitespace).map(String.init))

    /// Folding: canonical decomposition, diacritical marks (U+0300 to U+036F) removed, lowercase, `oe` / `ae`
    /// ligatures expanded, then every character outside [a-z0-9] becomes a separator (emoji, apostrophes,
    /// hyphens and non-Latin alphabets disappear). Words are joined by one space, no space at the ends.
    public static func fold(_ input: String) -> String {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(input.utf8.count)
        var pendingSeparator = false

        func emit(_ byte: UInt8) {
            if pendingSeparator, !bytes.isEmpty { bytes.append(0x20) }
            pendingSeparator = false
            bytes.append(byte)
        }

        for scalar in input.decomposedStringWithCanonicalMapping.unicodeScalars {
            if (0x0300...0x036F).contains(scalar.value) { continue }
            for lower in String(scalar).lowercased().unicodeScalars {
                switch lower.value {
                case 0x61...0x7A, 0x30...0x39:
                    emit(UInt8(lower.value))
                case 0x153:   // oe ligature
                    emit(0x6F); emit(0x65)
                case 0xE6:    // ae ligature
                    emit(0x61); emit(0x65)
                default:
                    pendingSeparator = true
                }
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Same plural rule on both sides (query and index): `s` removed from words of 4+ letters (not `ss`, not `us`),
    /// else `x` removed from words of 5+ letters.
    public static func stem(_ word: String) -> String {
        let count = word.utf8.count
        if count >= 4, word.hasSuffix("s"), !word.hasSuffix("ss"), !word.hasSuffix("us") { return String(word.dropLast()) }
        if count >= 5, word.hasSuffix("x") { return String(word.dropLast()) }
        return word
    }

    /// Meaningful words: folded, one-letter words and stopwords removed, plural simplified.
    public static func tokenize(_ input: String) -> [String] {
        let folded = fold(input)
        if folded.isEmpty { return [] }
        var result: [String] = []
        for word in folded.split(separator: " ") {
            let w = String(word)
            if w.utf8.count < 2 || stopwords.contains(w) { continue }
            result.append(stem(w))
        }
        return result
    }

    /// The words of a query: only the last 200 characters (UTF-16 units) are read, then the last 6 words kept.
    public static func queryTokens(_ input: String) -> [String] {
        let units = input.utf16
        let tail: String
        if units.count > CompletionConstants.maxInputChars {
            tail = String(decoding: Array(units.suffix(CompletionConstants.maxInputChars)), as: UTF16.self)
        } else {
            tail = input
        }
        let words = tokenize(tail)
        return words.count > CompletionConstants.maxQueryTokens
            ? Array(words.suffix(CompletionConstants.maxQueryTokens))
            : words
    }

    /// Optimal string alignment distance (insert, delete, substitute, swap of two neighbours).
    /// Returns `max + 1` as soon as the bound is exceeded.
    public static func editDistance(_ a: String, _ b: String, max: Int) -> Int {
        editDistance(Array(a.utf16), Array(b.utf16), max: max)
    }

    static func editDistance<C: Equatable>(_ a: [C], _ b: [C], max: Int) -> Int {
        if a == b { return 0 }
        if abs(a.count - b.count) > max { return max + 1 }
        let n = a.count
        let m = b.count
        var previous2 = [Int](repeating: 0, count: m + 1)
        var previous = Array(0...m)
        for i in stride(from: 1, through: n, by: 1) {
            var current = [Int](repeating: 0, count: m + 1)
            current[0] = i
            for j in stride(from: 1, through: m, by: 1) {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                var value = Swift.min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    value = Swift.min(value, previous2[j - 2] + 1)
                }
                current[j] = value
            }
            previous2 = previous
            previous = current
        }
        return Swift.min(previous[m], max + 1)
    }

    /// Typos tolerated for a typed word of this length: 0 (under 4 letters), 1 (4 to 7), 2 (8 and more).
    static func maxTypos(_ length: Int) -> Int {
        length < 4 ? 0 : (length < 8 ? 1 : 2)
    }
}
