import XCTest
@testable import PlanCore

final class BankTests: XCTestCase {
    func testBundledBankLoadsAndIsConsistent() throws {
        let bank = try Fixtures.bank()
        XCTAssertGreaterThanOrEqual(bank.version, 1)
        XCTAssertGreaterThanOrEqual(bank.families.count, 4)
        XCTAssertNotNil(bank.family("sport_endurance"))
        XCTAssertTrue(bank.family("sport_endurance")?.healthNotice ?? false)
        for family in bank.families {
            XCTAssertGreaterThanOrEqual(family.proposals.count, 6, family.id)
            for proposal in family.proposals {
                for id in proposal.questionIDs { XCTAssertNotNil(bank.question(id), "\(proposal.id) -> \(id)") }
            }
        }
        // Every question has a usable default (a date may have none).
        for question in bank.questions {
            if case .date(.none) = question.kind { continue }
            XCTAssertNotNil(question.bankDefault(today: Fixtures.today), question.id)
        }
    }

    func testFamiliesAreInStableOrder() throws {
        let ids = try Fixtures.bank().families.map(\.id)
        XCTAssertEqual(ids, ["home_cleaning", "routine_morning", "sport_endurance", "study_exam"])
    }

    func testEveryDefaultIsInsideItsBounds() throws {
        let bank = try Fixtures.bank()
        for question in bank.questions {
            guard let value = question.bankDefault(today: Fixtures.today) else { continue }
            XCTAssertTrue(question.accepts(value), question.id)
        }
    }

    func testProposalLookupFindsItsFamily() throws {
        let bank = try Fixtures.bank()
        XCTAssertEqual(bank.proposal("p.sport.training")?.family.id, "sport_endurance")
        XCTAssertNil(bank.proposal("p.unknown.thing"))
    }

    func testMiniBankIsAccepted() throws {
        let bank = try Bank(
            questionsData: Fixtures.data(Fixtures.miniQuestions()), familyData: [Fixtures.data(Fixtures.miniFamily())])
        XCTAssertEqual(bank.families.count, 1)
    }

    func testDuplicateQuestionIsRefused() {
        let extra = """
        ,{"id":"q.n","type":"number","min":1,"max":5,"step":1,"unit":"count","default":3,"ai_default_allowed":true,
          "label":{"fr":"a","en":"a"},"reason":{"fr":"b","en":"b"}}
        """
        XCTAssertThrowsError(try Bank(
            questionsData: Fixtures.data(Fixtures.miniQuestions(extra: extra)), familyData: [Fixtures.data(Fixtures.miniFamily())])
        ) { XCTAssertEqual($0 as? BankError, .duplicateIdentifier("q.n")) }
    }

    func testUnknownQuestionReferenceIsRefused() {
        XCTAssertThrowsError(try Bank(
            questionsData: Fixtures.data(Fixtures.miniQuestions()),
            familyData: [Fixtures.data(Fixtures.miniFamily(proposalQuestion: "q.missing"))])
        ) { error in
            guard case .unknownQuestion(_, let question)? = error as? BankError else { return XCTFail("wrong error") }
            XCTAssertEqual(question, "q.missing")
        }
    }

    func testDuplicateProposalAcrossFamiliesIsRefused() {
        // Same family file twice: duplicate family id first.
        XCTAssertThrowsError(try Bank(
            questionsData: Fixtures.data(Fixtures.miniQuestions()),
            familyData: [Fixtures.data(Fixtures.miniFamily()), Fixtures.data(Fixtures.miniFamily())])
        ) { XCTAssertEqual($0 as? BankError, .duplicateIdentifier("fam")) }
    }

    func testProposalIdEqualToAQuestionIdIsRefused() {
        XCTAssertThrowsError(try Bank(
            questionsData: Fixtures.data(Fixtures.miniQuestions()),
            familyData: [Fixtures.data(Fixtures.miniFamily(extraProposalID: "q.n"))])
        ) { XCTAssertEqual($0 as? BankError, .duplicateIdentifier("q.n")) }
    }

