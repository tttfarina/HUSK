import XCTest
import CaptureCore
@testable import IntentCore

final class NoteSearchTests: XCTestCase {
    private func note(_ text: String, _ seconds: TimeInterval) -> Note {
        Note(text: text, createdAt: Date(timeIntervalSince1970: seconds))
    }

    func testFindsByWordsWithoutCaseOrAccents() {
        let notes = [note("Idées de VACANCES en Bretagne", 1), note("Appeler le dentiste", 2)]
        XCTAssertEqual(NoteSearch.filter(notes, query: "vacances").map(\.text), ["Idées de VACANCES en Bretagne"])
        XCTAssertEqual(NoteSearch.filter(notes, query: "idees").count, 1)
        XCTAssertEqual(NoteSearch.filter(notes, query: "vacanc").count, 1)
    }

    func testEveryWordMustBeFound() {
        let notes = [note("vacances en Bretagne", 1), note("vacances à Rome", 2)]
        XCTAssertEqual(NoteSearch.filter(notes, query: "vacances rome").map(\.text), ["vacances à Rome"])
    }

    func testMostRecentFirstAndBlankQueryFindsNothing() {
        let notes = [note("dentiste lundi", 1), note("dentiste mardi", 5)]
        XCTAssertEqual(NoteSearch.filter(notes, query: "dentiste").map(\.text), ["dentiste mardi", "dentiste lundi"])
        XCTAssertTrue(NoteSearch.filter(notes, query: "   ").isEmpty)
        XCTAssertTrue(NoteSearch.filter(notes, query: "🙂").isEmpty)
    }

    func testResultsAreCapped() {
        let notes = (0..<80).map { note("idée \($0)", TimeInterval($0)) }
        XCTAssertEqual(NoteSearch.filter(notes, query: "idee").count, NoteSearch.maxResults)
    }
}
