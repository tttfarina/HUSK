import Foundation
import OnboardingCore

/// Reserved id of the answer "I don't know", added by the app to every question.
public let unknownAnswerID = "unknown"

/// What an answer says about the person. Each matching field adds a signal to the default choice.
public struct RefinementAffinity: Equatable, Sendable {
    public let situation: [String]?
    public let difficulties: [String]?
    public let energyPeak: [String]?
    public let timeBucket: [String]?
    public let hasChildren: Bool
}

public struct RefinementLeaf: Equatable, Sendable {
    public let family: String
    public let subtheme: String
}

public struct RefinementAnswer: Equatable, Sendable {
    public let id: String
    public let label: Localized<String>
    /// 0 to 99: breaks ties when nothing in the profile speaks.
    public let prior: Int
    public let affinity: RefinementAffinity?
    /// Exactly one of `next` (another question) and `leaf` (a result) is set.
    public let next: String?
    public let leaf: RefinementLeaf?
}

public struct RefinementNode: Equatable, Sendable {
    public let id: String
    public let question: Localized<String>
    /// 3 to 5 answers, without "I don't know".
    public let answers: [RefinementAnswer]
}

/// A vague word or sentence ("better", "projet", "trop de choses") and where its questions start.
public struct RefinementEntryPoint: Equatable, Sendable {
    public let id: String
    /// Phrases already reduced to meaningful words (fr and en together).
    public let phraseTokens: [[String]]
    public let node: String
}

/// The closed refinement tree (`refinement.json`), validated like the backend does
/// (backend/src/contract/refinement.ts): no dead end, no cycle, at most 3 questions, every leaf has 3+ results.
public struct RefinementBank: Sendable {
    public static let maxDepth = 3
    public static let minLeafResults = 3

    public let version: Int
    public let unknownLabel: Localized<String>
    public let entryPoints: [RefinementEntryPoint]
    public let nodes: [String: RefinementNode]
    /// Families reachable from an answer (key "nodeId/answerId").
    let reachable: [String: Set<String>]

    public func entryPoint(_ id: String) -> RefinementEntryPoint? { entryPoints.first { $0.id == id } }

