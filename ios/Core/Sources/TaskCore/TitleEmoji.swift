import Foundation

/// A small drawing guessed from the words of a title ("Déjeuner avec Léa" gives a plate). Closed list, French and
/// English, decoration only: nothing is stored and nothing is read aloud.
public enum TitleEmoji {
    private static let groups: [(emoji: String, words: String)] = [
        ("🍽️", "dejeuner diner repas manger cuisiner cuisine lunch dinner meal cook kitchen"),
        ("🥐", "petit-dejeuner breakfast brunch"), ("☕️", "cafe coffee tea"),
        ("💧", "eau boire water drink"), ("🚿", "douche doucher laver shower"), ("🪥", "dent brosse dentifrice teeth toothpaste"),
        ("🦷", "dentiste dentist"), ("🩺", "medecin docteur doctor sante health"), ("💊", "medicament pharmacie medicine pharmacy"),
        ("📞", "appeler rappeler telephoner appel call phone"), ("✉️", "mail email e-mail courrier message messages mails emails"),
        ("👥", "reunion equipe meeting team"), ("📊", "presentation rapport tableau report slides"),
        ("📄", "document dossier papier facture document paper paperwork invoice"), ("💻", "ordinateur projet code computer project"),
        ("📚", "lire livre reviser etudier cours read book study"), ("✏️", "ecrire noter write note"),
        ("🧽", "vaisselle nettoyer essuyer dishes clean wipe"), ("🧺", "linge lessive machine laundry washing"),
        ("🗑️", "poubelle poubelles trash bin garbage"), ("🧹", "menage balai aspirateur vacuum sweep housework tidy ranger"),
        ("🛏️", "lit coucher dormir draps bed sleep sheets"), ("🌱", "plante arroser jardin plant plants garden"),
        ("💡", "ampoule idee bulb idea"), ("🔧", "reparer bricoler repair fix"), ("🛒", "course courses acheter shopping groceries buy"),
        ("🏃", "sport courir course-a-pied run gym workout"), ("🚶", "marcher marche promener balade walk"), ("🧘", "yoga respirer mediter breathe meditate"),
        ("🐶", "chien dog"), ("🐱", "chat litiere cat litter"), ("🧒", "enfant ecole child kid kids school"),
        ("🚗", "voiture garage essence car fuel"), ("🚆", "train gare station"), ("🎁", "cadeau anniversaire gift birthday"),
        ("💶", "banque payer budget impot bank pay tax"), ("🌙", "soir soiree evening night"), ("🌅", "matin matinale morning"),
        ("🥛", "lait milk"), ("🍝", "pate spaghetti pasta"), ("🍚", "riz rice"), ("🥚", "oeuf egg"), ("🍞", "pain bread"),
        ("🧈", "beurre butter"), ("🧀", "fromage cheese"), ("🍎", "pomme fruit apple"), ("🍌", "banane banana"),
        ("🥕", "carotte legume carrot vegetable"), ("🍅", "tomate tomato"), ("🍗", "poulet viande chicken meat"),
        ("🐟", "poisson fish"), ("🧻", "papier-toilette mouchoir tissue"), ("🧼", "savon soap"), ("🥣", "yaourt cereale yogurt cereal")
    ]

    private static let table: [String: String] = {
        var result: [String: String] = [:]
        for group in groups {
            for word in group.words.split(separator: " ") where result[String(word)] == nil {
                result[String(word)] = group.emoji
            }
        }
        return result
    }()

    /// The first word that is known decides. Nil when none is.
    public static func emoji(for title: String) -> String? {
        let folded = title
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
            .lowercased()
            .replacingOccurrences(of: "œ", with: "oe")
        let words = folded.split { !($0.isLetter || $0.isNumber || $0 == "-") }.map(String.init)
        for word in words {
            if let found = table[word] { return found }
            if let last = word.last, last == "s" || last == "x", let found = table[String(word.dropLast())] { return found }
        }
        return nil
    }
}
