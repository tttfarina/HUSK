import Foundation

/// Loads the banks. The app embeds the same JSON files as backend/banks (copied by
/// `ios/scripts/sync-banks.py` into the `Banks` resource folder of this module).
public enum BankLoader {
    /// The banks embedded in the app. Throws `BankError`; the caller shows the old simple flow instead
    /// of a plan journey (a broken bank never blocks the app).
    public static func loadBundled() throws -> Bank {
        guard let folder = bundledFolderURL else { throw BankError.resourceMissing }
        return try load(directory: folder)
    }

    /// The embedded `Banks` folder, nil if the resource is missing from the build.
    public static var bundledFolderURL: URL? {
        Bundle.module.url(forResource: "Banks", withExtension: nil)
    }

    /// Reads `questions.json` and every `family.*.json` of a folder (sorted by name, so the order is stable).
    public static func load(directory: URL) throws -> Bank {
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        } catch {
            throw BankError.resourceMissing
        }
        let familyNames = names.filter { $0.hasPrefix("family.") && $0.hasSuffix(".json") }.sorted()
        guard names.contains("questions.json"), !familyNames.isEmpty else { throw BankError.resourceMissing }
        do {
            let questions = try Data(contentsOf: directory.appendingPathComponent("questions.json"))
            let families = try familyNames.map { try Data(contentsOf: directory.appendingPathComponent($0)) }
            return try Bank(questionsData: questions, familyData: families)
        } catch let error as BankError {
            throw error
        } catch {
            throw BankError.resourceMissing
        }
    }
}