    public init(data: Data, completions: CompletionBank) throws {
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: data)
        } catch {
            throw CompletionBankError.invalid("refinement.json cannot be read")
        }
        func fail(_ message: String) -> CompletionBankError { .invalid("refinement: \(message)") }
        guard file.schemaVersion == CompletionBank.schemaVersion else { throw fail("schema_version") }
        guard file.bankVersion >= 1, !file.entryPoints.isEmpty, !file.nodes.isEmpty else { throw fail("sizes") }

        // Nodes.
        var nodes: [String: RefinementNode] = [:]
        for n in file.nodes {
            guard CompletionBank.Validation.isID(n.id) else { throw fail("node id \(n.id)") }
            guard nodes[n.id] == nil else { throw fail("duplicate node \(n.id)") }
            guard (3...5).contains(n.answers.count) else { throw fail("\(n.id): 3 to 5 answers") }
            guard Set(n.answers.map(\.id)).count == n.answers.count else { throw fail("\(n.id): duplicate answers") }
            var answers: [RefinementAnswer] = []
            for a in n.answers {
                guard CompletionBank.Validation.isShortID(a.id), a.id != unknownAnswerID else { throw fail("\(n.id): answer id \(a.id)") }
                guard (0...99).contains(a.prior) else { throw fail("\(n.id)/\(a.id): prior") }
                guard (a.next == nil) != (a.leaf == nil) else { throw fail("\(n.id)/\(a.id): next or leaf, not both") }
                guard CompletionBank.Validation.isLabel(a.label.fr, max: 100), CompletionBank.Validation.isLabel(a.label.en, max: 100) else {
                    throw fail("\(n.id)/\(a.id): label")
                }
                if let t = a.affinity?.timeBucket, !Set(t).isSubset(of: ["morning", "afternoon", "evening", "night"]) {
                    throw fail("\(n.id)/\(a.id): time_bucket")
                }
                answers.append(RefinementAnswer(
                    id: a.id, label: Localized(fr: a.label.fr, en: a.label.en), prior: a.prior,
                    affinity: a.affinity.map {
                        RefinementAffinity(
                            situation: $0.situation, difficulties: $0.difficulties, energyPeak: $0.energyPeak,
                            timeBucket: $0.timeBucket, hasChildren: $0.hasChildren == true)
                    },
                    next: a.next,
                    leaf: a.leaf.map { RefinementLeaf(family: $0.family, subtheme: $0.subtheme) }))
            }
            guard CompletionBank.Validation.isLabel(n.question.fr, max: 100), CompletionBank.Validation.isLabel(n.question.en, max: 100) else {
                throw fail("\(n.id): question")
            }
            nodes[n.id] = RefinementNode(id: n.id, question: Localized(fr: n.question.fr, en: n.question.en), answers: answers)
        }

        // Leaves: the family and sub-theme exist, enough results, enough plan proposals.
        var bySubtheme: [String: [CompletionEntry]] = [:]
        for e in completions.entries { bySubtheme["\(e.family)/\(e.subtheme)", default: []].append(e) }
        for n in nodes.values {
            for a in n.answers {
                if let next = a.next, nodes[next] == nil { throw fail("\(n.id)/\(a.id): unknown node \(next)") }
                guard let leaf = a.leaf else { continue }
                guard let family = completions.family(leaf.family) else { throw fail("\(n.id)/\(a.id): unknown family \(leaf.family)") }
                guard let entries = bySubtheme["\(leaf.family)/\(leaf.subtheme)"] else {
                    throw fail("\(n.id)/\(a.id): unknown sub-theme \(leaf.subtheme)")
                }
                guard entries.count >= Self.minLeafResults else { throw fail("\(n.id)/\(a.id): fewer than 3 completions") }
                if family.planFamilyID != nil {
                    let plans = Set(entries.flatMap(\.planProposalIDs))
                    guard plans.count >= Self.minLeafResults else { throw fail("\(n.id)/\(a.id): fewer than 3 plan proposals") }
                }
            }
        }

        // Cycles, depth and reachable families.
        var depth: [String: Int] = [:]
        var reachable: [String: Set<String>] = [:]
        var visiting = Set<String>()
        var cycle = false
        func visit(_ nodeID: String) -> (depth: Int, families: Set<String>) {
            if visiting.contains(nodeID) { cycle = true; return (1, []) }
            if let known = depth[nodeID] {
                var families = Set<String>()
                for a in nodes[nodeID]!.answers { families.formUnion(reachable["\(nodeID)/\(a.id)"] ?? []) }
                return (known, families)
            }
            visiting.insert(nodeID)
            var d = 1
            var all = Set<String>()
            for a in nodes[nodeID]!.answers {
                var families = Set<String>()
                if let leaf = a.leaf {
                    families.insert(leaf.family)
                } else if let next = a.next {
                    let sub = visit(next)
                    d = max(d, 1 + sub.depth)
                    families.formUnion(sub.families)
                }
                reachable["\(nodeID)/\(a.id)"] = families
                all.formUnion(families)
            }
            visiting.remove(nodeID)
            depth[nodeID] = d
            return (d, all)
        }

        var seenEntryIDs = Set<String>()
        var seenPhrases: [String: String] = [:]
        var entryPoints: [RefinementEntryPoint] = []
        var reachedNodes = Set<String>()
        func markReached(_ nodeID: String) {
            guard reachedNodes.insert(nodeID).inserted else { return }
            for a in nodes[nodeID]!.answers { if let next = a.next { markReached(next) } }
        }
        for e in file.entryPoints {
            guard CompletionBank.Validation.isID(e.id) else { throw fail("entry point id \(e.id)") }
            guard seenEntryIDs.insert(e.id).inserted else { throw fail("duplicate entry point \(e.id)") }
            guard nodes[e.node] != nil else { throw fail("\(e.id): unknown node \(e.node)") }
            guard (1...40).contains(e.phrases.fr.count), (1...40).contains(e.phrases.en.count) else { throw fail("\(e.id): phrases") }
            let d = visit(e.node).depth
            guard !cycle else { throw fail("cycle in the tree (\(e.node))") }
            guard d <= Self.maxDepth else { throw fail("\(e.id): depth \(d) > \(Self.maxDepth)") }
            markReached(e.node)
            var phraseTokens: [[String]] = []
            for phrase in e.phrases.fr + e.phrases.en {
                guard (2...60).contains(phrase.utf16.count) else { throw fail("\(e.id): phrase length") }
                let tokens = CompletionText.tokenize(phrase)
                guard !tokens.isEmpty else { throw fail("\(e.id): phrase without meaningful word: \(phrase)") }
                let key = tokens.joined(separator: " ")
                if let owner = seenPhrases[key] {
                    guard owner == e.id else { throw fail("\(e.id): phrase already used by \(owner): \(phrase)") }
                    continue
                }
                seenPhrases[key] = e.id
                phraseTokens.append(tokens)
            }
            entryPoints.append(RefinementEntryPoint(id: e.id, phraseTokens: phraseTokens, node: e.node))
        }
        for id in nodes.keys where !reachedNodes.contains(id) { throw fail("unreachable node \(id)") }
        guard CompletionBank.Validation.isLabel(file.unknownLabel.fr, max: 100),
              CompletionBank.Validation.isLabel(file.unknownLabel.en, max: 100) else { throw fail("unknown_label") }

        self.version = file.bankVersion
        self.unknownLabel = Localized(fr: file.unknownLabel.fr, en: file.unknownLabel.en)
        self.entryPoints = entryPoints
        self.nodes = nodes
        self.reachable = reachable
    }

    // MARK: File format

    private struct Pair<T: Decodable>: Decodable {
        let fr: T
        let en: T
    }

    private struct File: Decodable {
        let schemaVersion: Int
        let bankVersion: Int
        let unknownLabel: Pair<String>
        let entryPoints: [FileEntryPoint]
        let nodes: [FileNode]

        enum CodingKeys: String, CodingKey {
            case schemaVersion = "schema_version", bankVersion = "bank_version", unknownLabel = "unknown_label"
            case entryPoints = "entry_points", nodes
        }
    }

    private struct FileEntryPoint: Decodable {
        let id: String
        let phrases: Pair<[String]>
        let node: String
    }

    private struct FileAffinity: Decodable {
        let situation: [String]?
        let difficulties: [String]?
        let energyPeak: [String]?
        let timeBucket: [String]?
        let hasChildren: Bool?

        enum CodingKeys: String, CodingKey {
            case situation, difficulties, energyPeak = "energy_peak", timeBucket = "time_bucket", hasChildren = "has_children"
        }
    }

    private struct FileLeaf: Decodable {
        let family: String
        let subtheme: String
    }

    private struct FileAnswer: Decodable {
        let id: String
        let label: Pair<String>
        let prior: Int
        let affinity: FileAffinity?
        let next: String?
        let leaf: FileLeaf?
    }

    private struct FileNode: Decodable {
        let id: String
        let question: Pair<String>
        let answers: [FileAnswer]
    }
}
