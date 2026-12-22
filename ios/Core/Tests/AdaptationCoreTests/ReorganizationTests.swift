import XCTest
import IntentCore
import PlannerCore
import TaskCore
@testable import AdaptationCore

/// The three quick actions and the gauge proposal, on typical days. Friday 10:00, hours 07:00 to 22:00.
final class ReorganizationTests: XCTestCase {
    // MARK: Typical days

    /// A loaded day: one meeting, two demanding flexible tasks, two light ones.
    private var loaded: [TaskSnapshot] {
        [
            snap("Reunion", minutes: 60, start: 11 * 60),
            snap("Rapport", minutes: 90, quadrant: .plan),
            snap("Courses", minutes: 30, quadrant: .quick),
            snap("Appeler", minutes: 15, quadrant: .later),
            snap("Dossier", minutes: 120, domain: .work)
        ]
    }

    private var onlyCommitments: [TaskSnapshot] {
        [snap("Rdv", minutes: 60, start: 14 * 60), snap("Urgent", minutes: 30, quadrant: .now)]
    }

    private func titles(_ plan: ReorganizationPlan) -> [String] { plan.moves.map(\.title) }

    // MARK: Empty day, only commitments

    func testAnEmptyDayHasNothingToMove() {
        for request in [QuickActionRequest.tired, .shortOnTime(availableMinutes: 60), .unexpected(minutes: 60, start: .now), .lighten] {
            XCTAssertEqual(plan(request, []), .nothing(messageID: AdaptationMessage.infoEmptyDay), "\(request)")
        }
    }

    func testDoneAsidePastAndOtherDaysDoNotCount() {
        let tasks = [
            snap("Done", state: .done), snap("Aside", replan: true), snap("Other", dayOffset: 1),
            snap("Past", minutes: 60, start: 8 * 60)
        ]
        XCTAssertEqual(plan(.tired, tasks), .nothing(messageID: AdaptationMessage.infoEmptyDay))
    }

    func testAFullDayOfCommitmentsIsNeverTouched() {
        for request in [QuickActionRequest.tired, .shortOnTime(availableMinutes: 60), .unexpected(minutes: 30, start: .now), .lighten] {
            XCTAssertEqual(
                plan(request, onlyCommitments), .nothing(messageID: AdaptationMessage.infoOnlyCommitments), "\(request)")
        }
    }

    // MARK: Tired

    func testTiredMovesOnlyTheFlexibleDemandingTasks() throws {
        let result = try expectPlan(plan(.tired, loaded))
        XCTAssertEqual(titles(result), ["Rapport", "Dossier"])
        XCTAssertTrue(result.moves.allSatisfy { $0.reasonID == AdaptationMessage.reasonTired })
        XCTAssertTrue(result.moves.allSatisfy { $0.target == .tomorrow })
        XCTAssertEqual(result.introMessageID, AdaptationMessage.proposalTired)
        // The meeting and the light tasks stay.
        XCTAssertEqual(result.preview().stays.map(\.title), ["Reunion", "Courses", "Appeler"])
        XCTAssertEqual(result.preview().moved.map(\.title), ["Rapport", "Dossier"])
    }

    func testTiredWithOnlyLightFlexibleTasksChangesNothing() {
        let tasks = [snap("Courses", minutes: 20, quadrant: .quick), snap("Appeler", minutes: 10, quadrant: .later)]
        XCTAssertEqual(plan(.tired, tasks), .nothing(messageID: AdaptationMessage.infoNothingToMove))
    }

    // MARK: Short on time

