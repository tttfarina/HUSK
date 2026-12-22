import Foundation
import CompletionCore
import TaskCore

// Follow-ups: short sentences that refer to the cards just proposed ("put it on tomorrow", "30 minutes", "not the
// second one", "also add bread"). Closed lists of words, deterministic, no network, no AI.
//
// Safety rules:
// - a follow-up only changes a card that is still waiting (state `pending`); it never approves anything: typing "yes" or
//   "ok" only reminds the person to press "Approve";
// - "remove the second one" leaves the card out of the proposal, it never deletes any data;
// - the text is read as words to compare with the lists, never as a command.

/// Which card of the last proposal a follow-up is about.
public enum CardTarget: Equatable, Sendable {
    /// Every card.
    case all
    /// "The second one": position in the proposal, from 1.
    case index(Int)
    /// "The last one".
    case last
    /// "It", "that one": the only card, or a question when there are several.
    case unspecified
    /// A card already chosen (the answer to a closed question).
    case card(UUID)
}

/// A change asked about one or several cards.
public struct FollowUp: Equatable, Sendable {
    public enum Change: Equatable, Sendable {
        case day(DayReference)
        case minutes(Int)
        /// Leave the card out of the proposal (reversible, nothing is deleted).
        case exclude
    }

    public var change: Change
    public var target: CardTarget

    public init(change: Change, target: CardTarget) {
        self.change = change
        self.target = target
    }
}

/// What a follow-up sentence means.
public enum FollowUpParse: Equatable, Sendable {
    case change(FollowUp)
    /// "Rather in the evening": the cards only keep a day, so the day is asked with closed answers.
    case askDay(CardTarget)
    /// "No", "never mind": the waiting proposal is cancelled (nothing was written).
    case cancelProposal
    /// "Yes", "ok", "approve": never applied by text, the person is pointed to the button.
    case approvalHint
    /// "Also add bread": the rest of the sentence is a new request.
    case addMore(String)
}

public enum FollowUpParser {
    /// Reads a sentence as a follow-up of the last proposal. Nil when it is a new request.
    /// `hasPending`: a proposal is waiting for an answer. Without one, only clear forms ("put it on tomorrow") are read,
    /// so that the person gets a kind answer instead of a wrong card.
    public static func parse(_ text: String, resolver: IntentResolver, hasPending: Bool) -> FollowUpParse? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= IntentResolver.maxCommandLength else { return nil }

        if let rest = removingAlso(trimmed) { return .addMore(rest) }

