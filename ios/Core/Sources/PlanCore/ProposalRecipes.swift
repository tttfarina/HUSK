import Foundation
import PlannerCore

// What each proposal of the banks turns into once chosen and answered.
// The banks hold labels, questions and bounds; they do not (yet) say how a proposal becomes dated items,
// so this table does, keyed by the stable proposal id. A proposal id missing here gets a safe generic
// recipe (see `ProposalRecipes.recipe(for:)`), so a new bank entry never breaks generation.

enum SessionsKind {
    /// Training with progression, types and recovery weeks.
    case training
    /// Revision sessions with progression.
    case study
    /// One long session a week.
    case longSession
    /// Strength sessions, on days that are not already used when possible.
    case strength
}

enum DailyKind {
    case wake
    case routineSteps
    case bedtime
    case eveningPrep
    case cleaning
}

enum OnceKind {
    case task(offsetDays: Int, minutes: Int)
    case gear
    case registration
    case mockExams
    case deepClean
}

struct WeeklyConfig {
    var dayQuestion: String?
    var fixedDay: Weekday
    var minutes: Int
    var icon: BlockIcon
    var color: BlockColor
    var kind: OccurrenceKind
}

enum Recipe {
    case sessions(SessionsKind)
    case weekly(WeeklyConfig)
    case daily(DailyKind)
    /// One session per chosen day, rotating through the rooms. `onChosenDays`: days from `q.days`, else Saturday.
    case rotation(onChosenDays: Bool)
    case once(OnceKind)
    case gradualWake
    case rest
}

enum ProposalRecipes {
    private static let review = WeeklyConfig(
        dayQuestion: "q.weekly_review_day", fixedDay: .sun, minutes: 15, icon: .task, color: .gray, kind: .review)
    private static let shopping = WeeklyConfig(
        dayQuestion: "q.shopping_day", fixedDay: .sat, minutes: 45, icon: .meal, color: .orange, kind: .routine)
    private static let supplies = WeeklyConfig(
        dayQuestion: "q.shopping_day", fixedDay: .sat, minutes: 15, icon: .shopping, color: .orange, kind: .routine)

    static func recipe(for proposal: Proposal) -> Recipe {
        switch proposal.id {
        case "p.sport.training": return .sessions(.training)
        case "p.sport.long_session": return .sessions(.longSession)
        case "p.sport.strength": return .sessions(.strength)
        case "p.sport.rest": return .rest
        case "p.sport.meals": return .weekly(shopping)
        case "p.sport.sleep", "p.study.sleep", "p.routine.bedtime": return .daily(.bedtime)
        case "p.sport.gear": return .once(.gear)
        case "p.sport.registration", "p.study.admin": return .once(.registration)
        case "p.sport.weekly_review", "p.study.weekly_review", "p.home.weekly_review", "p.routine.weekly_review":
            return .weekly(review)
        case "p.study.sessions": return .sessions(.study)
        case "p.study.subjects": return .once(.task(offsetDays: 0, minutes: 20))
        case "p.study.methods": return .once(.task(offsetDays: 1, minutes: 15))
        case "p.study.mock_exams": return .once(.mockExams)
        case "p.study.breaks": return .once(.task(offsetDays: 1, minutes: 10))
        case "p.home.room_by_room": return .rotation(onChosenDays: true)
        case "p.home.sorting": return .rotation(onChosenDays: false)
        case "p.home.daily_short": return .daily(.cleaning)
        case "p.home.deep_clean": return .once(.deepClean)
        case "p.home.sharing": return .once(.task(offsetDays: 1, minutes: 15))
        case "p.home.supplies": return .weekly(supplies)
        case "p.routine.wake": return .daily(.wake)
        case "p.routine.steps": return .daily(.routineSteps)
        case "p.routine.evening_prep": return .daily(.eveningPrep)
        case "p.routine.time_sinks": return .once(.task(offsetDays: 1, minutes: 10))
        case "p.routine.gradual": return .gradualWake
        default:
            // A proposal that is not in the table yet. Questions about sessions: a session recipe;
            // otherwise one short weekly block. Never an error.
            if proposal.questionIDs.contains("q.sessions_per_week") { return .sessions(.training) }
            return .weekly(WeeklyConfig(
                dayQuestion: nil, fixedDay: .sat, minutes: 30, icon: .task, color: .blue, kind: .routine))
        }
    }

    /// Proposals of the same group do the same kind of job: the local selector shows one of each group
    /// before showing a second one, so the list stays varied.
    static func group(of proposalID: String) -> String {
        switch proposalID {
        case "p.sport.training", "p.sport.long_session", "p.sport.strength", "p.study.sessions", "p.home.room_by_room":
            return "sessions"
        case "p.sport.gear", "p.sport.registration", "p.study.admin", "p.home.supplies":
            return "preparation"
        case "p.sport.rest", "p.sport.sleep", "p.study.sleep", "p.study.breaks", "p.routine.bedtime":
            return "recovery"
        case "p.sport.meals":
            return "nutrition"
        case "p.sport.weekly_review", "p.study.weekly_review", "p.home.weekly_review", "p.routine.weekly_review":
            return "review"
        default:
            return proposalID
        }
    }

    /// Order in which groups are picked first.
    static let groupPriority = ["sessions", "preparation", "recovery", "nutrition", "review"]
}

enum PlanTexts {
    static let studySession = BankText(fr: "Séance de révision", en: "Study session")
    static let morningRoutine = BankText(fr: "Routine du matin", en: "Morning routine")

    /// "Shoes" in a list of things to prepare: "Prepare the equipment : Shoes" (French typography keeps the space).
    static func compound(_ head: BankText, _ tail: BankText) -> BankText {
        BankText(fr: "\(head.fr) : \(tail.fr)", en: "\(head.en): \(tail.en)")
    }
}