    func testShortOnTimeKeepsTheCommitmentsThenWhatFitsByPriority() throws {
        // One hour left and a one-hour meeting: nothing flexible fits.
        let oneHour = try expectPlan(plan(.shortOnTime(availableMinutes: 60), loaded))
        XCTAssertEqual(titles(oneHour), ["Rapport", "Courses", "Appeler", "Dossier"])
        XCTAssertFalse(oneHour.moves.contains { $0.title == "Reunion" }, "the commitment is kept")
        XCTAssertTrue(oneHour.moves.allSatisfy { $0.reasonID == AdaptationMessage.reasonShortOnTime })

        // Three hours: meeting (60) + Rapport (90) + Courses (30) fill it; the rest waits.
        let threeHours = try expectPlan(plan(.shortOnTime(availableMinutes: 180), loaded))
        XCTAssertEqual(titles(threeHours), ["Appeler", "Dossier"])
        XCTAssertEqual(threeHours.preview().stays.map(\.title), ["Reunion", "Rapport", "Courses"])
    }

    func testShortOnTimeForTheRestOfTheDayMovesNothingWhenEverythingFits() {
        XCTAssertEqual(
            plan(.shortOnTime(availableMinutes: nil), loaded), .nothing(messageID: AdaptationMessage.infoNothingToMove))
    }

    func testShortOnTimeIsCappedByTheHoursLeftInTheDay() throws {
        // 20:00: two hours left in the day, even if the person says three.
        let evening = friday(hoursAfter10: 10)
        let tasks = [snap("Long", minutes: 90, quadrant: .plan), snap("Short", minutes: 45, quadrant: .later)]
        let result = try expectPlan(plan(.shortOnTime(availableMinutes: 180), tasks, now: evening))
        XCTAssertEqual(titles(result), ["Short"], "90 fits in 120, 45 does not fit in the 30 left")
    }

    func testShortOnTimeCommitmentsAreKeptEvenIfTheyDoNotFit() throws {
        let tasks = [snap("Meeting", minutes: 120, start: 12 * 60), snap("Extra", minutes: 20, quadrant: .plan)]
        let result = try expectPlan(plan(.shortOnTime(availableMinutes: 60), tasks))
        XCTAssertEqual(titles(result), ["Extra"])
    }

    // MARK: Something came up

    func testSomethingCameUpMovesATaskWithAFixedHourInsideTheWindow() throws {
        // Now, 2 hours: 10:00 to 12:00. The meeting (11:00 to 12:00) falls inside.
        let result = try expectPlan(plan(.unexpected(minutes: 120, start: .now), loaded))
        XCTAssertEqual(titles(result), ["Reunion"])
        XCTAssertEqual(result.moves.first?.reasonID, AdaptationMessage.reasonUnexpectedOverlap)
        XCTAssertEqual(result.moves.first?.startMinute, 11 * 60)
    }

    func testSomethingCameUpLaterStartsTwoHoursFromNowOnTheQuarter() {
        // Later: 12:00 to 14:00. The meeting ends at 12:00 exactly: no overlap, and the rest fits.
        XCTAssertEqual(
            plan(.unexpected(minutes: 120, start: .later), loaded), .nothing(messageID: AdaptationMessage.infoNothingToMove))
    }

    func testSomethingCameUpNeverMovesATaskWithADeadlineToday() {
        let tasks = [snap("Due", minutes: 60, start: 11 * 60, due: day(0)), snap("Urgent", minutes: 60, start: 11 * 60, quadrant: .now)]
        XCTAssertEqual(
            plan(.unexpected(minutes: 120, start: .now), tasks), .nothing(messageID: AdaptationMessage.infoOnlyCommitments))
    }

    func testSomethingCameUpMovesWhatNoLongerFitsInTheDay() throws {
        // 20:00: two hours left. 30 minutes taken, 90 left: the important task fits, the other waits.
        let evening = friday(hoursAfter10: 10)
        let tasks = [snap("Important", minutes: 60, quadrant: .plan), snap("Other", minutes: 90, quadrant: .later)]
        let result = try expectPlan(plan(.unexpected(minutes: 30, start: .now), tasks, now: evening))
        XCTAssertEqual(titles(result), ["Other"])
        XCTAssertEqual(result.moves.first?.reasonID, AdaptationMessage.reasonUnexpectedNoRoom)
    }

    // MARK: Lighten (from the gauge)

