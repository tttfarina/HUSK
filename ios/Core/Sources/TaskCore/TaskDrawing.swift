import Foundation

/// Which small drawing goes with a title. Closed list, French and English, decoration only: never read aloud.
public enum TaskDrawing {
    /// The drawings one can choose by hand, in display order.
    public static let choices: [String] = [
        "star", "cup", "dish", "pot", "mail", "tel", "note", "work", "bill", "home", "wash", "bin", "spg", "vac", "bed",
        "shoe", "mat", "plant", "book", "gift", "bag", "tooth", "sci", "bulb", "pass", "train", "fridge"
    ]

    private static let rules: [(drawing: String, words: [String])] = [
        ("dish", ["dejeuner avec", "diner", "menu", "repas", "lunch", "dinner", "meal"]),
        ("cup", ["dejeuner", "cafe", "the ", "breakfast", "coffee", "tea "]),
        ("bin", ["poubelle", "trash", "garbage", "bins"]), ("spg", ["vaisselle", "vitre", "nettoyer", "dishes", "clean"]),
        ("vac", ["aspirateur", "balai", "poussiere", "vacuum", "sweep", "dust"]),
        ("sci", ["coiffeur", "haircut", "hairdresser"]),
        ("mail", ["mail", "courrier", "email"]),
        ("bed", ["draps", "lit ", "dormir", "sieste", "sheets", "bed ", "sleep", "nap"]),
        ("wash", ["lessive", "linge", "machine", "laundry", "washing"]), ("mat", ["yoga", "medit", "etirer", "stretch"]),
        ("shoe", ["marche", "sport", "courir", "bouger", "foret", "balade", "walk", "run", "gym", "workout"]),
        ("pot", ["cuisin", "cook", "preparer le repas"]), ("tooth", ["dentiste", "dents", "dentist", "teeth"]),
        ("pass", ["passeport", "passport"]), ("train", ["train", "billet", "gare", "ticket"]),
        ("fridge", ["frigo", "fridge"]),
        ("bill", ["facture", "payer", "banque", "impot", "bill", "pay ", "bank", "tax"]),
        ("tel", ["appel", "relancer", "telephon", "call ", "phone"]),
        ("gift", ["cadeau", "anniversaire", "gift", "birthday"]),
        ("bag", ["courses", "acheter", "shopping", "buy ", "groceries"]),
        ("plant", ["plante", "fleur", "jardin", "plant", "garden"]),
        ("book", ["photo", "livre", "lire", "book", "read "]), ("bulb", ["ampoule", "idee", "bulb", "idea"]),
        ("note", ["reunion", "dossier", "prepar", "document", "devoir", "rapport", "meeting", "report", "homework"]),
        ("work", ["bureau", "placard", "office", "desk"]),
        ("home", ["menage", "ranger", "maison", "volet", "tidy", "house"]), ("milk", ["lait ", "milk"]),
        ("tomato", ["tomate", "tomato"]), ("bread", ["pain ", "bread"])
    ]

    /// The drawing guessed from the words. "star" when nothing is known.
    public static func guess(_ title: String) -> String {
        let folded = title.lowercased().folding(options: .diacriticInsensitive, locale: nil) + " "
        // Each word is looked for at the beginning of a word of the title.
        let padded = " " + folded.replacingOccurrences(of: "'", with: " ").replacingOccurrences(of: "’", with: " ")
        return rules.first { rule in rule.words.contains { padded.contains(" " + $0) } }?.drawing ?? "star"
    }
}

extension TaskItem {
    public var drawing: String { drawingRaw ?? TaskDrawing.guess(title) }
}
