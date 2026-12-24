import XCTest
import SwiftData
import ProfileCore
import TaskCore
@testable import OnboardingCore

@MainActor
final class OnboardingFlowTests: XCTestCase {
    private var container: ModelContainer?
    private let fixed = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Setup {
        let profile: Profile
        let profileStore: ProfileStore
        let taskStore: TaskStore
    }

    private func makeSetup() throws -> Setup {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: Profile.self, TaskItem.self, TaskStep.self, configurations: config)
        self.container = container // keep alive: the context does not retain it
        let date = fixed
        let profileStore = ProfileStore(context: container.mainContext, now: { date })
        let taskStore = TaskStore(context: container.mainContext, now: { date })
        return Setup(profile: try profileStore.loadOrCreate(), profileStore: profileStore, taskStore: taskStore)
    }

    private func makeFlow(_ setup: Setup, language: OnboardingLanguage = .fr) -> OnboardingFlow {
        let date = fixed
        return OnboardingFlow(
            profile: setup.profile, store: setup.profileStore, taskStore: setup.taskStore,
            language: language, now: { date })
    }

    // MARK: Screen 1

    func testStartsOnIntroductionAndNeedsAName() throws {
        let setup = try makeSetup()
        let flow = makeFlow(setup)
        XCTAssertEqual(flow.step, .introduction)
        XCTAssertFalse(flow.canContinue)
        XCTAssertThrowsError(try flow.advance()) { XCTAssertEqual($0 as? ProfileError, .nameRequired) }
        XCTAssertEqual(flow.step, .introduction)
        setup.profile.displayName = "   "
        XCTAssertFalse(flow.canContinue)
        setup.profile.displayName = "  Zoé "
        XCTAssertTrue(flow.canContinue)
    }

    func testAdvanceNormalisesNameAndKeepsBirthDateOptional() throws {
        let setup = try makeSetup()
        let flow = makeFlow(setup)
        setup.profile.displayName = "  Zoé "
        try flow.advance()
        XCTAssertEqual(flow.step, .assistantName)
        XCTAssertEqual(setup.profile.displayName, "Zoé")
        XCTAssertNil(setup.profile.birthDate)
        XCTAssertEqual(setup.profile.welcomeStepRaw, "assistantName")
    }

    func testTooLongNameIsRefused() throws {
        let setup = try makeSetup()
        let flow = makeFlow(setup)
        setup.profile.displayName = String(repeating: "a", count: 51)
        XCTAssertFalse(flow.canContinue)
        XCTAssertThrowsError(try flow.advance())
        XCTAssertEqual(flow.step, .introduction)
    }

    // MARK: Assistant name screen

    private func flowOnAssistantNameScreen(_ setup: Setup) throws -> OnboardingFlow {
        setup.profile.displayName = "Zoé"
        let flow = makeFlow(setup)
        try flow.advance()
        return flow
    }

    func testAssistantNameCanBeSkippedAndStaysEmpty() throws {
        let setup = try makeSetup()
        let flow = try flowOnAssistantNameScreen(setup)
        XCTAssertEqual(flow.step, .assistantName)
        XCTAssertTrue(flow.canContinue, "an empty name is fine: the default name is used")
        try flow.skipAssistantName()
        XCTAssertEqual(flow.step, .goal)
        XCTAssertNil(setup.profile.assistantName)
    }

    func testChosenAssistantNameIsStoredNormalised() throws {
        let setup = try makeSetup()
        let flow = try flowOnAssistantNameScreen(setup)
        flow.selectAssistantName("  Mila  ")
        try flow.advance()
        XCTAssertEqual(flow.step, .goal)
        XCTAssertEqual(setup.profile.assistantName, "Mila")
    }

    func testInvalidAssistantNameBlocksContinueButNeverTheSkip() throws {
        let setup = try makeSetup()
        let flow = try flowOnAssistantNameScreen(setup)
        flow.selectAssistantName("Bot 007")
        XCTAssertFalse(flow.canContinue)
        XCTAssertEqual(flow.assistantNameProblem, .containsDigit)
        try flow.advance()  // refused, stays on the screen
        XCTAssertEqual(flow.step, .assistantName)
        try flow.skipAssistantName()
        XCTAssertEqual(flow.step, .goal)
        XCTAssertNil(setup.profile.assistantName)
    }

    func testResumesOnTheAssistantNameScreen() throws {
        let setup = try makeSetup()
        _ = try flowOnAssistantNameScreen(setup)
        XCTAssertEqual(makeFlow(setup).step, .assistantName)
    }

    // MARK: Screen 2

    private func flowOnGoalScreen(_ setup: Setup, language: OnboardingLanguage = .fr) throws -> OnboardingFlow {
        setup.profile.displayName = "Zoé"
        let flow = makeFlow(setup, language: language)
        try flow.advance()
        // The assistant name screen comes between the name and the goal: skipped here.
        try flow.skipAssistantName()
        return flow
    }

    func testGoalScreenShowsPopularThenFilters() throws {
        let flow = try flowOnGoalScreen(try makeSetup())
        XCTAssertEqual(flow.suggestions.count, 5)
        XCTAssertFalse(flow.canContinue)
        flow.updateGoalText("sommeil")
        XCTAssertEqual(flow.suggestions.first?.id, "sleep")
        XCTAssertTrue(flow.canContinue)
    }

    func testSelectingASuggestionFillsTheField() throws {
        let flow = try flowOnGoalScreen(try makeSetup())
        let suggestion = try XCTUnwrap(GoalCatalog.suggestion(withId: "stop_procrastinating"))
        flow.select(suggestion)
        XCTAssertEqual(flow.goalText, "arrêter de procrastiner")
        XCTAssertEqual(flow.selectedSuggestionId, "stop_procrastinating")
        XCTAssertTrue(flow.canContinue)
    }

    func testEditingAChosenSuggestionMakesItFreeText() throws {
        let flow = try flowOnGoalScreen(try makeSetup())
        flow.select(try XCTUnwrap(GoalCatalog.suggestion(withId: "sleep")))
        flow.updateGoalText("Mieux Dormir")  // same words: still the suggestion
        XCTAssertEqual(flow.selectedSuggestionId, "sleep")
        flow.updateGoalText("mieux dormir la nuit")
        XCTAssertNil(flow.selectedSuggestionId)
        XCTAssertEqual(flow.goalText, "mieux dormir la nuit")
    }

    func testFreeTextWithoutSuggestionIsAccepted() throws {
        let setup = try makeSetup()
        let flow = try flowOnGoalScreen(setup)
        flow.updateGoalText("apprendre à jongler")
        XCTAssertTrue(flow.canContinue)
        try flow.advance()
        XCTAssertEqual(flow.step, .firstAction)
        XCTAssertEqual(setup.profile.welcomeGoalText, "apprendre à jongler")
        XCTAssertNil(setup.profile.welcomeGoalSuggestionId)
        XCTAssertEqual(flow.firstAction.id, .emptyHead)
    }

    func testEmojiOnlyGoalIsAcceptedWithNoSuggestion() throws {
        let flow = try flowOnGoalScreen(try makeSetup())
        flow.updateGoalText("🙂")
        XCTAssertTrue(flow.suggestions.isEmpty)
        XCTAssertTrue(flow.canContinue)
        try flow.advance()
        XCTAssertEqual(flow.firstAction.id, .emptyHead)
    }

    func testGoalLengthLimitIsNotCutSilently() throws {
        let flow = try flowOnGoalScreen(try makeSetup())
        flow.updateGoalText(String(repeating: "a", count: OnboardingFlow.goalMaxLength))
        XCTAssertTrue(flow.canContinue)
        flow.updateGoalText(String(repeating: "a", count: OnboardingFlow.goalMaxLength + 1))
        XCTAssertTrue(flow.isGoalTooLong)
        XCTAssertFalse(flow.canContinue)
        XCTAssertEqual(flow.goalText.count, OnboardingFlow.goalMaxLength + 1)
        try flow.advance()  // refused, no crash
        XCTAssertEqual(flow.step, .goal)
    }

    func testGoalIsStoredWithSuggestionAndDate() throws {
        let setup = try makeSetup()
        let flow = try flowOnGoalScreen(setup)
        flow.select(try XCTUnwrap(GoalCatalog.suggestion(withId: "stop_procrastinating")))
        try flow.advance()
        XCTAssertEqual(setup.profile.welcomeGoalText, "arrêter de procrastiner")
        XCTAssertEqual(setup.profile.welcomeGoalSuggestionId, "stop_procrastinating")
        XCTAssertEqual(setup.profile.welcomeGoalDate, fixed)
        XCTAssertEqual(flow.firstAction.id, .smallestStep)
    }

    func testComingSoonSuggestionIsStoredLikeAnyOther() throws {
        let setup = try makeSetup()
        let flow = try flowOnGoalScreen(setup)
        flow.select(try XCTUnwrap(GoalCatalog.suggestion(withId: "mood_energy")))
        try flow.advance()
        XCTAssertEqual(setup.profile.welcomeGoalSuggestionId, "mood_energy")
    }

    func testWhitespaceInGoalIsCollapsedWhenStored() throws {
        let setup = try makeSetup()
        let flow = try flowOnGoalScreen(setup)
        flow.updateGoalText("  mieux   dormir \n ")
        try flow.advance()
        XCTAssertEqual(setup.profile.welcomeGoalText, "mieux dormir")
    }

    func testSkippingTheGoalGoesToTheDefaultAction() throws {
        let setup = try makeSetup()
        let flow = try flowOnGoalScreen(setup)
        flow.updateGoalText("sport")
        try flow.skipGoal()
        XCTAssertEqual(flow.step, .firstAction)
        XCTAssertEqual(flow.goalText, "")
        XCTAssertNil(setup.profile.welcomeGoalText)
        XCTAssertEqual(flow.firstAction.id, .emptyHead)
    }

    func testBackKeepsWhatWasTyped() throws {
        let flow = try flowOnGoalScreen(try makeSetup())
        flow.updateGoalText("reprendre le sport")
        try flow.advance()
        try flow.back()
        XCTAssertEqual(flow.step, .goal)
        XCTAssertEqual(flow.goalText, "reprendre le sport")
        try flow.back()
        XCTAssertEqual(flow.step, .assistantName)
        try flow.back()
        XCTAssertEqual(flow.step, .introduction)
        try flow.back()  // nothing before
        XCTAssertEqual(flow.step, .introduction)
    }

    // MARK: Screen 3 and finishing

    func testFinishWithTaskCreatesAnUnplannedTask() throws {
        let setup = try makeSetup()
        let flow = try flowOnGoalScreen(setup)
        flow.updateGoalText("zzz")
        try flow.advance()
        let task = try XCTUnwrap(try flow.finish(addTask: true))
        XCTAssertEqual(task.title, "Vider ma tête")
        XCTAssertEqual(task.estimatedMinutes, 3)
        XCTAssertNil(task.plannedDate)
        XCTAssertEqual(task.state, .todo)
        XCTAssertEqual(try setup.taskStore.allTasks().count, 1)
        XCTAssertTrue(setup.profile.isOnboarded)
        XCTAssertFalse(OnboardingFlow.isNeeded(for: setup.profile))
        XCTAssertNil(setup.profile.welcomeStepRaw)
    }

    func testFinishTwiceDoesNotDuplicateTheTask() throws {
        let setup = try makeSetup()
        let flow = try flowOnGoalScreen(setup)
        try flow.skipGoal()
        _ = try flow.finish(addTask: true)
        _ = try flow.finish(addTask: true)
        XCTAssertEqual(try setup.taskStore.allTasks().count, 1)
    }

    func testFinishWithoutTask() throws {
        let setup = try makeSetup()
        let flow = try flowOnGoalScreen(setup)
        try flow.skipGoal()
        XCTAssertNil(try flow.finish(addTask: false))
        XCTAssertEqual(try setup.taskStore.allTasks().count, 0)
        XCTAssertTrue(setup.profile.isOnboarded)
    }

    func testTaskTitleFollowsTheLanguage() throws {
        let setup = try makeSetup()
        let flow = try flowOnGoalScreen(setup, language: .en)
        flow.select(try XCTUnwrap(GoalCatalog.suggestion(withId: "sleep")))
        try flow.advance()
        let task = try XCTUnwrap(try flow.finish(addTask: true))
        XCTAssertEqual(task.title, "Choose my bedtime")
        XCTAssertEqual(setup.profile.welcomeGoalText, "sleep better")
    }

    func testFinishLeavesOtherProfileAnswersEmptyForDefaults() throws {
        let setup = try makeSetup()
        let flow = try flowOnGoalScreen(setup)
        try flow.skipGoal()
        _ = try flow.finish(addTask: false)
        XCTAssertNil(setup.profile.wake)
        XCTAssertNil(setup.profile.sleep)
        XCTAssertNil(setup.profile.energyPeak)
        XCTAssertTrue(setup.profile.situation.isEmpty)
    }

    // MARK: Resume

    func testResumesOnTheGoalScreenWithTheTypedText() throws {
        let setup = try makeSetup()
        let flow = try flowOnGoalScreen(setup)
        flow.updateGoalText("reprendre le sp")
        try flow.saveProgress()

        let resumed = makeFlow(setup)
        XCTAssertEqual(resumed.step, .goal)
        XCTAssertEqual(resumed.goalText, "reprendre le sp")
        XCTAssertEqual(setup.profile.displayName, "Zoé")
    }

    func testResumeKeepsAChosenSuggestion() throws {
        let setup = try makeSetup()
        let flow = try flowOnGoalScreen(setup)
        flow.select(try XCTUnwrap(GoalCatalog.suggestion(withId: "habits")))
        try flow.saveProgress()
        XCTAssertEqual(makeFlow(setup).selectedSuggestionId, "habits")
    }

    func testResumesOnTheFirstActionScreen() throws {
        let setup = try makeSetup()
        let flow = try flowOnGoalScreen(setup)
        flow.updateGoalText("mieux dormir")
        try flow.advance()
        let resumed = makeFlow(setup)
        XCTAssertEqual(resumed.step, .firstAction)
        XCTAssertEqual(resumed.firstAction.id, .sleepTime)
    }

    func testResumeWithoutValidNameRestartsOnIntroduction() throws {
        let setup = try makeSetup()
        setup.profile.welcomeStepRaw = "firstAction"
        setup.profile.displayName = ""
        XCTAssertEqual(makeFlow(setup).step, .introduction)
    }

    func testUnknownSavedStepFallsBackToIntroduction() throws {
        let setup = try makeSetup()
        setup.profile.welcomeStepRaw = "something-new"
        XCTAssertEqual(makeFlow(setup).step, .introduction)
    }

    func testHalfFilledOldQuestionnaireKeepsTheNameButRestartsTheWelcome() throws {
        let setup = try makeSetup()
        setup.profile.displayName = "Zoé"
        setup.profile.currentQuestionRaw = "situation"
        XCTAssertTrue(OnboardingFlow.isNeeded(for: setup.profile))
        let flow = makeFlow(setup)
        XCTAssertEqual(flow.step, .introduction)
        XCTAssertTrue(flow.canContinue)
    }

    // MARK: Existing profiles

    func testCompletedProfileNeverSeesTheWelcome() throws {
        let setup = try makeSetup()
        setup.profile.displayName = "Zoé"
        setup.profile.completedAt = fixed
        XCTAssertFalse(OnboardingFlow.isNeeded(for: setup.profile))
    }

    func testNewProfileFieldsAreEmptyByDefault() {
        let profile = Profile(displayName: "Zoé")
        XCTAssertNil(profile.welcomeGoalText)
        XCTAssertNil(profile.welcomeGoalSuggestionId)
        XCTAssertNil(profile.welcomeGoalDate)
        XCTAssertNil(profile.welcomeStepRaw)
    }

    // MARK: Export and deletion

    func testGoalIsExportedWithTheProfile() throws {
        let setup = try makeSetup()
        let flow = try flowOnGoalScreen(setup)
        flow.select(try XCTUnwrap(GoalCatalog.suggestion(withId: "sport")))
        try flow.advance()
        _ = try flow.finish(addTask: false)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let export = try decoder.decode(ProfileExport.self, from: try setup.profileStore.exportData())
        XCTAssertEqual(export.welcomeGoalText, "reprendre le sport")
        XCTAssertEqual(export.welcomeGoalSuggestionId, "sport")
        XCTAssertNotNil(export.welcomeGoalDate)
    }

    func testOldExportWithoutGoalStillDecodes() throws {
        let json = """
        {"displayName":"Zoé","situation":[],"childAgeBands":[],"fixedHours":[],"difficulties":[],
         "skippedQuestions":[],"createdAt":"2027-01-15T08:00:00Z","modifiedAt":"2027-01-15T08:00:00Z"}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let export = try decoder.decode(ProfileExport.self, from: Data(json.utf8))
        XCTAssertNil(export.welcomeGoalText)
    }

    func testGoalCanBeDeletedAlone() throws {
        let setup = try makeSetup()
        let flow = try flowOnGoalScreen(setup)
        flow.updateGoalText("sport")
        try flow.advance()
        setup.profile.clearWelcomeGoal()
        try setup.profileStore.save(setup.profile)
        XCTAssertNil(setup.profile.welcomeGoalText)
        XCTAssertNil(setup.profile.welcomeGoalSuggestionId)
        XCTAssertNil(setup.profile.welcomeGoalDate)
        XCTAssertEqual(setup.profile.displayName, "Zoé")
    }

    func testDeletingTheProfileDeletesTheGoal() throws {
        let setup = try makeSetup()
        let flow = try flowOnGoalScreen(setup)
        flow.updateGoalText("sport")
        try flow.advance()
        try setup.profileStore.deleteAll()
        XCTAssertNil(try setup.profileStore.current())
    }

    func testTheNameStepIsSkippedOnceTheSpiritWasMet() throws {
        let setup = try makeSetup()
        setup.profile.spiritMetAt = Date(timeIntervalSince1970: 0)
        setup.profile.assistantName = "Hibi"
        let flow = makeFlow(setup)
        setup.profile.displayName = "Zoé"
        try flow.advance()
        XCTAssertEqual(flow.step, .goal)
        XCTAssertEqual(setup.profile.assistantName, "Hibi")
        try flow.back()
        XCTAssertEqual(flow.step, .introduction)
    }
}