    func testDefaultOutOfBoundsIsRefused() {
        let bad = Fixtures.miniQuestions().replacingOccurrences(of: "\"default\":3", with: "\"default\":9")
        XCTAssertThrowsError(try Bank(questionsData: Fixtures.data(bad), familyData: [Fixtures.data(Fixtures.miniFamily())])) {
            guard case .inconsistent(let id, _)? = $0 as? BankError else { return XCTFail("wrong error") }
            XCTAssertEqual(id, "q.n")
        }
    }

    func testUnsupportedSchemaVersionIsRefused() {
        let bad = Fixtures.miniQuestions().replacingOccurrences(of: "\"schema_version\":1", with: "\"schema_version\":2")
        XCTAssertThrowsError(try Bank(questionsData: Fixtures.data(bad), familyData: [Fixtures.data(Fixtures.miniFamily())])) {
            XCTAssertEqual($0 as? BankError, .unsupportedSchema(2))
        }
    }

    func testTooFewProposalsIsRefused() {
        XCTAssertThrowsError(try Bank(
            questionsData: Fixtures.data(Fixtures.miniQuestions()),
            familyData: [Fixtures.data(Fixtures.miniFamily(proposalCount: 5))]))
    }

    func testReservedFamilyIdIsRefused() {
        XCTAssertThrowsError(try Bank(
            questionsData: Fixtures.data(Fixtures.miniQuestions()),
            familyData: [Fixtures.data(Fixtures.miniFamily(id: "unknown"))])
        ) { XCTAssertEqual($0 as? BankError, .reservedFamilyID) }
    }

    func testBrokenJSONAndNoFamilyAreRefused() {
        XCTAssertThrowsError(try Bank(questionsData: Fixtures.data("{ nope"), familyData: [Fixtures.data(Fixtures.miniFamily())]))
        XCTAssertThrowsError(try Bank(questionsData: Fixtures.data(Fixtures.miniQuestions()), familyData: [])) {
            XCTAssertEqual($0 as? BankError, .noFamily)
        }
        XCTAssertThrowsError(try Bank(questionsData: Fixtures.data(Fixtures.miniQuestions()), familyData: [Fixtures.data("[]")]))
    }

    func testBadIdentifierIsRefused() {
        let bad = Fixtures.miniQuestions().replacingOccurrences(of: "\"q.n\"", with: "\"Q.N\"")
        XCTAssertThrowsError(try Bank(questionsData: Fixtures.data(bad), familyData: [Fixtures.data(Fixtures.miniFamily())])) {
            XCTAssertEqual($0 as? BankError, .invalidIdentifier("Q.N"))
        }
        XCTAssertTrue(BankIdentifier.isValid("p.sport.training"))
        XCTAssertFalse(BankIdentifier.isValid("nodot"))
        XCTAssertFalse(BankIdentifier.isValid("p..x"))
    }

    func testLoadingAFolderWithoutQuestionsFails() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("plan-bank-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertThrowsError(try BankLoader.load(directory: folder)) {
            XCTAssertEqual($0 as? BankError, .resourceMissing)
        }
    }

    /// The copy embedded in the app must be the backend's files. Runs where the whole repository is checked out
    /// (the CI); skipped when the package is built alone.
    func testEmbeddedBanksMatchTheBackendFiles() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { url.deleteLastPathComponent() }   // .../ios/Core/Tests/PlanCoreTests/File.swift -> repository root
        let source = url.appendingPathComponent("backend/banks")
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw XCTSkip("backend/banks not found: package built outside the repository")
        }
        let embedded = try XCTUnwrap(BankLoader.bundledFolderURL)
        func files(_ folder: URL) throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: folder.path)
                .filter { $0 == "questions.json" || ($0.hasPrefix("family.") && $0.hasSuffix(".json")) }.sorted()
        }
        let names = try files(source)
        XCTAssertEqual(names, try files(embedded), "run python ios/scripts/sync-banks.py")
        for name in names {
            // Compared without carriage returns: a Windows checkout may convert line endings.
            let a = try String(contentsOf: source.appendingPathComponent(name), encoding: .utf8).replacingOccurrences(of: "\r\n", with: "\n")
            let b = try String(contentsOf: embedded.appendingPathComponent(name), encoding: .utf8).replacingOccurrences(of: "\r\n", with: "\n")
            XCTAssertEqual(a, b, "\(name) differs: run python ios/scripts/sync-banks.py")
        }
    }
}
