import Foundation

/// Closed list of units. Raw values are stored on disk: never rename them.
public enum ShoppingUnit: String, CaseIterable, Codable, Sendable, Identifiable {
    case piece, gram, centilitre, pack, bunch, jar, box, bottle, slice, spoon

    public var id: String { rawValue }

    /// The four units offered when the person changes a quantity.
    public static let choices: [ShoppingUnit] = [.piece, .gram, .centilitre, .pack]

    /// The amount set when the person switches to this unit.
    public var startValue: Double {
        switch self {
        case .gram: return 500
        case .centilitre: return 100
        default: return 1
        }
    }
}

/// A quantity: "500 g", "1,5 L", "2 paquets".
public struct ShoppingAmount: Equatable, Hashable, Codable, Sendable {
    public var value: Double
    public var unit: ShoppingUnit

    public init(_ value: Double, _ unit: ShoppingUnit = .piece) {
        self.value = value
        self.unit = unit
    }

    /// The value as it is shown: rounded to something one can buy.
    public var rounded: Double {
        if value >= 100 { return (value / 10).rounded() * 10 }
        if value >= 20 { return (value / 5).rounded() * 5 }
        return (value * 2).rounded(.up) / 2
    }

    public func text(french: Bool = true) -> String {
        let shown = rounded
        switch unit {
        case .piece: return Self.number(shown, french)
        case .gram:
            return shown >= 1000 ? Self.number(shown / 1000, french) + " kg" : Self.number(shown, french) + " g"
        case .centilitre:
            return shown >= 100 ? Self.number(shown / 100, french) + " L" : Self.number(shown, french) + " cl"
        default:
            return Self.number(shown, french) + " " + Self.word(unit, many: shown > 1, french: french)
        }
    }

    /// One step up or down with the stepper. The step grows with the amount.
    public func stepped(up: Bool) -> ShoppingAmount {
        let step: Double
        switch unit {
        case .gram:
            if up ? value < 200 : value <= 200 { step = 50 }
            else if up ? value < 1000 : value <= 1000 { step = 100 }
            else { step = 500 }
        case .centilitre:
            step = (up ? value < 100 : value <= 100) ? 25 : 50
        default: step = 1
        }
        let next = ((value + (up ? step : -step)) / step).rounded() * step
        return ShoppingAmount(max(step, next), unit)
    }

    private static func number(_ value: Double, _ french: Bool) -> String {
        let hundredths = Int((value * 100).rounded())
        guard hundredths % 100 != 0 else { return String(hundredths / 100) }
        var decimals = String(format: "%02d", hundredths % 100)
        if decimals.hasSuffix("0") { decimals.removeLast() }
        return "\(hundredths / 100)\(french ? "," : ".")\(decimals)"
    }

    private static func word(_ unit: ShoppingUnit, many: Bool, french: Bool) -> String {
        let one: String
        let several: String
        switch unit {
        case .piece, .gram, .centilitre: return ""
        case .pack: (one, several) = french ? ("paquet", "paquets") : ("pack", "packs")
        case .bunch: (one, several) = french ? ("bouquet", "bouquets") : ("bunch", "bunches")
        case .jar: (one, several) = french ? ("pot", "pots") : ("jar", "jars")
        case .box: (one, several) = french ? ("boîte", "boîtes") : ("can", "cans")
        case .bottle: (one, several) = french ? ("bouteille", "bouteilles") : ("bottle", "bottles")
        case .slice: (one, several) = french ? ("tranche", "tranches") : ("slice", "slices")
        case .spoon: return french ? "c. à s." : "tbsp"
        }
        return many ? several : one
    }
}

/// A sentence typed in the shopping field, once read: "2 kg de tomates cerises" -> tomates, 2 kg, cerises.
public struct ProductPhrase: Equatable, Sendable {
    public var name: String
    public var amount: ShoppingAmount?
    public var kind: String?

    public init(name: String, amount: ShoppingAmount? = nil, kind: String? = nil) {
        self.name = name
        self.amount = amount
        self.kind = kind
    }
}

public enum ProductReader {
    /// Nil when nothing usable is left. The name keeps the words of the person.
    public static func read(_ raw: String) -> ProductPhrase? {
        let words = raw.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return nil }
        var phrase = ProductPhrase(name: words.joined(separator: " "))
        if let (amount, used) = amount(at: words[...]), used < words.count {
            var rest = Array(words[used...])
            // "de", "d'", "of" only link the quantity to the product.
            if ["de", "of"].contains(rest[0].lowercased()), rest.count > 1 { rest.removeFirst() }
            for mark in ["d'", "d’", "D'", "D’"] where rest[0].hasPrefix(mark) && rest[0].count > 2 {
                rest[0] = String(rest[0].dropFirst(2))
            }
            phrase = ProductPhrase(name: rest.joined(separator: " "), amount: amount)
        } else {
            // The quantity can also close the sentence: "jus 3 bouteilles".
            for start in [words.count - 2, words.count - 1] where start >= 1 {
                if let (amount, used) = amount(at: words[start...]), start + used == words.count {
                    phrase = ProductPhrase(name: words[..<start].joined(separator: " "), amount: amount)
                    break
                }
            }
        }
        if let (name, kind) = ProductCatalog.splitKind(phrase.name) {
            phrase.name = name
            phrase.kind = kind
        }
        phrase.name = capitalized(phrase.name)
        return phrase
    }

    /// Reads "500 g" / "1 kg" / "2" written as free text (older lists).
    public static func amount(of text: String) -> ShoppingAmount? {
        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let (amount, used) = amount(at: words[...]), used == words.count else { return nil }
        return amount
    }

    private static func amount(at words: ArraySlice<String>) -> (ShoppingAmount, Int)? {
        guard let first = words.first else { return nil }
        let head = first.prefix { $0.isASCII && ($0.isNumber || $0 == "," || $0 == ".") }
        guard let value = Double(head.replacingOccurrences(of: ",", with: ".")), value > 0, value < 100_000 else {
            return nil
        }
        let tail = String(first.dropFirst(head.count))
        if !tail.isEmpty {
            // "500g", "2x".
            if tail.lowercased() == "x" || tail == "×" { return (ShoppingAmount(value), 1) }
            return unit(tail).map { (ShoppingAmount(value * $0.factor, $0.unit), 1) }
        }
        let second = words.dropFirst().first
        if let second, second.lowercased() == "x" || second == "×" { return (ShoppingAmount(value), 2) }
        if let second, let unit = unit(second) { return (ShoppingAmount(value * unit.factor, unit.unit), 2) }
        return (ShoppingAmount(value), 1)
    }

    private static func unit(_ word: String) -> (unit: ShoppingUnit, factor: Double)? {
        switch ProductCatalog.key(word) {
        case "kg", "kilo": return (.gram, 1000)
        case "g", "gr", "gramme", "gram": return (.gram, 1)
        case "l", "litre", "liter": return (.centilitre, 100)
        case "cl": return (.centilitre, 1)
        case "ml": return (.centilitre, 0.1)
        case "paquet", "pack": return (.pack, 1)
        case "boite", "can": return (.box, 1)
        case "bouteille", "bottle": return (.bottle, 1)
        case "pot", "jar": return (.jar, 1)
        case "bouquet", "bunch": return (.bunch, 1)
        case "tranche", "slice": return (.slice, 1)
        default: return nil
        }
    }

    static func capitalized(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }
}