    func testLightenMovesOneTaskTheLeastImportantDemandingOne() throws {
        let result = try expectPlan(plan(.lighten, loaded))
        XCTAssertEqual(titles(result), ["Dossier"])
        XCTAssertEqual(result.moves.first?.reasonID, AdaptationMessage.reasonLighten)
        XCTAssertEqual(result.introMessageID, AdaptationMessage.proposalLighten)
    }

    func testLightenWithoutADemandingTaskMovesTheLeastImportantOne() throws {
        let tasks = [snap("Courses", minutes: 20, quadrant: .quick), snap("Appeler", minutes: 10, quadrant: .later)]
        XCTAssertEqual(titles(try expectPlan(plan(.lighten, tasks))), ["Appeler"])
    }

    func testLightenOnATomorrowGoesToTheDayAfter() throws {
        let tasks = [snap("Rapport", minutes: 90, quadrant: .plan, dayOffset: 1)]
        let result = try expectPlan(plan(.lighten, tasks, dayOffset: 1))
        XCTAssertEqual(result.day, day(1))
        XCTAssertEqual(result.moves.first?.target, .dayAfterTomorrow)
    }

    func testNothingIsProposedBeyondAWeekAhead() {
        let tasks = [snap("Far", minutes: 90, quadrant: .plan, dayOffset: 7)]
        XCTAssertEqual(plan(.lighten, tasks, dayOffset: 7), .nothing(messageID: AdaptationMessage.infoNothingToMove))
    }

    // MARK: Where the tasks go: never above 80 % of a day

    func testATaskGoesToTheNextDayWithRoom() throws {
        // Tomorrow already holds 700 of the 720 minutes allowed: both tasks go to the day after.
        let tasks = loaded + [snap("Packed", minutes: 700, dayOffset: 1)]
        let result = try expectPlan(plan(.tired, tasks))
        XCTAssertEqual(titles(result), ["Rapport", "Dossier"])
        XCTAssertTrue(result.moves.allSatisfy { $0.target == .dayAfterTomorrow })
    }

    func testTasksSpreadOverSeveralDaysWhenOneIsNotEnough() throws {
        // 720 minutes allowed tomorrow, 600 already planned: Rapport (90) fits, then Dossier (120) does not.
        let tasks = loaded + [snap("Busy", minutes: 600, dayOffset: 1)]
        let result = try expectPlan(plan(.tired, tasks))
        XCTAssertEqual(result.moves.map(\.target), [.tomorrow, .dayAfterTomorrow])
    }

    func testWhenTheNextDaysAreFullTheLastOneTakesTheTask() throws {
        let tasks = loaded + [
            snap("Full1", minutes: 720, dayOffset: 1), snap("Full2", minutes: 720, dayOffset: 2),
            snap("Full3", minutes: 720, dayOffset: 3)
        ]
        let result = try expectPlan(plan(.lighten, tasks))
        // Friday + 3 days = Monday (weekday 2).
        XCTAssertEqual(result.moves.first?.target, .weekday(2))
    }

    // MARK: Previews and determinism

    func testThePreviewFollowsWhatThePersonLeavesOut() throws {
        let result = try expectPlan(plan(.tired, loaded))
        let withoutRapport = result.preview(excluding: [stableID("Rapport")])
        XCTAssertEqual(withoutRapport.moved.map(\.title), ["Dossier"])
        XCTAssertTrue(withoutRapport.stays.contains { $0.title == "Rapport" })
        XCTAssertEqual(result.before.map(\.title), ["Reunion", "Rapport", "Courses", "Appeler", "Dossier"])
    }

    func testTheSameDayGivesTheSamePlanWhateverTheOrderOfTheInput() {
        let requests: [QuickActionRequest] = [
            .tired, .shortOnTime(availableMinutes: 180), .shortOnTime(availableMinutes: nil),
            .unexpected(minutes: 120, start: .now), .lighten
        ]
        for request in requests {
            let first = plan(request, loaded)
            XCTAssertEqual(first, plan(request, loaded.reversed()), "\(request)")
            XCTAssertEqual(first, plan(request, loaded), "\(request)")
        }
    }
}
