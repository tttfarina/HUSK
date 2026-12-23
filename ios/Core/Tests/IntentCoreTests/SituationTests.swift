import XCTest
import TaskCore
@testable import IntentCore

/// What the person says about their day in free words: tired, short on time, something changed (a delay, a last-minute
/// change...). The sentence must lead to the quick action, and an order or a sentence about something else must not.
@MainActor
final class SituationTests: XCTestCase {
    private func situation(_ text: String) throws -> IntentKind? {
        guard case .intent(let intent) = try makeResolver().resolve(text),
              SituationReader.kinds.contains(intent.kind) else { return nil }
        return intent.kind
    }

    func testFeelTiredIsUnderstoodInFreeWords() throws {
        let sentences: [String] = [
            "Je suis crevé ce soir, allège ma journée",
            "Je suis vraiment claquée",
            "Je suis HS",
            "je suis un peu fatigué",
            "J'ai mal dormi cette nuit",
            "Je n'ai plus d'énergie",
            "Gros coup de barre",
            "Je me sens épuisé, qu'est-ce que je peux décaler ?",
            "Je suis malade aujourd'hui",
            "I'm wiped out, can we lighten today?",
            "I slept badly",
            "I feel really exhausted",
            "I'm so tired today",
            "Je suis de plus en plus fatigué"
        ]
        for text in sentences { XCTAssertEqual(try situation(text), .feelTired, text) }
    }

    func testShortOnTimeIsUnderstoodInFreeWords() throws {
        let sentences: [String] = [
            "Je suis débordé",
            "Je suis complètement débordée aujourd'hui",
            "J'ai trop de choses à faire",
            "Je n'aurai pas le temps de tout faire",
            "Ma journée est trop chargée, réorganise tout",
            "Il me reste 2h",
            "Il me reste une demi-heure",
            "Je n'ai que 2 heures",
            "Je n'ai qu'une heure devant moi",
            "I only have 1 hour",
            "I have 2 hours left",
            "I'm swamped",
            "Too much to do today",
            "I don't have enough time",
            "Je suis en retard, il me reste 2h",
            "Je suis à la bourre"
        ]
        for text in sentences { XCTAssertEqual(try situation(text), .shortOnTime, text) }
    }

    func testUnexpectedIsUnderstoodInFreeWords() throws {
        let sentences: [String] = [
            "J'ai un imprévu au travail, je rentre tard",
            "Changement de dernière minute",
            "J'ai eu un changement de dernière minute, il faut tout revoir",
            "Je suis en retard",
            "Je suis en retard de 30 minutes",
            "J'ai pris 30 min de retard",
            "Mon train a du retard",
            "Mon train a 45 min de retard",
            "Mon planning a changé",
            "Changement de programme !",
            "J'ai une urgence",
            "Je dois partir en urgence",
            "J'ai un empêchement",
            "J'ai raté mon train",
            "Je suis coincé dans les bouchons",
            "La réunion a duré plus longtemps que prévu",
            "Mon fils est malade",
            "J'ai un imprévu, je dois emmener mon fils chez le médecin",
            "J'ai un imprévu, décale mes tâches",
            "I'm running late",
            "I'm going to be late",
            "Last minute change",
            "My plans changed",
            "I have an emergency",
            "I'm stuck in traffic",
            "My train is delayed",
            "My meeting took longer than expected",
            "J'ai un imprevu d'une heure"
        ]
        for text in sentences { XCTAssertEqual(try situation(text), .unexpected, text) }
    }

    /// Denials, orders, messages to someone, hypotheses, other days: not a quick action.
    func testOtherSentencesAreLeftAlone() throws {
        let sentences: [String] = [
            "Je ne suis pas fatigué",
            "Je suis pas en retard",
            "Pas d'imprévu aujourd'hui",
            "I'm not tired",
            "Ajoute une tâche : gérer l'imprévu",
            "Rappelle-moi que je suis en retard sur le loyer",
            "Je dois dire à Paul que je suis en retard",
            "Préviens Paul que je suis en retard",
            "Si je suis en retard, que faire ?",
            "What if something came up?",
            "Je suis crevé, appeler Paul et acheter du pain",
            "J'ai un imprévu demain",
            "Je suis crevé, décale mes tâches de demain",
            "Something came up, move my dentist appointment to next week",
            "J'ai pris du retard sur tout, réorganise ma semaine",
            "Acheter un cadeau de dernière minute",
            "Il me reste 30 min de lecture",
            "Ajoute appeler le dentiste",
            "Planifie ma journée",
            "Tell Paul I'm late",
            "Appeler le numéro d'urgence",
            "Réunion de 2 heures",
            "J'ai un rendez-vous à 15h"
        ]
        for text in sentences { XCTAssertNil(try situation(text), text) }
    }

    func testTheDurationOfADelayAndTheTimeLeftAreRead() throws {
        XCTAssertEqual(try resolvedIntent("Je suis en retard de 30 minutes").parameters.minutes, 30)
        XCTAssertEqual(try resolvedIntent("Mon train a 45 min de retard").parameters.minutes, 45)
        XCTAssertEqual(try resolvedIntent("Il me reste 2h").parameters.minutes, 120)
        XCTAssertEqual(try resolvedIntent("Je n'ai qu'une heure devant moi").parameters.minutes, 60)
    }

    func testAnOrderInTheSentenceStaysATask() throws {
        XCTAssertEqual(try resolvedIntent("Ajoute une tâche : gérer l'imprévu").kind, .addTask)
    }
}
