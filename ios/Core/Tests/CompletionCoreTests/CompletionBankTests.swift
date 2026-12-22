import XCTest
import OnboardingCore
import PlanCore
@testable import CompletionCore

final class CompletionBankTests: XCTestCase {
    // MARK: The embedded banks

    func testEmbeddedBanksLoadAndAreValid() throws {
        let banks = try CompletionBankLoader.loadBundled()
        XCTAssertGreaterThanOrEqual(banks.completions.entries.count, 300)
        XCTAssertGreaterThanOrEqual(banks.completions.families.count, 12)
        XCTAssertFalse(banks.refinement.entryPoints.isEmpty)
        let cases = try Shared.json("completion-cases.json")
        XCTAssertEqual(banks.completions.version, cases["bank_version"] as? Int, "the cases were built for another bank version")
    }

    func testEveryEntryHasBothLanguagesAndSafeText() {
        for entry in Shared.completions.entries {
            for language in OnboardingLanguage.allCases {
                let text = entry.text[language]
                XCTAssertFalse(text.isEmpty, entry.id)
                XCTAssertFalse(text.contains { $0.isNumber }, "\(entry.id): digit in text")
                XCTAssertFalse(entry.keywords[language].isEmpty, entry.id)
            }
        }
    }

    func testPlanLinksExistInThePlanBankAndBelongToTheFamily() throws {
        let plans = try BankLoader.loadBundled()
        for family in Shared.completions.families {
            if let planID = family.planFamilyID {
                XCTAssertNotNil(plans.family(planID), "\(family.id): unknown plan family \(planID)")
            }
        }
        var linked = 0
        for entry in Shared.completions.entries {
            for proposalID in entry.planProposalIDs {
                let planID = try XCTUnwrap(Shared.completions.family(entry.family)?.planFamilyID, entry.id)
                XCTAssertNotNil(plans.family(planID)?.proposal(proposalID), "\(entry.id): \(proposalID)")
                linked += 1
            }
        }
        XCTAssertGreaterThan(linked, 0)
    }

    func testRefinementLeavesPointAtExistingResults() {
        for node in Shared.refinement.nodes.values {
            XCTAssertTrue((3...5).contains(node.answers.count), node.id)
            for answer in node.answers {
                XCTAssertNotEqual(answer.id, unknownAnswerID)
                if let leaf = answer.leaf {
                    let found = Shared.completions.entries.filter { $0.family == leaf.family && $0.subtheme == leaf.subtheme }
                    XCTAssertGreaterThanOrEqual(found.count, 3, "\(node.id)/\(answer.id)")
                }
            }
        }
    }

    // MARK: Sync with the backend (the single source)

    func testEmbeddedFilesMatchTheBackendFiles() throws {
        guard let root = Shared.repositoryRoot() else { throw XCTSkip("backend/ not found: package built outside the repository") }
        let banks = try XCTUnwrap(CompletionBankLoader.bundledFolderURL)
        let fixtures = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let pairs: [(String, URL, URL)] = [
            ("completions.json", root.appendingPathComponent("backend/banks"), banks),
            ("refinement.json", root.appendingPathComponent("backend/banks"), banks),
            ("completion-cases.json", root.appendingPathComponent("backend/test/fixtures"), fixtures),
            ("vague-cases.json", root.appendingPathComponent("backend/test/fixtures"), fixtures)
        ]
        for (name, source, copy) in pairs {
            // Compared without carriage returns: a Windows checkout may convert line endings.
            let a = try String(contentsOf: source.appendingPathComponent(name), encoding: .utf8).replacingOccurrences(of: "\r\n", with: "\n")
            let b = try String(contentsOf: copy.appendingPathComponent(name), encoding: .utf8).replacingOccurrences(of: "\r\n", with: "\n")
            XCTAssertEqual(a, b, "\(name) differs: run python ios/scripts/sync-banks.py")
        }
    }

    // MARK: Validation refuses an inconsistent bank

