import Foundation

/// The closed list of first actions. Raw values are stable identifiers.
public enum FirstActionID: String, CaseIterable, Sendable {
    case emptyHead
    case pickThree
    case smallestStep
    case estimateTime
    case defineGoal
    case studySession
    case projectNext
    case workPriorities
    case tidyTen
    case shoppingList
    case morningRoutine
    case eveningRoutine
    case tinyHabit
    case sleepTime
    case walk
    case appointments
    case moodNote
    case selfTime
    case paperwork
}

/// A small first step, added as a task. Written by us, never generated.
public struct FirstAction: Hashable, Sendable {
    public let id: FirstActionID
    /// Becomes the task title.
    public let title: Localized<String>
    /// One reassuring line shown on screen (not stored in the task).
    public let detail: Localized<String>
    public let minutes: Int

    /// Used when nothing matches what the person wrote.
    public static let fallback = FirstActions.action(.emptyHead)
}

public enum FirstActions {
    public static let all: [FirstAction] = FirstActionID.allCases.map { FirstActions.action($0) }

    public static func action(_ id: FirstActionID) -> FirstAction {
        func make(_ fr: String, _ en: String, _ detailFr: String, _ detailEn: String, _ minutes: Int) -> FirstAction {
            FirstAction(
                id: id, title: Localized(fr: fr, en: en),
                detail: Localized(fr: detailFr, en: detailEn), minutes: minutes)
        }
        switch id {
        case .emptyHead:
            return make("Vider ma tête", "Empty my head",
                        "Note tout ce qui te trotte dans la tête pendant 3 minutes, sans trier.",
                        "Write down everything on your mind for 3 minutes, without sorting.", 3)
        case .pickThree:
            return make("Choisir 3 choses pour aujourd'hui", "Pick 3 things for today",
                        "Trois suffisent. Le reste peut attendre.",
                        "Three is enough. The rest can wait.", 5)
        case .smallestStep:
            return make("Faire le plus petit premier pas", "Take the smallest first step",
                        "Choisis une tâche et donne-lui seulement 5 minutes.",
                        "Pick one task and give it just 5 minutes.", 5)
        case .estimateTime:
            return make("Estimer le temps d'une tâche", "Estimate how long one task takes",
                        "Choisis une tâche, devine sa durée, puis compare.",
                        "Pick a task, guess how long it takes, then compare.", 5)
        case .defineGoal:
            return make("Écrire mon objectif en une phrase", "Write my goal in one sentence",
                        "Pas besoin de plan : une phrase suffit pour commencer.",
                        "No plan needed: one sentence is enough to start.", 5)
        case .studySession:
            return make("Une première séance de 25 minutes", "A first 25-minute session",
                        "Un sujet, un minuteur, rien d'autre.",
                        "One topic, one timer, nothing else.", 25)
        case .projectNext:
            return make("Noter la prochaine étape du projet", "Write the next step of the project",
                        "Une seule étape, la plus simple.",
                        "Just one step, the simplest one.", 5)
        case .workPriorities:
            return make("Lister mes priorités de travail", "List my work priorities",
                        "Ce qui compte vraiment cette semaine.",
                        "What really matters this week.", 10)
        case .tidyTen:
            return make("Ranger pendant 10 minutes", "Tidy up for 10 minutes",
                        "Une pièce, un minuteur, et on s'arrête quand le temps est écoulé.",
                        "One room, one timer, and you stop when the time is up.", 10)
        case .shoppingList:
            return make("Noter ce qu'il manque à la maison", "Write down what is missing at home",
                        "Une liste rapide, tu la complèteras plus tard.",
                        "A quick list, you can complete it later.", 5)
        case .morningRoutine:
            return make("Écrire les 3 gestes de mon matin", "Write the 3 steps of my morning",
                        "Les gestes qui t'aident à bien démarrer.",
                        "The steps that help you start well.", 5)
        case .eveningRoutine:
            return make("Préparer une chose pour demain", "Prepare one thing for tomorrow",
                        "Un sac, des vêtements, une note : une seule chose.",
                        "A bag, clothes, a note: just one thing.", 5)
        case .tinyHabit:
            return make("Choisir une toute petite habitude", "Choose one tiny habit",
                        "Si petite qu'elle paraît facile.",
                        "So small it feels easy.", 5)
        case .sleepTime:
            return make("Choisir mon heure de coucher", "Choose my bedtime",
                        "Une heure réaliste, pas parfaite.",
                        "A realistic time, not a perfect one.", 3)
        case .walk:
            return make("Marcher 10 minutes", "Walk for 10 minutes",
                        "Dehors ou dedans, à ton rythme.",
                        "Indoors or out, at your own pace.", 10)
        case .appointments:
            return make("Noter les rendez-vous de la semaine", "Write down this week's appointments",
                        "Ceux que tu connais déjà, rien de plus.",
                        "Only the ones you already know.", 5)
        case .moodNote:
            return make("Noter comment je me sens", "Note how I feel",
                        "Quelques mots suffisent.",
                        "A few words are enough.", 2)
        case .selfTime:
            return make("Réserver un moment pour moi", "Set aside time for me",
                        "Choisis un petit créneau cette semaine.",
                        "Pick a small slot this week.", 5)
        case .paperwork:
            return make("Rassembler mes papiers pendant 10 minutes", "Gather my papers for 10 minutes",
                        "Mets tout au même endroit, sans rien remplir.",
                        "Put everything in one place, without filling anything in.", 10)
        }
    }
}
