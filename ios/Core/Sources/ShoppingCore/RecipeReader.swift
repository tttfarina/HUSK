import Foundation

/// A recipe read on a web page or on a photographed sheet, before it is kept.
public struct ReadRecipe: Equatable, Sendable {
    public var name: String
    public var servings: Int
    public var minutes: Int
    public var lines: [ReadyLine]
    public var steps: [ReadyStep]
}

/// Reads a recipe without any online service: the page itself describes it (schema.org), or the sheet is a list.
/// Everything read is only text: it is cut to reasonable sizes and never run.
public enum RecipeReader {
    static let maxLines = 60
    static let maxSteps = 40
    /// Described blocks tried in one page: a real page has a few.
    static let maxBlocks = 50

    /// Only secure web addresses.
    public static func link(in text: String) -> URL? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix("www.") { value = "https://" + value }
        if value.lowercased().hasPrefix("http://") { value = "https://" + value.dropFirst(7) }
        guard value.lowercased().hasPrefix("https://"), !value.contains(" "), let url = URL(string: value),
              isPublicPage(url) else { return nil }
        return url
    }

    /// A secure address with a real domain name: no numeric address, no machine of the home network.
    public static func isPublicPage(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, let host = url.host?.lowercased() else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count > 1, !host.contains(":"), let last = labels.last, last.first?.isLetter == true else { return false }
        return !["local", "localhost", "lan", "home", "internal", "arpa"].contains(String(last))
    }

    /// The recipe described in a page, if any.
    public static func recipe(html: String) -> ReadRecipe? {
        var rest = Substring(html)
        var blocks = 0
        while blocks < maxBlocks, let open = rest.range(of: "application/ld+json", options: .caseInsensitive),
              let start = rest[open.upperBound...].firstIndex(of: ">"),
              let end = rest[start...].range(of: "</script", options: .caseInsensitive) {
            let body = rest[rest.index(after: start)..<end.lowerBound]
            if let json = try? JSONSerialization.jsonObject(with: Data(body.utf8)), let found = find(json, depth: 0) {
                return found
            }
            rest = rest[end.upperBound...]
            blocks += 1
        }
        return nil
    }

    /// The products written on a sheet, one by line.
    public static func lines(sheet: [String]) -> [ReadyLine] {
        sheet.prefix(maxLines).compactMap(line)
    }

    private static func find(_ json: Any, depth: Int) -> ReadRecipe? {
        guard depth < 6 else { return nil }
        if let list = json as? [Any] {
            for entry in list { if let found = find(entry, depth: depth + 1) { return found } }
            return nil
        }
        guard let object = json as? [String: Any] else { return nil }
        let types = (object["@type"] as? [String]) ?? [object["@type"] as? String ?? ""]
        if types.contains("Recipe") { return read(object) }
        return object["@graph"].flatMap { find($0, depth: depth + 1) }
    }

    private static func read(_ object: [String: Any]) -> ReadRecipe? {
        let ingredients = (object["recipeIngredient"] ?? object["ingredients"]) as? [String] ?? []
        let lines = ingredients.prefix(maxLines).compactMap(line)
        guard let name = clean(object["name"] as? String), !lines.isEmpty else { return nil }
        return ReadRecipe(
            name: name, servings: servings(object["recipeYield"]),
            minutes: minutes(object["totalTime"] as? String) ?? minutes(object["cookTime"] as? String) ?? 30,
            lines: Array(lines), steps: steps(object["recipeInstructions"]))
    }

    private static func line(_ raw: String) -> ReadyLine? {
        guard let text = clean(raw.trimmingCharacters(in: CharacterSet(charactersIn: "-•*–·☐□✓ "))),
              let phrase = ProductReader.read(text), phrase.name.contains(where: \.isLetter) else { return nil }
        return ReadyLine(
            name: phrase.name, amount: phrase.amount ?? ProductCatalog.usualAmount(of: phrase.name), kind: phrase.kind)
    }

    private static func servings(_ value: Any?) -> Int {
        let texts = (value as? [Any])?.map { "\($0)" } ?? [value.map { "\($0)" } ?? ""]
        for text in texts {
            let digits = text.drop { !$0.isASCII || !$0.isNumber }.prefix { $0.isASCII && $0.isNumber }
            if let number = Int(digits), ReadyList.servingsRange.contains(number) { return number }
        }
        return 4
    }

    /// "PT1H15M" -> 75.
    static func minutes(_ text: String?) -> Int? {
        guard let text = text?.uppercased(), text.hasPrefix("P") else { return nil }
        var total = 0
        var number = ""
        for character in text {
            if character.isASCII, character.isNumber { number.append(character); continue }
            let value = Int(number) ?? 0
            if character == "H", value < 100 { total += value * 60 }
            if character == "M", value < 10_000 { total += value }
            number = ""
        }
        return total > 0 ? min(total, 1440) : nil
    }

    private static func steps(_ value: Any?) -> [ReadyStep] {
        var texts: [String] = []
        func collect(_ value: Any?, _ depth: Int) {
            guard depth < 4 else { return }
            if let text = value as? String {
                texts += text.split(whereSeparator: \.isNewline).map(String.init)
            } else if let list = value as? [Any] {
                for entry in list { collect(entry, depth + 1) }
            } else if let object = value as? [String: Any] {
                collect(object["itemListElement"] ?? object["text"] ?? object["name"], depth + 1)
            }
        }
        collect(value, 0)
        return texts.compactMap { clean($0, limit: 400) }.prefix(maxSteps).map {
            ReadyStep(text: $0, minutes: duration(in: $0) ?? 0)
        }
    }

    /// "Laisser cuire 25 minutes" -> 25.
    static func duration(in text: String) -> Int? {
        let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        for (index, word) in words.enumerated() {
            let digits = word.prefix { $0.isASCII && $0.isNumber }
            guard let value = Int(digits), (1...600).contains(value) else { continue }
            let unit = digits.count < word.count
                ? String(word.dropFirst(digits.count)) : (index + 1 < words.count ? words[index + 1] : "")
            if unit.hasPrefix("min") || unit == "mn" { return value }
            if unit == "h" || unit.hasPrefix("heure") || unit.hasPrefix("hour") { return min(value * 60, 600) }
        }
        return nil
    }

    /// In this order: `&amp;` comes last, so that "&amp;nbsp;" reads "&nbsp;" and is not decoded twice.
    private static let entities: KeyValuePairs<String, String> = [
        "&nbsp;": " ", "&#39;": "’", "&#x27;": "’", "&rsquo;": "’", "&quot;": "\"", "&eacute;": "é", "&egrave;": "è",
        "&agrave;": "à", "&ecirc;": "ê", "&oelig;": "œ", "&frac12;": "1/2", "&amp;": "&"
    ]

    /// Plain text: no tag, no entity, one space at a time, a reasonable length.
    private static func clean(_ text: String?, limit: Int = ShoppingLimits.nameMaxLength) -> String? {
        guard let text else { return nil }
        var value = withoutTags(text)
        for (entity, plain) in entities { value = value.replacingOccurrences(of: entity, with: plain) }
        let shown = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return shown.isEmpty ? nil : String(shown.prefix(limit))
    }

    /// Each tag becomes a space. One pass: a page can hold thousands of them. A "<" that is never closed is kept.
    private static func withoutTags(_ text: String) -> String {
        var plain = ""
        var rest = text[...]
        while let open = rest.firstIndex(of: "<"), let close = rest[open...].firstIndex(of: ">") {
            plain += rest[..<open]
            plain += " "
            rest = rest[rest.index(after: close)...]
        }
        return plain + rest
    }
}
