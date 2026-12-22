import Foundation

/// Kind of request, aligned with the closed list of docs/specs/objectif-guide.md.
/// Kept now so the guided goal can reuse the welcome goal later.
public enum GoalRequestType: String, Sendable, CaseIterable {
    case goal
    case workSessions = "work_sessions"
    case complexTask = "complex_task"
    case routine
    case appointment
    case vague
}

/// One entry of the closed list of goals offered while typing.
public struct GoalSuggestion: Identifiable, Hashable, Sendable {
    /// Stable identifier (stored in the profile). Never reuse or rename one.
    public let id: String
    /// Completes "I'd like to...": starts with a verb, no capital letter.
    public let label: Localized<String>
    public let keywords: Localized<[String]>
    public let requestType: GoalRequestType
    public let firstAction: FirstActionID
    /// Ids of organisation proposals for this goal. Empty for now: reserved for the next version
    /// (several proposals to choose from, then details per proposal).
    public let proposalIds: [String]
    /// Shown when the field is empty.
    public let isPopular: Bool
    /// Announced as "coming soon": selectable, noted for later, no feature promised.
    public let isComingSoon: Bool

    public init(
        id: String,
        label: Localized<String>,
        keywords: Localized<[String]>,
        requestType: GoalRequestType,
        firstAction: FirstActionID,
        proposalIds: [String] = [],
        isPopular: Bool = false,
        isComingSoon: Bool = false
    ) {
        self.proposalIds = proposalIds
        self.id = id
        self.label = label
        self.keywords = keywords
        self.requestType = requestType
        self.firstAction = firstAction
        self.isPopular = isPopular
        self.isComingSoon = isComingSoon
    }
}

public enum GoalCatalog {
    public static func suggestion(withId id: String) -> GoalSuggestion? {
        all.first { $0.id == id }
    }

