import XCTest
@testable import CompletionCore

final class NormalizationTests: XCTestCase {
    func testSharedNormalizationCases() throws {
        let cases = try Shared.cases("completion-cases.json", "normalization")
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            let input = try XCTUnwrap(c["input"] as? String)
            XCTAssertEqual(CompletionText.tokenize(input), c["tokens"] as? [String], "tokens of \(input.debugDescription)")
            XCTAssertEqual(CompletionText.queryTokens(input), c["query_tokens"] as? [String], "query tokens of \(input.debugDescription)")
        }
    }

    func testSharedEditDistanceCases() throws {
        let cases = try Shared.cases("completion-cases.json", "edit_distance")
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            let a = try XCTUnwrap(c["a"] as? String)
            let b = try XCTUnwrap(c["b"] as? String)
            let max = try XCTUnwrap(c["max"] as? Int)
            XCTAssertEqual(CompletionText.editDistance(a, b, max: max), c["distance"] as? Int, "\(a) / \(b)")
        }
    }

    func testStopwordsMatchTheReferenceList() throws {
        let expected = Set(try XCTUnwrap(try Shared.json("completion-cases.json")["stopwords"] as? [String]))
        XCTAssertEqual(CompletionText.stopwords, expected)
    }

    func testConstantsMatchTheReferenceEngine() throws {
        let raw = try XCTUnwrap(try Shared.json("completion-cases.json")["constants"] as? [String: Int])
        XCTAssertEqual(Set(raw.keys), Set(CompletionConstants.all.keys), "a constant is missing on one side")
        for (name, value) in raw {
            XCTAssertEqual(CompletionConstants.all[name], value, name)
        }
        XCTAssertEqual(
            CompletionConstants.weightMatch + CompletionConstants.weightPopularity
                + CompletionConstants.weightProfile + CompletionConstants.weightRecent, 100)
    }

    func testAccentsCaseAndLigatures() {
        XCTAssertEqual(CompletionText.fold("Éléphant à l'ÉCOLE !"), "elephant a l ecole")
        XCTAssertEqual(CompletionText.fold("œuvre ÆON"), "oeuvre aeon")
        // Precomposed and decomposed accents give the same words.
        XCTAssertEqual(CompletionText.tokenize("e\u{301}te\u{301}"), CompletionText.tokenize("\u{E9}t\u{E9}"))
        XCTAssertEqual(CompletionText.tokenize("J'aimerais ORGANISER mon Travail"), ["organiser", "travail"])
    }

    func testSimplePluralsAreTheSameOnBothSides() {
        XCTAssertEqual(CompletionText.tokenize("projets"), CompletionText.tokenize("projet"))
        XCTAssertEqual(CompletionText.tokenize("courses"), CompletionText.tokenize("course"))
        XCTAssertEqual(CompletionText.tokenize("stress"), ["stress"])
        XCTAssertEqual(CompletionText.tokenize("travaux"), ["travau"])
    }

    func testEmojiAndOtherAlphabetsDisappear() {
        XCTAssertEqual(CompletionText.tokenize("🏃‍♂️ marathon 🎉 日本語"), ["marathon"])
        XCTAssertEqual(CompletionText.tokenize("🏃‍♂️💨🎉"), [])
        XCTAssertEqual(CompletionText.tokenize(""), [])
        XCTAssertEqual(CompletionText.tokenize("   "), [])
        XCTAssertEqual(CompletionText.tokenize("a b c"), [])
    }

    func testOnlyTheEndOfALongTextIsRead() {
        XCTAssertEqual(
            CompletionText.queryTokens("alpha bravo charlie delta echo foxtrot golf hotel"),
            ["charlie", "delta", "echo", "foxtrot", "golf", "hotel"])
        XCTAssertEqual(CompletionText.queryTokens(String(repeating: "x", count: 900) + " marathon"), [String(repeating: "x", count: 190), "marathon"])
        XCTAssertEqual(CompletionText.queryTokens(String(repeating: "travail ", count: 5000)), Array(repeating: "travail", count: 6))
        // A cut in the middle of an emoji (two UTF-16 units) never crashes and leaves only a separator.
        let cut = String(repeating: "🎉", count: 150) + " marathon"
        XCTAssertEqual(CompletionText.queryTokens(cut), ["marathon"])
    }

    func testEditDistanceEdges() {
        XCTAssertEqual(CompletionText.editDistance("", "", max: 1), 0)
        XCTAssertEqual(CompletionText.editDistance("", "ab", max: 2), 2)
        XCTAssertEqual(CompletionText.editDistance("ab", "", max: 3), 2)
        XCTAssertEqual(CompletionText.editDistance("travail", "t", max: 2), 3)   // bound exceeded: max + 1
        XCTAssertEqual(CompletionText.editDistance("travail", "travial", max: 1), 1)   // swap of two letters
        XCTAssertEqual(CompletionText.editDistance("abc", "xyz", max: 1), 2)
    }
}
