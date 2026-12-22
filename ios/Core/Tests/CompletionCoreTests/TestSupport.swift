import XCTest
import OnboardingCore
@testable import CompletionCore

/// The cases shared with the TypeScript reference engine (copied byte for byte from backend/test/fixtures by
/// ios/scripts/sync-banks.py, never edited here) and the embedded banks.
enum Shared {
    static func json(_ name: String) throws -> [String: Any] {
        let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil), "Fixtures folder missing")
        let data = try Data(contentsOf: folder.appendingPathComponent(name))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    static func cases(_ file: String, _ key: String) throws -> [[String: Any]] {
        let root = try json(file)
        return try XCTUnwrap(root[key] as? [[String: Any]], "\(key) missing in \(file)")
    }

    static func profile(_ raw: Any?) -> CompletionProfile? {
        guard let dict = raw as? [String: Any] else { return nil }
        return CompletionProfile(
            situation: dict["situation"] as? [String],
            childrenCount: dict["children_count"] as? String,
            energyPeak: dict["energy_peak"] as? String,
            difficulties: dict["difficulties"] as? [String])
    }

    static let loaded: (completions: CompletionBank, refinement: RefinementBank) = {
        do { return try CompletionBankLoader.loadBundled() } catch { fatalError("embedded banks are invalid: \(error)") }
    }()

    static var completions: CompletionBank { loaded.completions }
    static var refinement: RefinementBank { loaded.refinement }
    static let engine = CompletionEngine(bank: loaded.completions)
    static let refiner = Refiner(bank: loaded.refinement, completions: loaded.completions)
    static let ladder = DecisionLadder(engine: engine, refiner: refiner)

    /// The query of a "completion" or "ladder" case.
    static func query(_ input: [String: Any]) -> CompletionQuery {
        CompletionQuery(
            text: input["text"] as? String ?? "",
            profile: profile(input["profile"]),
            recentIDs: input["recent_ids"] as? [String] ?? [],
            contextFamily: input["context_family"] as? String)
    }

    static func ladderInput(_ input: [String: Any]) -> LadderInput {
        LadderInput(
            text: input["text"] as? String ?? "",
            profile: profile(input["profile"]),
            contextFamily: input["context_family"] as? String,
            recentIDs: input["recent_ids"] as? [String] ?? [],
            recentFamilyIDs: input["recent_family_ids"] as? [String] ?? [],
            hour: input["hour"] as? Int)
    }

    static func ids(_ text: String, _ query: (String) -> CompletionQuery = { CompletionQuery(text: $0) }) -> [String] {
        engine.complete(query(text)).suggestions.map(\.id)
    }

    /// The repository root when the whole repository is checked out (the CI), else nil.
    static func repositoryRoot(file: String = #filePath) -> URL? {
        var url = URL(fileURLWithPath: file)
        for _ in 0..<5 { url.deleteLastPathComponent() }   // .../ios/Core/Tests/CompletionCoreTests/File.swift -> root
        return FileManager.default.fileExists(atPath: url.appendingPathComponent("backend/banks").path) ? url : nil
    }
}