    private func rawBanks() throws -> (completions: [String: Any], refinement: [String: Any]) {
        let folder = try XCTUnwrap(CompletionBankLoader.bundledFolderURL)
        func read(_ name: String) throws -> [String: Any] {
            let data = try Data(contentsOf: folder.appendingPathComponent(name))
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        return (try read("completions.json"), try read("refinement.json"))
    }

    private func data(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }

    private func assertCompletionsRejected(_ mutate: (inout [String: Any]) -> Void, _ label: String, file: StaticString = #filePath, line: UInt = #line) throws {
        var raw = try rawBanks().completions
        mutate(&raw)
        XCTAssertThrowsError(try CompletionBank(data: try data(raw)), label, file: file, line: line)
    }

    private func mutateEntries(_ raw: inout [String: Any], _ change: (inout [[String: Any]]) -> Void) {
        var entries = raw["completions"] as! [[String: Any]]
        change(&entries)
        raw["completions"] = entries
    }

    func testCompletionBankRejectsInconsistencies() throws {
        try assertCompletionsRejected({ $0["schema_version"] = 2 }, "schema version")
        try assertCompletionsRejected({ raw in
            mutateEntries(&raw) { $0[1]["id"] = $0[0]["id"] }
        }, "duplicate id")
        try assertCompletionsRejected({ raw in
            mutateEntries(&raw) { $0[0]["family"] = "nowhere" }
        }, "unknown family")
        try assertCompletionsRejected({ raw in
            mutateEntries(&raw) { $0[0]["popularity"] = 0 }
        }, "popularity out of range")
        try assertCompletionsRejected({ raw in
            mutateEntries(&raw) {
                var text = $0[0]["text"] as! [String: String]
                text["fr"] = text["fr"]! + "."
                $0[0]["text"] = text
            }
        }, "final punctuation")
        try assertCompletionsRejected({ raw in
            mutateEntries(&raw) {
                var text = $0[0]["text"] as! [String: String]
                text["en"] = "lose weight in 10 days"
                $0[0]["text"] = text
            }
        }, "digit and promise")
        try assertCompletionsRejected({ raw in
            mutateEntries(&raw) {
                let other = ($0[1]["text"] as! [String: String])["fr"]!
                var text = $0[0]["text"] as! [String: String]
                text["fr"] = other.uppercased()   // same text once folded
                $0[0]["text"] = text
            }
        }, "duplicate text after folding")
        try assertCompletionsRejected({ raw in
            mutateEntries(&raw) { $0[0]["keywords"] = ["fr": [String](), "en": ["work"]] }
        }, "no keyword")
        try assertCompletionsRejected({ raw in
            mutateEntries(&raw) { $0[0]["plan_proposal_ids"] = ["a.b", "a.b"] }
        }, "duplicate plan links")
        try assertCompletionsRejected({ raw in
            var families = raw["families"] as! [[String: Any]]
            families.append(["id": "empty_family", "label": ["fr": "Vide", "en": "Empty"]])
            raw["families"] = families
        }, "family without completion")
    }

    private func assertRefinementRejected(_ mutate: (inout [String: Any]) -> Void, _ label: String, file: StaticString = #filePath, line: UInt = #line) throws {
        let banks = try rawBanks()
        let completions = try CompletionBank(data: try data(banks.completions))
        var raw = banks.refinement
        mutate(&raw)
        XCTAssertThrowsError(try RefinementBank(data: try data(raw), completions: completions), label, file: file, line: line)
    }

    private func mutateNodes(_ raw: inout [String: Any], _ change: (inout [[String: Any]]) -> Void) {
        var nodes = raw["nodes"] as! [[String: Any]]
        change(&nodes)
        raw["nodes"] = nodes
    }

    /// Index of the first answer that goes to another question, in the first node having one.
    private func firstNextAnswer(_ nodes: [[String: Any]]) -> (node: Int, answer: Int) {
        for (n, node) in nodes.enumerated() {
            for (a, answer) in (node["answers"] as! [[String: Any]]).enumerated() where answer["next"] != nil { return (n, a) }
        }
        fatalError("no answer with next")
    }

    func testRefinementBankRejectsInconsistencies() throws {
        try assertRefinementRejected({ raw in
            mutateNodes(&raw) { nodes in
                let (n, a) = firstNextAnswer(nodes)
                var answers = nodes[n]["answers"] as! [[String: Any]]
                answers[a]["next"] = nodes[n]["id"]   // a question that leads back to itself
                nodes[n]["answers"] = answers
            }
        }, "cycle")
        try assertRefinementRejected({ raw in
            mutateNodes(&raw) { nodes in
                let (n, a) = firstNextAnswer(nodes)
                var answers = nodes[n]["answers"] as! [[String: Any]]
                answers[a]["next"] = "r.nowhere"
                nodes[n]["answers"] = answers
            }
        }, "unknown node")
        try assertRefinementRejected({ raw in
            mutateNodes(&raw) { nodes in
                var answers = nodes[0]["answers"] as! [[String: Any]]
                answers[0]["leaf"] = ["family": "work", "subtheme": "organization"]   // next AND leaf
                nodes[0]["answers"] = answers
            }
        }, "next and leaf together")
        try assertRefinementRejected({ raw in
            mutateNodes(&raw) { nodes in
                var answers = nodes[0]["answers"] as! [[String: Any]]
                answers[0]["id"] = "unknown"
                nodes[0]["answers"] = answers
            }
        }, "reserved answer id")
        try assertRefinementRejected({ raw in
            mutateNodes(&raw) { nodes in
                let answers = nodes[0]["answers"] as! [[String: Any]]
                nodes[0]["answers"] = Array(answers.prefix(2))
            }
        }, "fewer than 3 answers")
        try assertRefinementRejected({ raw in
            mutateNodes(&raw) { nodes in
                var orphan = nodes[0]
                orphan["id"] = "r.orphan"
                nodes.append(orphan)
            }
        }, "unreachable node")
        try assertRefinementRejected({ raw in
            mutateNodes(&raw) { nodes in
                let (n, a) = firstNextAnswer(nodes)
                var answers = nodes[n]["answers"] as! [[String: Any]]
                answers[a]["next"] = nil
                answers[a]["leaf"] = ["family": "work", "subtheme": "no_such_subtheme"]
                nodes[n]["answers"] = answers
            }
        }, "unknown sub-theme")
        try assertRefinementRejected({ raw in
            var entries = raw["entry_points"] as! [[String: Any]]
            entries[1]["phrases"] = entries[0]["phrases"]   // a phrase owned by two entry points
            raw["entry_points"] = entries
        }, "phrase shared by two entry points")
    }
}
