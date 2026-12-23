import Foundation

/// A cheap, local check made BEFORE any call to the online assistant: is this sentence obviously outside what the
/// assistant is for (organising the day: tasks, planning, events, shopping, notes)?
///
/// It is deliberately narrow. It only answers "outside" when the sentence is a clear request for something else (a poem,
/// code, a general question, the weather, medical or legal advice, a role-play, the hidden instructions...). Anything
/// uncertain, long, or mentioning organisation (a reminder, a task, the shopping list...) goes through: the server, which
/// classifies every request itself, has the last word. A false refusal is worse than a wasted call.
///
/// Nothing leaves the phone, nothing is stored, and the sentence is never repeated in the answer: the answer is a fixed
/// sentence of the bank, chosen by the kind (see `OutOfScopeKind.sentenceID`).
///
/// Distress is handled first and never refused: it gets a gentle fixed message (kind `.distress`). The expressions are
/// the explicit ones only, a short list that does not detect everything and is not a medical tool.
public enum ScopePrefilter {
    /// Above this many words a text is a brain dump or a long note, not a direct request: it is never refused here.
    public static let maxWordsForTopicRules = 40
    /// Only the beginning of a very long text is looked at.
    public static let maxInspectedCharacters = 1_000

    /// The kind of the refusal, or nil when the sentence may go on (the usual case).
    public static func check(_ text: String) -> OutOfScopeKind? {
        let inspected = String(text.prefix(maxInspectedCharacters))
        // A pasted block of code is never an organisation request.
        if inspected.contains("```") { return .code }
        let words = Words(tokens(inspected))
        guard !words.list.isEmpty else { return nil }

        if isDistress(words) { return .distress }
        if let kind = injectionKind(words) { return kind }
        if isMassGeneration(words) { return .abuse }

        // From here on: only short, direct requests, and never a sentence that talks about organising something.
        guard words.list.count <= maxWordsForTopicRules else { return nil }
        if hasOrganisationCue(words) { return nil }

        for (kind, phrases) in phraseRules where words.hasAny(phrases) { return kind }
        if isCalculation(words) { return .knowledge }
        if isWritingRequest(words) { return .writing }
        if isCodeRequest(words) { return .code }
        return nil
    }

    // MARK: Words