    /// Order matters: it breaks ties between equal scores and orders the popular list.
    public static let all: [GoalSuggestion] = [
        GoalSuggestion(
            id: "organize_daily",
            label: Localized(fr: "m'organiser au quotidien", en: "organize my daily life"),
            keywords: Localized(
                fr: ["organiser", "organisation", "planifier", "planning", "journee", "quotidien", "jour"],
                en: ["organize", "organise", "plan", "planning", "day", "daily", "routine"]),
            requestType: .vague, firstAction: .pickThree, isPopular: true),
        GoalSuggestion(
            id: "know_what_when",
            label: Localized(fr: "savoir quoi faire et quand", en: "know what to do and when"),
            keywords: Localized(
                fr: ["priorites", "planifier", "programme", "agenda", "choisir", "decider"],
                en: ["priorities", "schedule", "agenda", "decide", "choose", "plan"]),
            requestType: .vague, firstAction: .pickThree),
        GoalSuggestion(
            id: "empty_mind",
            label: Localized(fr: "vider ma tête", en: "empty my head"),
            keywords: Localized(
                fr: ["idees", "penser", "noter", "tete", "pensees", "memoire", "oublier", "stress"],
                en: ["ideas", "mind", "notes", "write", "thoughts", "memory", "forget", "stress", "brain"]),
            requestType: .vague, firstAction: .emptyHead, isPopular: true),
        GoalSuggestion(
            id: "stop_procrastinating",
            label: Localized(fr: "arrêter de procrastiner", en: "stop procrastinating"),
            keywords: Localized(
                fr: ["procrastination", "reporter", "remettre", "lendemain", "motivation", "paresse"],
                en: ["procrastination", "postpone", "delay", "putting off", "motivation", "lazy"]),
            requestType: .vague, firstAction: .smallestStep, isPopular: true),
        GoalSuggestion(
            id: "start_easily",
            label: Localized(fr: "commencer plus facilement mes tâches", en: "start my tasks more easily"),
            keywords: Localized(
                fr: ["demarrer", "debuter", "premier pas", "taches", "lancer", "blocage"],
                en: ["begin", "get going", "first step", "tasks", "launch", "stuck", "focus"]),
            requestType: .vague, firstAction: .smallestStep),
        GoalSuggestion(
            id: "manage_time",
            label: Localized(fr: "mieux gérer mon temps", en: "manage my time better"),
            keywords: Localized(
                fr: ["duree", "minuteur", "heures", "retard", "rythme", "temps"],
                en: ["duration", "timer", "hours", "late", "pace", "time"]),
            requestType: .vague, firstAction: .estimateTime),
        GoalSuggestion(
            id: "not_overwhelmed",
            label: Localized(fr: "ne plus être débordé(e)", en: "stop feeling overwhelmed"),
            keywords: Localized(
                fr: ["deborde", "debordee", "surcharge", "trop", "fatigue", "stress", "calme"],
                en: ["overwhelmed", "overloaded", "too much", "tired", "stress", "calm", "busy"]),
            requestType: .vague, firstAction: .emptyHead),
        GoalSuggestion(
            id: "specific_goal",
            label: Localized(fr: "atteindre un objectif précis", en: "reach a specific goal"),
            keywords: Localized(
                fr: ["objectif", "but", "reussir", "projet personnel", "ambition", "defi"],
                en: ["goal", "objective", "achieve", "succeed", "ambition", "challenge", "target"]),
            requestType: .goal, firstAction: .defineGoal, isPopular: true),
        GoalSuggestion(
            id: "exam_prep",
            label: Localized(fr: "préparer un examen ou un concours", en: "prepare for an exam or a competition"),
            keywords: Localized(
                fr: ["examen", "concours", "reviser", "revisions", "etudes", "bac", "cours", "etudier"],
                en: ["exam", "test", "study", "studies", "revise", "revision", "course", "school"]),
            requestType: .goal, firstAction: .studySession),
        GoalSuggestion(
            id: "learn_something",
            label: Localized(fr: "apprendre quelque chose de nouveau", en: "learn something new"),
            keywords: Localized(
                fr: ["apprentissage", "langue", "formation", "instrument", "competence", "etudier"],
                en: ["learning", "language", "training", "instrument", "skill", "study"]),
            requestType: .goal, firstAction: .studySession),
        GoalSuggestion(
            id: "project",
            label: Localized(fr: "avancer sur un projet", en: "make progress on a project"),
            keywords: Localized(
                fr: ["projet", "avancer", "etapes", "creer", "terminer", "finir"],
                en: ["project", "progress", "steps", "create", "finish", "complete"]),
            requestType: .complexTask, firstAction: .projectNext),
        GoalSuggestion(
            id: "organize_work",
            label: Localized(fr: "mieux organiser mon travail", en: "organize my work better"),
            keywords: Localized(
                fr: ["travail", "boulot", "bureau", "professionnel", "reunions", "sessions", "concentration"],
                en: ["work", "job", "office", "professional", "meetings", "sessions", "concentration"]),
            requestType: .workSessions, firstAction: .workPriorities),
        GoalSuggestion(
            id: "paperwork",
            label: Localized(fr: "venir à bout de mes papiers", en: "get through my paperwork"),
            keywords: Localized(
                fr: ["administratif", "impots", "declaration", "dossiers", "factures", "papiers", "paperasse"],
                en: ["admin", "administrative", "taxes", "forms", "bills", "documents", "paperwork"]),
            requestType: .complexTask, firstAction: .paperwork),
        GoalSuggestion(
            id: "housework",
            label: Localized(fr: "faire le ménage sans y penser", en: "do the housework without thinking about it"),
            keywords: Localized(
                fr: ["menage", "nettoyer", "nettoyage", "maison", "lessive", "vaisselle", "corvees"],
                en: ["cleaning", "clean", "house", "laundry", "dishes", "chores", "housework"]),
            requestType: .routine, firstAction: .tidyTen),
        GoalSuggestion(
            id: "groceries",
            label: Localized(fr: "faire mes courses plus vite", en: "do my shopping faster"),
            keywords: Localized(
                fr: ["courses", "liste", "magasin", "supermarche", "achats", "provisions"],
                en: ["groceries", "list", "store", "supermarket", "shopping", "buy"]),
            requestType: .routine, firstAction: .shoppingList),
        GoalSuggestion(
            id: "declutter",
            label: Localized(fr: "ranger ma maison", en: "tidy up my home"),
            keywords: Localized(
                fr: ["ranger", "rangement", "desencombrer", "tri", "trier", "piece", "chambre"],
                en: ["tidy", "declutter", "sort", "sorting", "room", "bedroom", "organize"]),
            requestType: .complexTask, firstAction: .tidyTen),
        GoalSuggestion(
            id: "morning_routine",
            label: Localized(fr: "construire une routine du matin", en: "build a morning routine"),
            keywords: Localized(
                fr: ["matin", "reveil", "lever", "routine", "petit dejeuner", "matinee"],
                en: ["morning", "wake", "waking", "routine", "breakfast", "get up"]),
            requestType: .routine, firstAction: .morningRoutine, isPopular: true),
        GoalSuggestion(
            id: "evening_routine",
            label: Localized(fr: "construire une routine du soir", en: "build an evening routine"),
            keywords: Localized(
                fr: ["soir", "coucher", "routine", "soiree", "preparer", "lendemain"],
                en: ["evening", "night", "bedtime", "routine", "prepare", "tomorrow"]),
            requestType: .routine, firstAction: .eveningRoutine),
        GoalSuggestion(
            id: "habits",
            label: Localized(fr: "tenir de bonnes habitudes", en: "keep good habits"),
            keywords: Localized(
                fr: ["habitude", "regularite", "constance", "discipline", "routine", "tenir"],
                en: ["habit", "regularity", "consistency", "discipline", "routine", "stick"]),
            requestType: .routine, firstAction: .tinyHabit),
        GoalSuggestion(
            id: "sleep",
            label: Localized(fr: "mieux dormir", en: "sleep better"),
            keywords: Localized(
                fr: ["sommeil", "dormir", "nuit", "coucher", "insomnie", "fatigue"],
                en: ["sleep", "night", "bedtime", "insomnia", "tired", "rest"]),
            requestType: .routine, firstAction: .sleepTime),
        GoalSuggestion(
            id: "sport",
            label: Localized(fr: "reprendre le sport", en: "get back into exercise"),
            keywords: Localized(
                fr: ["sport", "exercice", "marche", "courir", "course a pied", "forme", "fitness", "sante"],
                en: ["sport", "exercise", "walk", "run", "running", "fitness", "health", "workout", "gym"]),
            requestType: .goal, firstAction: .walk),
        GoalSuggestion(
            id: "family_life",
            label: Localized(fr: "organiser la vie de famille", en: "organize family life"),
            keywords: Localized(
                fr: ["famille", "enfants", "couple", "foyer", "repas", "semaine", "rendez-vous"],
                en: ["family", "children", "kids", "couple", "household", "meals", "week", "appointments"]),
            requestType: .routine, firstAction: .appointments),
        GoalSuggestion(
            id: "kids_schedule",
            label: Localized(fr: "gérer les devoirs et horaires des enfants",
                             en: "handle the kids' homework and schedules"),
            keywords: Localized(
                fr: ["enfants", "ecole", "devoirs", "horaires", "activites", "parent", "scolaire"],
                en: ["children", "kids", "school", "homework", "schedules", "activities", "parent"]),
            requestType: .routine, firstAction: .appointments),
        GoalSuggestion(
            id: "appointments",
            label: Localized(fr: "ne plus oublier mes rendez-vous", en: "stop forgetting my appointments"),
            keywords: Localized(
                fr: ["rendez-vous", "rdv", "agenda", "oublier", "medecin", "dentiste", "calendrier"],
                en: ["appointments", "appointment", "calendar", "forget", "doctor", "dentist", "agenda"]),
            requestType: .appointment, firstAction: .appointments),
        GoalSuggestion(
            id: "time_for_me",
            label: Localized(fr: "trouver du temps pour moi", en: "find time for myself"),
            keywords: Localized(
                fr: ["loisirs", "repos", "detente", "pause", "plaisir", "hobby", "liberte"],
                en: ["hobbies", "rest", "relax", "break", "fun", "hobby", "free time", "leisure"]),
            requestType: .vague, firstAction: .selfTime),
        GoalSuggestion(
            id: "mood_energy",
            label: Localized(fr: "suivre mon humeur et mon énergie", en: "track my mood and energy"),
            keywords: Localized(
                fr: ["humeur", "energie", "emotions", "ressenti", "moral", "bien-etre"],
                en: ["mood", "energy", "emotions", "feelings", "wellbeing", "well-being", "mental"]),
            requestType: .vague, firstAction: .moodNote, isComingSoon: true)
    ]
}
