import XCTest
@testable import ConversationCore

/// What must never leave the phone: e-mail, links, numbers, addresses, health, the person's name, control characters.
final class SensitiveDataFilterTests: XCTestCase {
    private let filter = SensitiveDataFilter(protectedNames: ["Jérémie Durand"])

    private func finding(_ text: String) -> SensitiveDataFilter.Finding? { filter.finding(in: text) }

    // MARK: Ordinary sentences pass

    func testOrdinarySentencesAreClean() {
        let sentences = [
            "Ajoute appeler le plombier demain à 14h",
            "Je déménage le 16 janvier, aide-moi à tout organiser",
            "Plan my moving on 2026-12-25",
            "acheter du lait, du pain et des oeufs",
            "Rendez-vous chez le dentiste le 15/03/2024",
            "Préparer un marathon dans 16 semaines",
            "Faire 10000 pas par jour",
            "Réunion de 9h30 à 11h",
            "Le 15.12.2026 à 18h",
            "traitement de texte à finir",
            "Mets-la à demain",
            "Appelle-moi demain matin",
            "Organiser l'anniversaire de ma sœur samedi prochain"
        ]
        for sentence in sentences { XCTAssertNil(finding(sentence), sentence) }
    }

    // MARK: E-mail, links, numbers

    func testAnEmailStaysOnThePhone() {
        XCTAssertEqual(finding("écris à jean.dupont@example.com demain"), .email)
        XCTAssertEqual(finding("mail: a@b.co"), .email)
    }

    func testLinksStayOnThePhone() {
        XCTAssertEqual(finding("regarde https://exemple.fr/page"), .link)
        XCTAssertEqual(finding("va sur www.monsite"), .link)
        XCTAssertEqual(finding("commander sur boutique.com"), .link)
        XCTAssertEqual(finding("[clique](x)"), .link)
        XCTAssertEqual(finding("<b>gras</b>"), .link)
    }

    func testPhoneAndCardNumbersStayOnThePhone() {
        XCTAssertEqual(finding("appelle le 06 12 34 56 78"), .phoneNumber)
        XCTAssertEqual(finding("mon numéro +33 6 12 34 56 78"), .phoneNumber)
        XCTAssertEqual(finding("0612345678"), .phoneNumber)
        XCTAssertNotNil(finding("IBAN FR76 3000 6000 0112 3456 7890 189"))
        XCTAssertNotNil(finding("carte 4970-1012-3456-7890"))
    }

    func testALongNumberOfSevenDigitsOrMoreIsKept() {
        XCTAssertEqual(finding("dossier 1234567"), .longNumber)
        XCTAssertNotNil(finding("code 4970 1012 3456"))
        XCTAssertNil(finding("rdv le 2026-12-25 à 10:30"), "a date and a time are not a number")
        // The chain of short groups of a card, and what is not one.
        XCTAssertTrue(SensitiveDataFilter.containsLongDigits("4970 1012 3456 7890"))
        XCTAssertFalse(SensitiveDataFilter.containsLongDigits("2026-12-25 10 30"))
        XCTAssertFalse(SensitiveDataFilter.containsLongDigits("plan 2026"))
    }

    // MARK: Addresses, health, names

    func testAddressesStayOnThePhone() {
        XCTAssertEqual(finding("j'habite au 12 rue de la Paix"), .address)
        XCTAssertEqual(finding("rendez-vous 12 rue Victor Hugo"), .address)
        XCTAssertEqual(finding("rue de la gare"), .address)
        XCTAssertEqual(finding("envoyer à 75011 Paris"), .address)
        XCTAssertEqual(finding("my address is the blue house"), .address)
        XCTAssertNil(finding("réserver 2 places au cinéma"))
    }

    func testHealthDataStaysOnThePhone() {
        let sentences = [
            "prendre mon médicament à 8h", "récupérer l'ordonnance", "résultats de mon diagnostic", "ma chimio jeudi",
            "séance chez le psychiatre", "my depression is worse", "refill the prescription", "I have diabetes",
            "ma prise de sang demain", "I am pregnant", "burn out", "mon traitement d'insuline"
        ]
        for sentence in sentences { XCTAssertEqual(finding(sentence), .health, sentence) }
    }

    func testTheNameOfThePersonStaysOnThePhone() {
        XCTAssertEqual(finding("appeler Jérémie demain"), .personalName)
        XCTAssertEqual(finding("rdv de JEREMIE"), .personalName, "no accent, no case")
        XCTAssertEqual(finding("courrier pour M. Durand"), .personalName)
        XCTAssertEqual(finding("je m'appelle Paul"), .personalName)
        XCTAssertEqual(finding("my name is Anna"), .personalName)
        XCTAssertNil(SensitiveDataFilter().finding(in: "appeler Jérémie demain"), "no name configured: nothing to protect")
    }

    // MARK: Characters and cleaning

    func testControlAndBidirectionalCharactersAreFound() {
        XCTAssertEqual(finding("bon\u{202E}jour"), .unsafeCharacters)
        XCTAssertEqual(finding("a\u{200B}b"), .unsafeCharacters)
        XCTAssertEqual(finding("a\u{0007}b"), .unsafeCharacters)
        XCTAssertNil(finding("ligne 1\nligne 2\tfin"))
    }

    func testTidyUnifiesLinesAndRemovesInvisibleCharacters() {
        XCTAssertEqual(SensitiveDataFilter.tidy("a\r\nb  \t c"), "a\nb c")
        XCTAssertEqual(SensitiveDataFilter.tidy("a\u{202E}b\u{200B}c"), "abc")
        XCTAssertEqual(SensitiveDataFilter.tidy("a\n\n\n\nb"), "a\n\nb")
        XCTAssertEqual(SensitiveDataFilter.tidy("   "), "")
    }

    func testSingleLineCutsAtTheLimitWithoutBreakingACharacter() {
        XCTAssertEqual(SensitiveDataFilter.singleLine("a \n  b\tc", limit: 10), "a b c")
        XCTAssertEqual(SensitiveDataFilter.singleLine("éééééééééé", limit: 4), "éééé")
        XCTAssertEqual(SensitiveDataFilter.singleLine("👨‍👩‍👧‍👦👨‍👩‍👧‍👦👨‍👩‍👧‍👦", limit: 2).count, 2)
    }

    func testWhatIsShownMustHoldNoLinkEmailOrNumber() {
        XCTAssertTrue(SensitiveDataFilter.isSafeToShow("Je te propose d'ajouter cet appel demain."))
        XCTAssertFalse(SensitiveDataFilter.isSafeToShow("Va sur https://exemple.fr"))
        XCTAssertFalse(SensitiveDataFilter.isSafeToShow("Écris à a@b.fr"))
        XCTAssertFalse(SensitiveDataFilter.isSafeToShow("Appelle le 06 12 34 56 78"))
        XCTAssertFalse(SensitiveDataFilter.isSafeToShow("a\u{202E}b"))
    }
}