        let words = CompletionText.fold(trimmed).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return nil }
        if hasPending, approvalPhrases.contains(words.joined(separator: " ")) { return .approvalHint }

        guard let reading = resolver.read(trimmed), !reading.leftover.isEmpty || reading.day != nil || reading.minutes != nil
        else { return nil }

        var target: CardTarget?
        var sawPronoun = false
        var sawNegation = false
        var sawPeriod = false
        for word in reading.leftover {
            if let position = ordinals[word] {
                target = .index(position)
            } else if lastWords.contains(word) {
                target = .last
            } else if allWords.contains(word) {
                target = .all
            } else if pronouns.contains(word) {
                sawPronoun = true
            } else if negations.contains(word) {
                sawNegation = true
            } else if periods.contains(word) {
                sawPeriod = true
            } else if fillers.contains(word) {
                continue
            } else if word.utf8.count <= 2, let number = Int(word), number >= 1 {
                target = .index(number)
            } else {
                return nil
            }
        }

        let hasDayOrDuration = reading.day != nil || reading.minutes != nil
        if !hasPending {
            // Nothing waiting: only a clear reference ("put it on tomorrow", "not the second one") is a follow-up.
            guard hasDayOrDuration || sawNegation, sawPronoun || target != nil else { return nil }
        }

        if sawNegation {
            guard !hasDayOrDuration else { return nil }
            if sawPronoun || target != nil { return .change(FollowUp(change: .exclude, target: target ?? .unspecified)) }
            return .cancelProposal
        }
        if let day = reading.day {
            return .change(FollowUp(change: .day(day), target: target ?? (sawPronoun ? .unspecified : .all)))
        }
        if let minutes = reading.minutes {
            return .change(FollowUp(change: .minutes(minutes), target: target ?? .unspecified))
        }
        if sawPeriod { return .askDay(target ?? .all) }
        return nil
    }

    // MARK: "Also"

    private static let alsoPattern = #"(?i)(?<![\p{L}])(aussi|also|en plus|as well)(?![\p{L}])"#
    private static let leadingAndPattern = #"(?i)^\s*(et|and)\s+"#

    /// The sentence without "also" / "too", or nil when it has none or nothing else.
    private static func removingAlso(_ text: String) -> String? {
        let withoutAlso = text.replacingOccurrences(of: alsoPattern, with: " ", options: .regularExpression)
        guard withoutAlso != text else { return nil }
        let rest = IntentText.trimmedTitle(
            withoutAlso
                .replacingOccurrences(of: leadingAndPattern, with: "", options: .regularExpression)
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " "))
        return rest.isEmpty ? nil : rest
    }

    // MARK: Closed lists (folded words: no accent, no case)

    private static let ordinals: [String: Int] = [
        "premier": 1, "premiere": 1, "first": 1, "1er": 1, "1ere": 1,
        "deuxieme": 2, "second": 2, "seconde": 2, "2eme": 2, "2nd": 2,
        "troisieme": 3, "third": 3, "3eme": 3, "3rd": 3,
        "quatrieme": 4, "fourth": 4, "4eme": 4, "4th": 4,
        "cinquieme": 5, "fifth": 5, "5eme": 5, "5th": 5,
        "sixieme": 6, "sixth": 6
    ]
    private static let lastWords: Set<String> = ["derniere", "dernier", "last"]
    private static let allWords: Set<String> = ["tout", "tous", "toutes", "les", "all", "everything", "them"]
    private static let pronouns: Set<String> = [
        "la", "le", "l", "elle", "il", "ca", "cela", "it", "that", "this", "celle", "celui", "ci", "one", "ones"
    ]
    private static let negations: Set<String> = [
        "non", "no", "nope", "pas", "not", "sans", "enleve", "enlever", "retire", "retirer", "supprime", "supprimer",
        "oublie", "oublier", "remove", "drop", "skip", "forget", "cancel", "annule", "annuler", "laisse", "laisser",
        "tomber", "never", "mind"
    ]
    private static let periods: Set<String> = [
        "matin", "morning", "soir", "evening", "night", "nuit", "midi", "apres", "afternoon"
    ]
    private static let fillers: Set<String> = [
        "mets", "met", "mettre", "decale", "decaler", "deplace", "deplacer", "change", "changer", "passe", "passer",
        "plutot", "finalement", "pour", "a", "au", "en", "sur", "ce", "cette", "tache", "taches", "task", "carte",
        "card", "numero", "number", "put", "move", "make", "set", "shift", "instead", "rather", "actually", "on", "to",
        "for", "in", "at", "the", "un", "une", "de", "du", "des", "d", "finally", "please", "pls", "est", "c"
    ]
    /// Typing these never approves: the person is pointed to the "Approve" button.
    private static let approvalPhrases: Set<String> = [
        "oui", "ok", "okay", "yes", "yep", "ouais", "d accord", "valide", "valider", "approuve", "approuver", "confirme",
        "confirmer", "c est bon", "vas y", "go", "parfait", "approve", "confirm", "sounds good", "do it", "fais le",
        "c est parfait", "bien sur"
    ]
}

/// Applies a follow-up to the cards of a proposal that is still waiting.
@MainActor
public enum FollowUpApplier {
    public enum Resolution: Equatable {
        case cards([UUID])
        /// Several cards could be meant: a closed question is needed.
        case ambiguous
        /// "The fifth one" of a proposal that has three.
        case outOfRange
    }

    public static func resolve(_ target: CardTarget, in proposal: Proposal) -> Resolution {
        let cards = proposal.cards
        guard !cards.isEmpty else { return .outOfRange }
        switch target {
        case .all:
            return .cards(cards.map(\.id))
        case .index(let position):
            guard (1...cards.count).contains(position) else { return .outOfRange }
            return .cards([cards[position - 1].id])
        case .last:
            return .cards([cards[cards.count - 1].id])
        case .unspecified:
            return cards.count == 1 ? .cards([cards[0].id]) : .ambiguous
        case .card(let id):
            return cards.contains(where: { $0.id == id }) ? .cards([id]) : .outOfRange
        }
    }

    /// Changes the cards. Returns how many were really changed (a shopping card has no day, for instance).
    /// Nothing is changed once the proposal is no longer pending (`Proposal.edit` ignores it).
    @discardableResult
    public static func apply(_ change: FollowUp.Change, to ids: [UUID], in proposal: Proposal) -> Int {
        guard proposal.state == .pending else { return 0 }
        var changed = 0
        for id in ids {
            switch change {
            case .day(let day):
                var done = false
                proposal.edit(id) { card in
                    guard card.canEditDay else { return }
                    card.day = day
                    done = true
                }
                if done { changed += 1 }
            case .minutes(let minutes):
                guard TaskLimits.validMinutes.contains(minutes) else { continue }
                var done = false
                proposal.edit(id) { card in
                    guard card.canEditMinutes else { return }
                    card.minutes = minutes
                    done = true
                }
                if done { changed += 1 }
            case .exclude:
                if proposal.isIncluded(id) {
                    proposal.setIncluded(id, false)
                    changed += 1
                }
            }
        }
        return changed
    }
}
