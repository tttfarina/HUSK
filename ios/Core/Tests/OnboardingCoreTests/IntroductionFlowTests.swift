import XCTest
import SwiftData
import ProfileCore
@testable import OnboardingCore

@MainActor
final class IntroductionFlowTests: XCTestCase {
    private var container: ModelContainer?
    private let fixed = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeProfile() throws -> (Profile, ProfileStore) {
        let container = try ModelContainer(
            for: Profile.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        self.container = container // keep alive: the context does not retain it
        let date = fixed
        let store = ProfileStore(context: container.mainContext, now: { date })
        return (try store.loadOrCreate(), store)
    }

    private func makeFlow(_ profile: Profile, _ store: ProfileStore, replay: Bool = false) -> IntroductionFlow {
        let date = fixed
        return IntroductionFlow(profile: profile, store: store, isReplay: replay, now: { date })
    }

    func testHasFourPagesWithStableIds() {
        XCTAssertEqual(IntroPage.allCases.count, 4)
        XCTAssertEqual(IntroPage.allCases.map(\.id), ["assistant", "calmDay", "ownPace", "yourData"])
    }

    func testNeededForANewProfileOnly() throws {
        let (profile, _) = try makeProfile()
        XCTAssertTrue(IntroductionFlow.isNeeded(for: profile))
        profile.introSeenAt = fixed
        XCTAssertFalse(IntroductionFlow.isNeeded(for: profile))
    }

    func testNotNeededWhenTheWelcomeWasAlreadyStarted() throws {
        let (profile, _) = try makeProfile()
        profile.welcomeStepRaw = "goal"
        XCTAssertFalse(IntroductionFlow.isNeeded(for: profile))

        let (other, _) = try makeProfile()
        other.displayName = "Zoé"
        XCTAssertFalse(IntroductionFlow.isNeeded(for: other))
    }

    func testNotNeededForACompletedProfile() throws {
        let (profile, _) = try makeProfile()
        profile.completedAt = fixed
        XCTAssertFalse(IntroductionFlow.isNeeded(for: profile))
    }

    func testNextWalksThroughThePagesThenFinishes() throws {
        let (profile, store) = try makeProfile()
        let flow = makeFlow(profile, store)
        XCTAssertTrue(flow.isFirst)
        XCTAssertFalse(try flow.next())
        XCTAssertEqual(flow.page, .calmDay)
        XCTAssertFalse(try flow.next())
        XCTAssertFalse(try flow.next())
        XCTAssertTrue(flow.isLast)
        XCTAssertNil(profile.introSeenAt)
        XCTAssertTrue(try flow.next())
        XCTAssertEqual(profile.introSeenAt, fixed)
    }

    func testPreviousStopsAtTheFirstPage() throws {
        let (profile, store) = try makeProfile()
        let flow = makeFlow(profile, store)
        flow.previous()
        XCTAssertEqual(flow.page, .assistant)
        flow.show(.ownPace)
        flow.previous()
        XCTAssertEqual(flow.page, .calmDay)
    }

    func testSkipCountsAsSeenAndPersists() throws {
        let (profile, store) = try makeProfile()
        try makeFlow(profile, store).skip()
        XCTAssertEqual(profile.introSeenAt, fixed)
        let reloaded = try store.current()
        XCTAssertEqual(reloaded?.introSeenAt, fixed)
        XCTAssertFalse(IntroductionFlow.isNeeded(for: profile))
    }

    func testReplayNeverChangesTheSavedDate() throws {
        let (profile, store) = try makeProfile()
        let earlier = Date(timeIntervalSince1970: 1_700_000_000)
        profile.introSeenAt = earlier
        let flow = makeFlow(profile, store, replay: true)
        try flow.skip()
        XCTAssertEqual(profile.introSeenAt, earlier)
    }

    func testReplayOfAnUnseenIntroductionDoesNotMarkIt() throws {
        let (profile, store) = try makeProfile()
        try makeFlow(profile, store, replay: true).skip()
        XCTAssertNil(profile.introSeenAt)
    }

    func testSeenMarkSurvivesDiscardChanges() throws {
        let (profile, store) = try makeProfile()
        try makeFlow(profile, store).skip()
        store.discardChanges()
        XCTAssertEqual(profile.introSeenAt, fixed)
    }
}