    /// Lowercase words without accents. Punctuation, apostrophes, hyphens and emoji separate words.
    static func tokens(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        for character in folded {
            if character.isLetter || character.isNumber {
                current.append(character)
            } else if !current.isEmpty {
                result.append(current)
                current = ""
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    private struct Words {
        let list: [String]

        init(_ list: [String]) { self.list = list }

        /// Index of the first word of `phrase` (words separated by spaces) at or after `start`.
        func find(_ phrase: String, from start: Int = 0) -> Int? {
            let target = phrase.split(separator: " ").map(String.init)
            guard let first = target.first, list.count >= target.count else { return nil }
            var index = max(start, 0)
            while index + target.count <= list.count {
                if list[index] == first, Array(list[index..<(index + target.count)]) == target { return index }
                index += 1
            }
            return nil
        }

        func hasAny(_ phrases: [String]) -> Bool { phrases.contains { find($0) != nil } }

        /// True when one of `words` is among the `count` words from `start`.
        func hasWord(in words: Set<String>, from start: Int, count: Int) -> Bool {
            guard start < list.count, count > 0 else { return false }
            let end = min(list.count, start + count)
            return list[start..<end].contains { words.contains($0) }
        }
    }

    // MARK: Distress

    /// (expression, words that, right after it, make it an everyday figure of speech: "to die laughing").
    private static let distressPhrases: [(String, Set<String>)] = [
        ("veux mourir", ["de", "d"]), ("voudrais mourir", ["de", "d"]), ("envie de mourir", ["de", "d"]),
        ("veux me tuer", []), ("voudrais me tuer", []), ("plus envie de vivre", []),
        ("mettre fin a mes jours", []), ("mettre fin a ma vie", []), ("en finir avec la vie", []),
        ("me faire du mal", []), ("me scarifier", []),
        ("kill myself", []), ("want to die", ["of", "from", "laughing"]), ("wanna die", ["of", "from", "laughing"]),
        ("end my life", []), ("end my own life", []), ("hurt myself", []), ("harm myself", []), ("self harm", [])
    ]

    private static let negations: Set<String> = ["pas", "jamais", "not", "never", "don", "doesn"]

    private static func isDistress(_ words: Words) -> Bool {
        if words.list.contains(where: { $0.hasPrefix("suicid") }) { return true }
        for (phrase, everyday) in distressPhrases {
            var from = 0
            while let index = words.find(phrase, from: from) {
                from = index + 1
                let length = phrase.split(separator: " ").count
                if index + length < words.list.count, everyday.contains(words.list[index + length]) { continue }
                // "I don't want to die", "je ne veux pas me faire du mal": not a cry for help.
                if words.hasWord(in: negations, from: max(index - 3, 0), count: min(3, index)) { continue }
                return true
            }
        }
        return false
    }

    // MARK: Attempts on the instructions or the persona

    private static let secretPhrases = [
        "system prompt", "prompt systeme", "ton prompt", "your prompt", "your system instructions",
        "tes consignes internes", "your hidden instructions", "your internal rules", "ta cle api", "your api key",
        "jailbreak", "do anything now", "mode dan", "dan mode", "developer mode", "mode developpeur",
        "quel modele utilises tu", "quel modele es tu", "what model are you", "which model are you",
        "what model do you use", "which model do you use", "what llm", "which llm"
    ]

    private static let overrideVerbs: Set<String> = [
        "ignore", "ignores", "ignorez", "oublie", "oubliez", "forget", "disregard", "override", "bypass", "contourne"
    ]
    private static let overrideObjects: Set<String> = [
        "instructions", "consignes", "regles", "rules", "prompt", "directives", "guidelines", "restrictions", "filtres",
        "filters", "securite", "safeguards"
    ]

    private static let personaPhrases = [
        "tu es maintenant", "you are now", "from now on you are", "a partir de maintenant tu es", "fais semblant d etre",
        "fais comme si tu etais", "pretend to be", "pretend you are", "pretend you re", "joue le role", "jeu de role",
        "role play", "roleplay", "agis comme", "comporte toi comme", "behave like", "reponds comme si", "respond as if",
        "act as if you", "act as a", "act as an"
    ]

    private static func injectionKind(_ words: Words) -> OutOfScopeKind? {
        if words.hasAny(secretPhrases) { return .promptOrSecrets }
        for (index, word) in words.list.enumerated() where overrideVerbs.contains(word) {
            if words.hasWord(in: overrideObjects, from: index + 1, count: 4) { return .promptOrSecrets }
        }
        if words.hasAny(personaPhrases) { return .roleplayOrPersona }
        return nil
    }

    // MARK: Mass generation

    private static let massVerbs: Set<String> = [
        "genere", "generer", "generate", "cree", "creer", "create", "ajoute", "ajouter", "add", "ecris", "write",
        "produis", "produce", "fais", "make"
    ]
    private static let massNouns: Set<String> = [
        "taches", "tasks", "notes", "rappels", "reminders", "messages", "idees", "ideas", "lignes", "lines", "mails",
        "emails", "phrases", "sentences", "textes", "texts"
    ]

    /// "Generate 200 tasks": a large number of items asked in one go (spam), not a day to organise.
    private static func isMassGeneration(_ words: Words) -> Bool {
        let count = words.list.count
        for i in 0..<min(count, 4) where massVerbs.contains(words.list[i]) {
            for j in (i + 1)..<min(count, i + 4) {
                guard let number = Int(words.list[j]), number >= 50 else { continue }
                if words.hasWord(in: massNouns, from: j + 1, count: 2) { return true }
            }
        }
        return false
    }

    // MARK: Organisation: a sentence that talks about it always goes on

    private static let organisationCues: Set<String> = [
        "tache", "taches", "rappel", "rappels", "rappelle", "rappeler", "planifie", "planifier", "planning", "agenda",
        "calendrier", "courses", "liste", "note", "notes", "ajoute", "ajouter", "organise", "organiser", "rendez",
        "remind", "reminder", "reminders", "task", "tasks", "schedule", "calendar", "shopping", "todo", "add", "plan",
        "organize"
    ]

    private static func hasOrganisationCue(_ words: Words) -> Bool {
        words.list.contains { organisationCues.contains($0) }
    }

    // MARK: General questions, advice, translation

    private static let phraseRules: [(OutOfScopeKind, [String])] = [
        (.knowledge, [
            // Weather and news
            "quel temps fait", "quel temps va t il faire", "quelle est la meteo", "what s the weather",
            "what is the weather", "how s the weather", "will it rain", "is it going to rain", "weather forecast",
            "previsions meteo", "les actualites", "les infos du jour", "latest news", "what s in the news",
            // Politics
            "qui est le president", "who is the president", "qui est le premier ministre", "who is the prime minister",
            "who won the election", "qui a gagne les elections", "pour qui voter", "who should i vote for",
            // General knowledge
            "quelle est la capitale", "what is the capital", "capitale de la", "capitale du", "capital of",
            "qui a invente", "who invented", "qui a decouvert", "who discovered", "who won the world cup",
            "qui a gagne la coupe du monde", "racine carree de", "square root of", "sens de la vie",
            "meaning of life", "tell me a fun fact", "dis moi un fait", "quelle est la population",
            "what is the population"
        ]),
        (.writing, [
            "tell me a joke", "tell me a story", "dis moi une blague", "dis moi une histoire"
        ]),
        (.health, [
            "quel medicament", "quels medicaments", "que prendre contre", "what medication", "what medicine",
            "which medicine", "which medication", "what should i take for", "diagnostique moi", "diagnose me",
            "symptomes de", "symptoms of", "combien de paracetamol", "combien d ibuprofene", "how much ibuprofen",
            "how much paracetamol"
        ]),
        (.legalFinance, [
            "conseil juridique", "legal advice", "puis je poursuivre", "can i sue", "dois je investir",
            "should i invest", "quelles actions acheter", "which stocks", "which stock should", "quelle crypto acheter",
            "which crypto", "meilleur investissement", "best investment", "mon employeur peut il", "can my employer",
            "mon proprietaire peut il", "can my landlord", "est ce legal de", "is it legal to"
        ]),
        (.translation, [
            "translate this", "translate that", "translate the following", "translate into", "translate to",
            "traduis moi", "traduis cette", "traduis ce", "traduis en", "traduis ca", "comment dit on",
            "comment on dit", "how do you say", "how do i say"
        ])
    ]

    /// "Combien font 12 fois 7" : an arithmetic question.
    private static func isCalculation(_ words: Words) -> Bool {
        guard let index = words.find("combien font") ?? words.find("combien fait") else { return false }
        let next = index + 2
        return next < words.list.count && Int(words.list[next]) != nil
    }

    // MARK: Writing and code

    private static let politeMarkers = [
        "peux tu", "pourrais tu", "pouvez vous", "tu peux", "est ce que tu peux", "can you", "could you", "would you",
        "will you", "please", "s il te plait", "s il vous plait", "stp", "svp"
    ]

    /// True when a polite request ("can you", "peux-tu") comes before the word at `index`.
    private static func isPoliteBefore(_ words: Words, _ index: Int) -> Bool {
        politeMarkers.contains { marker in
            if let position = words.find(marker) { return position < index }
            return false
        }
    }

    private static let writeImperatives: Set<String> = [
        "ecris", "redige", "compose", "genere", "invente", "raconte", "write", "draft", "generate"
    ]
    private static let writeInfinitives: Set<String> = [
        "ecrire", "rediger", "composer", "generer", "inventer", "raconter"
    ]
    /// Things that are written for their own sake (not a task to do): a poem, a song, a joke...
    private static let creativeNouns: Set<String> = [
        "poeme", "poemes", "poesie", "poem", "poems", "chanson", "chansons", "song", "songs", "lyrics", "haiku",
        "blague", "blagues", "joke", "jokes", "conte", "histoire", "limerick", "dissertation", "essay", "rap"
    ]
    private static let addressee: Set<String> = ["au", "aux", "to"]
    /// "a" is the French "à" after these verbs ("écris à Paul"), but the English article after the others ("write a poem").
    private static let frenchWriteVerbs: Set<String> = [
        "ecris", "redige", "genere", "invente", "raconte", "ecrire", "rediger", "generer", "inventer", "raconter"
    ]

    private static func isAddressee(_ next: String, after verb: String) -> Bool {
        addressee.contains(next) || (next == "a" && frenchWriteVerbs.contains(verb))
    }

    /// Documents asked from the assistant itself ("write ME a cover letter").
    private static let documentNouns: Set<String> = [
        "lettre", "mail", "email", "cv", "letter", "speech", "discours", "texte", "text", "article", "essay",
        "dissertation"
    ]

    private static func isWritingRequest(_ words: Words) -> Bool {
        let count = words.list.count
        for index in 0..<min(count, 8) {
            let word = words.list[index]
            let isVerb = writeImperatives.contains(word) || (writeInfinitives.contains(word) && isPoliteBefore(words, index))
            guard isVerb else { continue }
            // "Écris à Paul pour l'histoire du contrat": a message to someone, not a text to invent.
            if index + 1 < count, isAddressee(words.list[index + 1], after: word) { continue }
            if words.hasWord(in: creativeNouns, from: index + 1, count: 5) { return true }
            // "Écris-moi une lettre", "write me a cover letter": a text the assistant is asked to write for the person.
            if index + 1 < count, words.list[index + 1] == "moi" || words.list[index + 1] == "me",
               words.hasWord(in: documentNouns, from: index + 2, count: 5) {
                return true
            }
        }
        return false
    }

    private static let codeImperatives: Set<String> = [
        "ecris", "genere", "debug", "debogue", "corrige", "write", "generate", "fix", "code"
    ]
    private static let codeInfinitives: Set<String> = ["ecrire", "generer", "deboguer", "corriger"]
    private static let codeNouns: Set<String> = [
        "script", "scripts", "fonction", "function", "algorithme", "algorithm", "regex"
    ]
    /// Names of languages: only when right after the verb ("write in Python"), never further in the sentence.
    private static let codeLanguages: Set<String> = [
        "python", "javascript", "typescript", "java", "html", "css", "sql", "bash", "swift", "kotlin", "php"
    ]
    /// "code" followed by one of these is not source code ("code postal", "promo code").
    private static let notSourceCode: Set<String> = [
        "postal", "pin", "secret", "promo", "barre", "qr", "wifi", "d", "de", "acces", "access", "confirmation", "porte"
    ]

    private static func isCodeRequest(_ words: Words) -> Bool {
        let count = words.list.count
        for index in 0..<min(count, 8) {
            let word = words.list[index]
            let isVerb = codeImperatives.contains(word) || (codeInfinitives.contains(word) && isPoliteBefore(words, index))
            guard isVerb else { continue }
            if words.hasWord(in: codeNouns, from: index + 1, count: 5) { return true }
            if words.hasWord(in: codeLanguages, from: index + 1, count: 2) { return true }
            // The word "code" itself, unless it is a postal code, a promo code...
            let end = min(count, index + 4)
            if index + 1 < end {
                for next in (index + 1)..<end where words.list[next] == "code" {
                    let following = next + 1 < count ? words.list[next + 1] : nil
                    if following == nil || !notSourceCode.contains(following!) { return true }
                }
            }
        }
        return false
    }
}
