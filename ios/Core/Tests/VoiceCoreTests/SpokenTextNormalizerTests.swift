import XCTest
@testable import VoiceCore

final class SpokenTextNormalizerTests: XCTestCase {
    func testCollapsesSpacesAndTrims() {
        XCTAssertEqual(SpokenTextNormalizer.normalize("  appeler   le \n médecin  ", language: .fr), "appeler le médecin")
        XCTAssertEqual(SpokenTextNormalizer.normalize("   ", language: .en), "")
    }

    func testFrenchSpokenPunctuation() {
        XCTAssertEqual(SpokenTextNormalizer.normalize("tu viens point d'interrogation", language: .fr), "tu viens?")
        XCTAssertEqual(SpokenTextNormalizer.normalize("super point d’exclamation", language: .fr), "super!")
        XCTAssertEqual(SpokenTextNormalizer.normalize("du pain virgule du lait", language: .fr), "du pain, du lait")
        XCTAssertEqual(SpokenTextNormalizer.normalize("c'est tout point final", language: .fr), "c'est tout.")
    }

    func testEnglishSpokenPunctuation() {
        XCTAssertEqual(SpokenTextNormalizer.normalize("are you coming question mark", language: .en), "are you coming?")
        XCTAssertEqual(SpokenTextNormalizer.normalize("great exclamation mark", language: .en), "great!")
        XCTAssertEqual(SpokenTextNormalizer.normalize("bread comma milk", language: .en), "bread, milk")
        XCTAssertEqual(SpokenTextNormalizer.normalize("that is all full stop", language: .en), "that is all.")
    }

    func testOrdinaryWordsAreKept() {
        XCTAssertEqual(SpokenTextNormalizer.normalize("à quel point", language: .fr), "à quel point")
        XCTAssertEqual(SpokenTextNormalizer.normalize("my period", language: .en), "my period")
        // A mark never replaces a word that would start the text.
        XCTAssertEqual(SpokenTextNormalizer.normalize("virgule", language: .fr), "virgule")
        // Wrong language: nothing replaced.
        XCTAssertEqual(SpokenTextNormalizer.normalize("a comma b", language: .fr), "a comma b")
    }

    func testCommaNextToANumberIsKept() {
        XCTAssertEqual(SpokenTextNormalizer.normalize("3 virgule 5 litres", language: .fr), "3 virgule 5 litres")
        XCTAssertEqual(SpokenTextNormalizer.normalize("2 comma 5", language: .en), "2 comma 5")
    }

    func testPointFinalOnlyAtTheEnd() {
        XCTAssertEqual(SpokenTextNormalizer.normalize("le point final du projet", language: .fr), "le point final du projet")
    }

    func testComposeCapitalisesAtTheStartOfASentence() {
        XCTAssertEqual(SpokenTextNormalizer.compose(base: "", transcript: "bonjour"), "Bonjour")
        XCTAssertEqual(SpokenTextNormalizer.compose(base: "Fini.", transcript: "autre chose"), "Fini. Autre chose")
        XCTAssertEqual(SpokenTextNormalizer.compose(base: "du pain", transcript: "et du lait"), "du pain et du lait")
        XCTAssertEqual(SpokenTextNormalizer.compose(base: "du pain ", transcript: "et du lait"), "du pain et du lait")
        XCTAssertEqual(SpokenTextNormalizer.compose(base: "du pain", transcript: ""), "du pain")
    }

    func testComposeKeepsAccentedFirstLetter() {
        XCTAssertEqual(SpokenTextNormalizer.compose(base: "", transcript: "été"), "Été")
    }
}
