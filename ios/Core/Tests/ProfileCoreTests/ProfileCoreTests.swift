import XCTest
import SwiftData
@testable import ProfileCore

@MainActor
final class ProfileCoreTests: XCTestCase {
    private var container: ModelContainer?

    private let now = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01-15
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }

    private var clock: () -> Date {
        let fixed = now
        return { fixed }
    }

    private func makeStore() throws -> ProfileStore {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Profile.self, configurations: config)
        self.container = container // keep alive: the context does not retain it
        return ProfileStore(context: container.mainContext, now: clock)
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? now
    }

    // MARK: Validation

    func testNameIsTheOnlyRequiredField() {
        XCTAssertEqual(ProfileValidator.nameIssue(""), .nameMissing)
        XCTAssertEqual(ProfileValidator.nameIssue("  \n "), .nameMissing)
        XCTAssertNil(ProfileValidator.nameIssue("Zoé"))
        XCTAssertEqual(ProfileValidator.nameIssue(String(repeating: "a", count: 51)), .nameTooLong)
        XCTAssertNil(ProfileValidator.nameIssue(String(repeating: "a", count: 50)))
    }

    func testEmptyProfileWithNameIsValid() {
        let profile = Profile(displayName: "Zoé")
        XCTAssertEqual(ProfileValidator.issues(in: profile, requireName: true, now: now, calendar: calendar), [])
    }

    func testInvalidValuesAreReported() {
        let profile = Profile(displayName: "Zoé")
        profile.birthDate = now.addingTimeInterval(86_400)
        profile.wakeTime = "25:00"
        profile.sleepTime = "7:5"
        profile.commuteMinutes = 241
        profile.fixedHours = [FixedHours(weekday: 8, start: "09:00", end: "17:00")]
        let issues = Set(ProfileValidator.issues(in: profile, requireName: true, now: now, calendar: calendar))
        XCTAssertEqual(issues, [.birthDateInvalid, .timeInvalid, .commuteOutOfRange, .fixedHoursInvalid])
    }

    func testFixedHoursNeedStartBeforeEnd() {
        XCTAssertTrue(ProfileValidator.isValid(fixedHours: FixedHours(weekday: 1, start: "09:00", end: "17:30")))
        XCTAssertFalse(ProfileValidator.isValid(fixedHours: FixedHours(weekday: 1, start: "17:00", end: "09:00")))
        XCTAssertFalse(ProfileValidator.isValid(fixedHours: FixedHours(weekday: 0, start: "09:00", end: "17:00")))
    }

    func testTimeOfDayParsing() {
        XCTAssertEqual(TimeOfDay(string: "07:05")?.minutesSinceMidnight, 425)
        XCTAssertEqual(TimeOfDay(hour: 7, minute: 5)?.string, "07:05")
        XCTAssertNil(TimeOfDay(string: "24:00"))
        XCTAssertNil(TimeOfDay(string: "+7:30"))
        XCTAssertNil(TimeOfDay(string: "0730"))
    }

    func testAncientBirthDateIsInvalid() {
        XCTAssertFalse(ProfileValidator.isValid(birthDate: date(1850, 1, 1), now: now, calendar: calendar))
        XCTAssertTrue(ProfileValidator.isValid(birthDate: date(1990, 5, 20), now: now, calendar: calendar))
    }

    func testStoreRefusesInvalidProfileAndCanDiscard() throws {
        let store = try makeStore()
        let profile = try store.loadOrCreate()
        profile.commuteMinutes = 999
        XCTAssertThrowsError(try store.save(profile)) { error in
            XCTAssertEqual(error as? ProfileError, .invalid([.commuteOutOfRange]))
        }
        store.discardChanges()
        XCTAssertNil(profile.commuteMinutes)
    }

    // MARK: Questionnaire

    func testNameCannotBeSkippedNorLeftEmpty() throws {
        let store = try makeStore()
        let questionnaire = ProfileQuestionnaire(profile: try store.loadOrCreate(), store: store)
        XCTAssertEqual(questionnaire.current, .displayName)
        XCTAssertFalse(questionnaire.canAdvance)
        XCTAssertThrowsError(try questionnaire.skip()) { XCTAssertEqual($0 as? ProfileError, .nameRequired) }
        XCTAssertThrowsError(try questionnaire.next()) { XCTAssertEqual($0 as? ProfileError, .nameRequired) }
        XCTAssertEqual(questionnaire.current, .displayName)
    }

    func testSkippingEverythingElseNeverBlocksAndCompletes() throws {
        let store = try makeStore()
        let profile = try store.loadOrCreate()
        let questionnaire = ProfileQuestionnaire(profile: profile, store: store, now: clock)
        profile.displayName = "  Zoé "
        try questionnaire.next()
        XCTAssertEqual(profile.displayName, "Zoé")
        var guardCounter = 0
        while !questionnaire.isFinished, guardCounter < 50 {
            try questionnaire.skip()
            guardCounter += 1
        }
        XCTAssertTrue(questionnaire.isFinished)
        XCTAssertTrue(profile.isOnboarded)
        XCTAssertEqual(questionnaire.progress, 1)
        // The age question is not asked without children, and the name is not skipped: 11 of 13.
        XCTAssertEqual(profile.skippedRaw.count, ProfileQuestion.allCases.count - 2)
    }

    func testChildAgeQuestionOnlyAppearsWithChildren() throws {
        let store = try makeStore()
        let profile = try store.loadOrCreate()
        XCTAssertFalse(ProfileQuestion.visible(for: profile).contains(.childAgeBands))
        profile.childrenCount = .zero
        XCTAssertFalse(ProfileQuestion.visible(for: profile).contains(.childAgeBands))
        profile.childrenCount = .two
        XCTAssertTrue(ProfileQuestion.visible(for: profile).contains(.childAgeBands))
    }

    func testResumeKeepsAnswersAndPosition() throws {
        let store = try makeStore()
        let profile = try store.loadOrCreate()
        let first = ProfileQuestionnaire(profile: profile, store: store)
        profile.displayName = "Zoé"
        try first.next()
        try first.skip() // birth date
        profile.situation = [.work, .studies]
        try first.next()
        XCTAssertEqual(first.current, .childrenCount)

        // The app is restarted: a new questionnaire is built from the saved profile.
        let reloaded = try XCTUnwrap(store.current())
        let second = ProfileQuestionnaire(profile: reloaded, store: store)
        XCTAssertEqual(second.current, .childrenCount)
        XCTAssertEqual(reloaded.displayName, "Zoé")
        XCTAssertEqual(reloaded.situation, [.work, .studies])
        XCTAssertFalse(reloaded.isOnboarded)
        XCTAssertEqual(second.position, 3)
    }

    func testBackKeepsAnswers() throws {
        let store = try makeStore()
        let profile = try store.loadOrCreate()
        let questionnaire = ProfileQuestionnaire(profile: profile, store: store)
        profile.displayName = "Zoé"
        try questionnaire.next()
        XCTAssertTrue(questionnaire.canGoBack)
        try questionnaire.back()
        XCTAssertEqual(questionnaire.current, .displayName)
        XCTAssertEqual(profile.displayName, "Zoé")
        XCTAssertFalse(questionnaire.canGoBack)
    }

    func testSkipForgetsPreviousAnswer() throws {
        let store = try makeStore()
        let profile = try store.loadOrCreate()
        profile.displayName = "Zoé"
        let questionnaire = ProfileQuestionnaire(profile: profile, store: store)
        try questionnaire.next()
        profile.birthDate = date(1990, 5, 20)
        try questionnaire.skip()
        XCTAssertNil(profile.birthDate)
    }

    func testNoChildrenClearsAgeBands() throws {
        let store = try makeStore()
        let profile = try store.loadOrCreate()
        profile.displayName = "Zoé"
        profile.childAgeBands = [.age4to6]
        profile.childrenCount = .zero
        profile.currentQuestionRaw = ProfileQuestion.childrenCount.rawValue
        let questionnaire = ProfileQuestionnaire(profile: profile, store: store)
        XCTAssertEqual(questionnaire.current, .childrenCount)
        try questionnaire.next()
        XCTAssertTrue(profile.childAgeBands.isEmpty)
        XCTAssertEqual(questionnaire.current, .living)
    }

    func testInvalidAnswerBlocksCompletionButNotTheSavedProgress() throws {
        let store = try makeStore()
        let profile = try store.loadOrCreate()
        profile.displayName = "Zoé"
        profile.currentQuestionRaw = ProfileQuestion.tone.rawValue
        let questionnaire = ProfileQuestionnaire(profile: profile, store: store, now: clock)
        profile.commuteMinutes = 500
        XCTAssertThrowsError(try questionnaire.next())
        XCTAssertFalse(profile.isOnboarded)
        XCTAssertEqual(questionnaire.current, .tone)
    }

    // MARK: Anonymized summary

    private func richProfile() -> Profile {
        let profile = Profile(displayName: "Zoé Martin")
        profile.birthDate = date(1990, 5, 20)
        profile.situation = [.work]
        profile.childrenCount = .two
        profile.childAgeBands = [.age4to6, .age7to11]
        profile.living = .withOthers
        profile.wake = TimeOfDay(hour: 7, minute: 0)
        profile.sleep = TimeOfDay(hour: 23, minute: 0)
        profile.energyPeak = .morning
        profile.commuteMinutes = 30
        profile.difficulties = [.startingTasks]
        profile.reminders = .normal
        profile.tone = .gentle
        return profile
    }

    func testSummaryContainsNoDirectData() throws {
        let profile = richProfile()
        let summary = ProfileSummary(profile, now: now, calendar: calendar)
        let text = summary.text
        XCTAssertFalse(text.contains("Zoé"))
        XCTAssertFalse(text.contains("Martin"))
        XCTAssertFalse(text.contains("1990"))
        XCTAssertFalse(text.contains(profile.id.uuidString))
        XCTAssertTrue(text.contains("children: 2 (age ranges: 4_6, 7_11)"))
        XCTAssertTrue(text.contains("most energy: morning"))
        XCTAssertEqual(summary.ageBand, .age35to44)
    }

    func testSummaryOfEmptyProfileIsEmpty() {
        let summary = ProfileSummary(Profile(displayName: "Zoé"), now: now, calendar: calendar)
        XCTAssertTrue(summary.isEmpty)
        XCTAssertEqual(summary.text, "")
    }

    func testSummaryIgnoresChildAgesWithoutChildren() {
        let profile = Profile(displayName: "Zoé")
        profile.childrenCount = .zero
        profile.childAgeBands = [.age0to3]
        XCTAssertFalse(ProfileSummary(profile, now: now, calendar: calendar).text.contains("0_3"))
    }

    func testAgeBands() {
        XCTAssertNil(AgeBand.from(age: 14))
        XCTAssertEqual(AgeBand.from(age: 15), .age15to17)
        XCTAssertEqual(AgeBand.from(age: 24), .age18to24)
        XCTAssertEqual(AgeBand.from(age: 64), .age55to64)
        XCTAssertEqual(AgeBand.from(age: 90), .age65plus)
    }

    // MARK: API version

    func testAPIDataKeepsOnlyDayMonthAndBand() throws {
        let profile = richProfile()
        let api = try XCTUnwrap(ProfileAPIData(profile, now: now, calendar: calendar))
        XCTAssertEqual(api.birthday, ProfileAPIData.Birthday(month: 5, day: 20))
        XCTAssertEqual(api.ageBand, .age35to44)

        let json = String(decoding: try JSONEncoder().encode(api), as: UTF8.self)
        XCTAssertFalse(json.contains("1990"))
        XCTAssertTrue(json.contains("\"display_name\""))
        XCTAssertTrue(json.contains("\"children_count\":\"2\""))
        XCTAssertTrue(json.contains("\"energy_peak\":\"morning\""))
    }

    func testAPIDataNeedsAName() {
        XCTAssertNil(ProfileAPIData(Profile(displayName: " "), now: now, calendar: calendar))
    }

    func testAPIDataOmitsUnansweredFields() throws {
        let api = try XCTUnwrap(ProfileAPIData(Profile(displayName: "Zoé"), now: now, calendar: calendar))
        let json = String(decoding: try JSONEncoder().encode(api), as: UTF8.self)
        XCTAssertEqual(json, "{\"display_name\":\"Zoé\"}")
    }

    // MARK: Export and deletion

    func testExportContainsStoredData() throws {
        let store = try makeStore()
        let profile = try store.loadOrCreate()
        profile.displayName = "Zoé"
        profile.birthDate = date(1990, 5, 20)
        try store.save(profile)
        let data = try store.exportData()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let export = try decoder.decode(ProfileExport.self, from: data)
        XCTAssertEqual(export.displayName, "Zoé")
        XCTAssertNotNil(export.birthDate)
    }

    func testExportWithoutProfileFails() throws {
        let store = try makeStore()
        XCTAssertThrowsError(try store.exportData()) { XCTAssertEqual($0 as? ProfileError, .exportFailed) }
    }

    func testDeleteAllRemovesEverything() throws {
        let store = try makeStore()
        let profile = try store.loadOrCreate()
        profile.displayName = "Zoé"
        profile.childAgeBands = [.age0to3]
        try store.save(profile)
        XCTAssertNotNil(try store.current())
        let oldID = profile.id
        try store.deleteAll()
        XCTAssertNil(try store.current())
        // A fresh start gives an empty profile with no trace of the old answers.
        let fresh = try store.loadOrCreate()
        XCTAssertEqual(fresh.displayName, "")
        XCTAssertTrue(fresh.childAgeBands.isEmpty)
        XCTAssertNotEqual(fresh.id, oldID)
    }

    // MARK: Review reminder

    func testReviewIsDueAfterThreeMonthsOnlyOnceOnboarded() {
        let profile = Profile(displayName: "Zoé", createdAt: now)
        XCTAssertFalse(profile.isReviewDue(now: now.addingTimeInterval(200 * 86_400)))
        profile.completedAt = now
        XCTAssertFalse(profile.isReviewDue(now: now.addingTimeInterval(10 * 86_400)))
        XCTAssertTrue(profile.isReviewDue(now: now.addingTimeInterval(91 * 86_400)))
    }

    func testSessionResetsAfterDeletion() throws {
        let store = try makeStore()
        let session = try ProfileSession(store: store, now: clock)
        XCTAssertTrue(session.needsOnboarding)
        session.profile.displayName = "Zoé"
        try session.questionnaire.next()
        try session.deleteEverything()
        XCTAssertTrue(session.needsOnboarding)
        XCTAssertEqual(session.profile.displayName, "")
        XCTAssertEqual(session.questionnaire.current, .displayName)
    }

    func testChoiceRawValuesMatchAPIContract() {
        XCTAssertEqual(ChildrenCount.allCases.map(\.rawValue), ["0", "1", "2", "3_plus"])
        XCTAssertEqual(Situation.allCases.map(\.rawValue), ["studies", "work", "job_seeking", "home", "retired", "other"])
        XCTAssertEqual(Difficulty.allCases.count, 6)
        XCTAssertEqual(Tone.gentle.labelKey, "profile.option.tone.gentle")
    }
}
