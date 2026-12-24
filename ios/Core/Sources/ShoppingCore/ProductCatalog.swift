import Foundation

/// The aisles of the shop, in walking order. Raw values are used as keys of the String Catalog.
public enum ShopAisle: String, CaseIterable, Sendable, Identifiable {
    case produce, fresh, grocery, bakery, cleaning, hygiene, stationery
    public var id: String { rawValue }
}

/// What the app knows about products: drawing, aisle, usual quantity, usual types. Written in advance (no AI),
/// in French and in English. An unknown product simply falls back to a neutral drawing in the grocery aisle.
public enum ProductCatalog {
    /// Comparison key: lower case, no accents, no plural.
    public static func key(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "œ", with: "oe")
            .folding(options: .diacriticInsensitive, locale: nil)
            .replacingOccurrences(of: "’", with: "'")
            .split(whereSeparator: { $0.isWhitespace })
            .map { $0.count > 1 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : String($0) }
            .joined(separator: " ")
    }

    // MARK: Drawing

    /// Known household products: exact names, offered while typing.
    static let household: [(french: String, english: String, drawing: String)] = [
        ("Lessive", "Laundry detergent", "kles"), ("Liquide vaisselle", "Dish soap", "kliq"),
        ("Éponges", "Sponges", "spg"), ("Sacs poubelle", "Bin bags", "bin"),
        ("Papier toilette", "Toilet paper", "krol"), ("Essuie-tout", "Kitchen roll", "kess"),
        ("Nettoyant", "Cleaner", "kspr"), ("Pastilles vaisselle", "Dishwasher tablets", "kpas"),
        ("Dentifrice", "Toothpaste", "kden"), ("Brosses à dents", "Toothbrushes", "kbro"),
        ("Shampoing", "Shampoo", "ksha"), ("Gel douche", "Shower gel", "kgel"),
        ("Déodorant", "Deodorant", "kdeo"), ("Savon", "Soap", "ksav"),
        ("Crème visage", "Face cream", "kcre"), ("Mouchoirs", "Tissues", "kmou"),
        ("Cahiers", "Notebooks", "kcah"), ("Stylos", "Pens", "ksty"), ("Crayons", "Pencils", "kcra"),
        ("Gomme", "Eraser", "kgom"), ("Règle", "Ruler", "kreg"), ("Colle", "Glue", "kcol"),
        ("Ciseaux", "Scissors", "sci"), ("Feuilles", "Paper sheets", "kfeu"), ("Classeur", "Binder", "kcla")
    ]

    /// Names offered while typing in the shopping field.
    public static func suggestions(for text: String, french: Bool, limit: Int = 2) -> [String] {
        let wanted = key(text)
        guard wanted.count >= 2 else { return [] }
        return Array(household.map { french ? $0.french : $0.english }.filter { key($0).contains(wanted) }.prefix(limit))
    }

    private static let drawings: [(words: [String], drawing: String)] = [
        (["lait", "milk"], "milk"), (["tomate", "tomato"], "tomato"),
        (["pate", "spag", "penne", "pasta", "noodle"], "pasta"),
        (["pain", "baguette", "brioche", "bread"], "bread"), (["cafe", "coffee", "the", "tea"], "cup"),
        (["boeuf", "jambon", "poulet", "viande", "beef", "ham", "chicken", "meat"], "meat"),
        (["yaourt", "creme", "yogurt", "yoghurt", "cream"], "yog"), (["beurre", "butter"], "but"),
        (["mozza", "fromage", "feta", "parmesan", "cheese"], "chz"), (["oignon", "ail", "onion", "garlic"], "oni"),
        (["oeuf", "egg"], "egg"),
        (["pomme", "courge", "banane", "citron", "apple", "potato", "banana", "lemon", "squash"], "pota"),
        (["farine", "riz", "sucre", "lentille", "sel", "flour", "rice", "sugar", "lentil", "salt"], "sack")
    ]

    public static func drawing(for name: String) -> String {
        let wanted = key(name)
        if let exact = household.first(where: { key($0.french) == wanted || key($0.english) == wanted }) {
            return exact.drawing
        }
        if let first = wanted.split(separator: " ").first, first.count > 4,
           let close = household.first(where: { key($0.french).split(separator: " ").first == first }) {
            return close.drawing
        }
        if let known = drawings.first(where: { matches(wanted, $0.words) }) { return known.drawing }
        switch aisle(of: name) {
        case .produce: return "herb"
        case .cleaning: return "kspr"
        case .hygiene: return "ksha"
        case .stationery: return "kcra"
        default: return "can"
        }
    }

    // MARK: Aisle

    private static let aisles: [(ShopAisle, [String])] = [
        (.cleaning, ["lessive", "vaisselle", "eponge", "poubelle", "papier toilette", "essuie", "nettoyant", "javel",
                     "adoucissant", "detergent", "serpilliere", "dish soap", "sponge", "bin bag", "toilet paper",
                     "kitchen roll", "cleaner", "bleach", "dishwasher"]),
        (.hygiene, ["dentifrice", "brosse", "shampo", "douche", "deodorant", "savon", "creme visage", "creme main",
                    "creme hydra", "creme solaire", "mouchoir", "coton", "rasoir", "maquillage", "parfum", "toothpaste",
                    "toothbrush", "shower", "soap", "face cream", "tissue", "razor", "makeup"]),
        (.stationery, ["cahier", "stylo", "crayon", "gomme", "regle", "colle", "ciseau", "feuille", "classeur", "trousse",
                       "feutre", "agrafe", "enveloppe", "encre", "notebook", "pen", "pencil", "eraser", "ruler", "glue",
                       "scissor", "paper sheet", "binder", "envelope"]),
        (.fresh, ["lait", "mozza", "parmesan", "boeuf", "oeuf", "beurre", "creme", "feta", "yaourt", "fromage", "poulet",
                  "jambon", "poisson", "milk", "beef", "egg", "butter", "cream", "yogurt", "cheese", "chicken", "ham",
                  "fish"]),
        (.produce, ["tomate", "oignon", "ail", "basilic", "salade", "ciboulette", "epinard", "courge", "pomme", "concombre",
                    "banane", "carotte", "citron", "herbe", "fruit", "legume", "tomato", "onion", "garlic", "basil",
                    "spinach", "apple", "potato", "cucumber", "banana", "carrot", "lemon", "vegetable"]),
        (.bakery, ["pain", "brioche", "baguette", "bread"])
    ]

    /// Tinned coconut milk or ground pepper are not in the fresh aisle even if a word says so.
    private static let groceryFirst = ["lait de coco", "coconut milk", "pate", "pasta", "huile", "oil"]

    public static func aisle(of name: String) -> ShopAisle {
        let wanted = key(name)
        if matches(wanted, groceryFirst) { return .grocery }
        return aisles.first { matches(wanted, $0.1) }?.0 ?? .grocery
    }

    // MARK: Usual quantity and types

    private static let usual: [([String], ShoppingAmount)] = [
        (["pomme de terre", "potatoe", "potato"], ShoppingAmount(1000, .gram)),
        (["tomate", "tomato", "carotte", "carrot", "courgette", "zucchini"], ShoppingAmount(500, .gram)),
        (["pate", "pasta", "riz", "rice", "lentille", "lentil"], ShoppingAmount(500, .gram)),
        (["farine", "flour", "sucre", "sugar"], ShoppingAmount(1000, .gram)),
        (["oeuf", "egg"], ShoppingAmount(6)), (["beurre", "butter"], ShoppingAmount(250, .gram)),
        (["yaourt", "yogurt", "banane", "banana"], ShoppingAmount(4)),
        (["cafe", "coffee", "mouchoir", "tissue", "sac poubelle", "bin bag", "feuille", "paper sheet"],
            ShoppingAmount(1, .pack))
    ]

    /// The quantity written when the person gave none.
    public static func usualAmount(of name: String) -> ShoppingAmount {
        let wanted = key(name)
        if wanted == "lait" || wanted == "milk" { return ShoppingAmount(100, .centilitre) }
        if wanted == "pomme" || wanted == "apple" { return ShoppingAmount(4) }
        return usual.first { $0.0.contains { wanted.hasPrefix($0) } }?.1 ?? ShoppingAmount(1)
    }

    /// Weight of one piece, to add "2 onions" and "300 g of onions".
    static func pieceWeight(of name: String) -> Double? {
        let wanted = key(name)
        if wanted.hasPrefix("tomate") || wanted.hasPrefix("tomato") { return 120 }
        if wanted.hasPrefix("oignon") || wanted.hasPrefix("onion") { return 120 }
        if wanted.hasPrefix("pomme de terre") || wanted.hasPrefix("potato") { return 150 }
        if wanted.hasPrefix("carotte") || wanted.hasPrefix("carrot") { return 100 }
        return nil
    }

    private static let kinds: [(names: [String], french: [String], english: [String])] = [
        (["tomate", "tomatoe", "tomato"], ["grappe", "cerises", "cœur de bœuf", "pelées"], ["vine", "cherry", "peeled"]),
        (["lait", "milk"], ["demi-écrémé", "entier", "avoine"], ["semi-skimmed", "whole", "oat"]),
        (["pain", "bread"], ["complet", "de mie", "aux céréales"], ["wholemeal", "sliced", "seeded"]),
        (["pate", "pasta"], ["spaghetti", "penne", "complètes"], ["spaghetti", "penne", "wholewheat"]),
        (["pomme", "apple"], ["golden", "gala", "granny"], ["golden", "gala", "granny"]),
        (["pomme de terre", "potatoe", "potato"], ["chair ferme", "pour purée"], ["waxy", "floury"]),
        (["oeuf", "egg"], ["plein air", "bio"], ["free range", "organic"]),
        (["yaourt", "yogurt"], ["nature", "aux fruits", "grec"], ["plain", "fruit", "Greek"]),
        (["riz", "rice"], ["basmati", "rond", "complet"], ["basmati", "short grain", "brown"]),
        (["cafe", "coffee"], ["moulu", "en grains", "capsules"], ["ground", "beans", "capsules"]),
        (["beurre", "butter"], ["doux", "demi-sel"], ["unsalted", "salted"]),
        (["oignon", "onion"], ["jaunes", "rouges"], ["yellow", "red"]),
        (["lessive", "laundry detergent"], ["liquide", "capsules", "poudre"], ["liquid", "capsules", "powder"]),
        (["eponge", "sponge"], ["grattantes", "douces"], ["scouring", "soft"]),
        (["sac poubelle", "bin bag"], ["30 litres", "50 litres"], ["30 litres", "50 litres"]),
        (["shampoing", "shampoo"], ["doux", "cheveux secs"], ["gentle", "dry hair"]),
        (["stylo", "pen"], ["bleus", "noirs", "rouges"], ["blue", "black", "red"]),
        (["cahier", "feuille", "notebook", "paper sheet"], ["grands carreaux", "petits carreaux"], ["lined", "squared"])
    ]

    /// The types offered for a product ("grappe", "cerises"). Empty when none is known.
    public static func kinds(of name: String, french: Bool) -> [String] {
        let wanted = key(name)
        return kinds.first { $0.names.contains(wanted) }.map { french ? $0.french : $0.english } ?? []
    }

    /// "Tomates cerises" -> ("Tomates", "cerises") when the type is a known one of that product.
    static func splitKind(_ name: String) -> (String, String)? {
        let words = name.split(separator: " ").map(String.init)
        guard words.count > 1 else { return nil }
        for cut in 1..<words.count {
            let base = words[..<cut].joined(separator: " ")
            let end = key(words[cut...].joined(separator: " "))
            let known = kinds.first { $0.names.contains(key(base)) }
            if let kind = known.flatMap({ ($0.french + $0.english).first { key($0) == end } }) { return (base, kind) }
        }
        return nil
    }

    /// Products bought again and again, offered in one tap.
    public static func staples(french: Bool) -> [String] {
        french ? ["Œufs", "Café", "Beurre", "Yaourts", "Bananes"] : ["Eggs", "Coffee", "Butter", "Yogurts", "Bananas"]
    }

    /// Short words must match a whole word ("ail" is not in "bail"); longer ones match the beginning of a word.
    private static func matches(_ key: String, _ words: [String]) -> Bool {
        let padded = " " + key + " "
        return words.contains { padded.contains(" " + $0 + ($0.count <= 4 ? " " : "")) }
    }
}
