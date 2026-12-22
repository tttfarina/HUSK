import XCTest
import OnboardingCore
import ProfileCore
@testable import ConversationCore

/// The answer of the server is decoded strictly: the first thing that does not follow the contract refuses the
/// whole answer (the app then answers locally).
final class OnlineContractTests: XCTestCase {
    private func decode(_ data: Data) throws -> OnlineTurnResponse { try OnlineJSON.decoded(data) }

    private func assertRefused(
        _ data: Data, _ expected: OnlineContractError? = nil, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertThrowsError(try decode(data), file: file, line: line) { error in
            guard let error = error as? OnlineContractError else {
                return XCTFail("not a contract error", file: file, line: line)
            }
            if let expected { XCTAssertEqual(error, expected, file: file, line: line) }
        }
    }

    // MARK: A good answer

    func testAValidTaskAnswerIsDecoded() throws {
        let response = try decode(OnlineJSON.turn(
            reply: "Je te propose d'ajouter cet appel demain.", actions: [OnlineJSON.task(start: "14:00")]))
        XCTAssertEqual(response.reply, "Je te propose d'ajouter cet appel demain.")
        XCTAssertEqual(
            response.actions,
            [.createTask(id: "a1", title: "Appeler le plombier", date: "2024-03-16", startTime: "14:00", durationMinutes: 15)])
        XCTAssertNil(response.clarification)
        XCTAssertEqual(response.meta.quotaRemaining, 14)
        XCTAssertEqual(response.meta.local, false)
    }

    func testEveryKindOfActionIsDecoded() throws {
        let actions: [[String: Any]] = [
            OnlineJSON.task(),
            ["type": "create_subtasks", "parent_ref": "t1", "subtasks": [["title": "Trier", "duration_minutes": 20]]],
            ["type": "create_event_plan", "title": "Déménagement", "event_kind": "moving", "event_date": "2024-04-10",
             "milestones": [["title": "Cartons", "date": "2024-04-01", "duration_minutes": 60,
                             "subtasks": [["title": "Acheter des cartons", "duration_minutes": 30]]]]],
            ["type": "schedule", "ref": "t1", "date": "2024-03-18", "start_time": "09:30", "duration_minutes": 45],
            ["type": "reschedule", "ref": "t2", "new_date": "2024-03-19", "reason": "Journée chargée"],
            ["type": "add_shopping", "items": [["name": "Lait"], ["name": "Pain"]]],
            ["type": "add_note", "text": "Penser au cadeau"]
        ]
        let response = try decode(OnlineJSON.turn(actions: actions))
        XCTAssertEqual(response.actions.count, 7)
        guard case .createEventPlan(_, _, let kind, let date, _, let milestones) = response.actions[2] else {
            return XCTFail("event plan expected")
        }
        XCTAssertEqual(kind, "moving")
        XCTAssertEqual(date, "2024-04-10")
        XCTAssertEqual(milestones.first?.subtasks.first?.title, "Acheter des cartons")
    }

    func testAClarificationIsDecoded() throws {
        let question: [String: Any] = [
            "question": "Pour quelle date ?",
            "choices": [["id": "c1", "label": "Cette semaine"], ["id": "c2", "label": "Le mois prochain"]]
        ]
        let response = try decode(OnlineJSON.turn(clarification: question))
        XCTAssertEqual(response.clarification?.question, "Pour quelle date ?")
        XCTAssertEqual(response.clarification?.choices.map(\.label), ["Cette semaine", "Le mois prochain"])
        XCTAssertTrue(response.actions.isEmpty)
    }

    func testTheMetaCounterMayGrowButTheRestMayNot() throws {
        let meta: [String: Any] = ["request_id": "r", "quota_remaining": 3, "new_counter": 9]
        XCTAssertEqual(try decode(OnlineJSON.turn(meta: meta)).meta.quotaRemaining, 3)
    }

    // MARK: Strictness

    func testAnUnknownFieldAnywhereRefusesTheAnswer() {
        assertRefused(OnlineJSON.turn(extra: ["debug": true]), .malformed)
        var action = OnlineJSON.task()
        action["priority"] = "high"
        assertRefused(OnlineJSON.turn(actions: [action]), .malformed)
        let question: [String: Any] = [
            "question": "Quand ?", "choices": [["id": "a", "label": "A", "hint": "x"], ["id": "b", "label": "B"]]
        ]
        assertRefused(OnlineJSON.turn(clarification: question), .malformed)
    }

    func testAnUnknownTypeOfActionIsNeverGuessed() {
        assertRefused(OnlineJSON.turn(actions: [["type": "delete_all_tasks"]]), .malformed)
        assertRefused(OnlineJSON.turn(actions: [["title": "pas de type", "duration_minutes": 10]]), .malformed)
    }

    func testAWrongTypeIsRefused() {
        var action = OnlineJSON.task()
        action["duration_minutes"] = "15"
        assertRefused(OnlineJSON.turn(actions: [action]), .malformed)
        action["duration_minutes"] = true
        assertRefused(OnlineJSON.turn(actions: [action]), .malformed)
        action["duration_minutes"] = 15.5
        assertRefused(OnlineJSON.turn(actions: [action]), .malformed)
    }

    func testAMissingRequiredFieldIsRefused() {
        assertRefused(Data(#"{"schema_version":1,"reply":"x","actions":[]}"#.utf8), .malformed)
        assertRefused(Data("not json".utf8), .malformed)
        assertRefused(Data("[]".utf8), .malformed)
        var action = OnlineJSON.task()
        action.removeValue(forKey: "title")
        assertRefused(OnlineJSON.turn(actions: [action]), .malformed)
    }

    func testAnotherVersionOfTheContractIsRefusedAsSuch() {
        assertRefused(OnlineJSON.turn(version: 2), .unsupportedVersion)
    }

    // MARK: Bounds

    func testDurationsStayBetweenFiveAndFourHundredEightyMinutes() throws {
        for minutes in [5, 480] {
            XCTAssertNoThrow(try decode(OnlineJSON.turn(actions: [OnlineJSON.task(minutes: minutes)])))
        }
        for minutes in [4, 481, 0, -5] {
            assertRefused(OnlineJSON.turn(actions: [OnlineJSON.task(minutes: minutes)]), .outOfBounds("duration_minutes"))
        }
    }

    func testDatesAndTimesMustBeReal() {
        for date in ["2024-02-30", "2024-3-5", "16/03/2024", "2024-03-16T10:00", "2024-13-01", ""] {
            assertRefused(OnlineJSON.turn(actions: [OnlineJSON.task(date: date)]))
        }
        for time in ["24:00", "9:30", "12:60", "noon"] {
            assertRefused(OnlineJSON.turn(actions: [OnlineJSON.task(start: time)]))
        }
        XCTAssertNoThrow(try decode(OnlineJSON.turn(actions: [OnlineJSON.task(date: "2024-02-29", start: "23:59")])))
    }

    func testTextLengthsAreChecked() {
        assertRefused(OnlineJSON.turn(reply: String(repeating: "a", count: 601)), .outOfBounds("reply"))
        assertRefused(OnlineJSON.turn(reply: "   "), .outOfBounds("reply"))
        XCTAssertNoThrow(try decode(OnlineJSON.turn(reply: String(repeating: "a", count: 600))))
        assertRefused(OnlineJSON.turn(actions: [OnlineJSON.task(title: String(repeating: "t", count: 81))]), .outOfBounds("title"))
        assertRefused(
            OnlineJSON.turn(actions: [["type": "add_note", "text": String(repeating: "n", count: 301)]]), .outOfBounds("text"))
    }

    func testNoMoreThanEightActions() {
        let nine = (0..<9).map { OnlineJSON.task(id: "a\($0)") }
        assertRefused(OnlineJSON.turn(actions: nine), .outOfBounds("actions"))
        XCTAssertNoThrow(try decode(OnlineJSON.turn(actions: Array(nine.prefix(8)))))
    }

    func testActionIdentifiersAreUniqueAndWellFormed() {
        assertRefused(OnlineJSON.turn(actions: [OnlineJSON.task(id: "a1"), OnlineJSON.task(id: "a1")]), .outOfBounds("action.id"))
        assertRefused(OnlineJSON.turn(actions: [OnlineJSON.task(id: "A-1")]), .outOfBounds("action.id"))
    }

    func testAQuestionComesAloneWithTwoToFourChoices() {
        func question(_ count: Int) -> [String: Any] {
            ["question": "Quand ?", "choices": (0..<count).map { ["id": "c\($0)", "label": "Choix \($0)"] }]
        }
        assertRefused(OnlineJSON.turn(clarification: question(1)), .outOfBounds("clarification.choices"))
        assertRefused(OnlineJSON.turn(clarification: question(5)), .outOfBounds("clarification.choices"))
        XCTAssertNoThrow(try decode(OnlineJSON.turn(clarification: question(2))))
        XCTAssertNoThrow(try decode(OnlineJSON.turn(clarification: question(4))))
        assertRefused(
            OnlineJSON.turn(actions: [OnlineJSON.task()], clarification: question(2)), .outOfBounds("clarification.exclusive"))
        let longLabel: [String: Any] = [
            "question": "Quand ?",
            "choices": [["id": "a", "label": String(repeating: "x", count: 41)], ["id": "b", "label": "B"]]
        ]
        assertRefused(OnlineJSON.turn(clarification: longLabel), .outOfBounds("clarification.label"))
    }

    func testSubtasksAndMilestonesAreBounded() {
        let thirteen = (0..<13).map { ["title": "Étape \($0)", "duration_minutes": 10] as [String: Any] }
        assertRefused(
            OnlineJSON.turn(actions: [["type": "create_subtasks", "parent_ref": "t1", "subtasks": thirteen]]),
            .outOfBounds("subtasks"))
        assertRefused(
            OnlineJSON.turn(actions: [["type": "create_subtasks", "parent_ref": "t1", "subtasks": [Any]()]]),
            .outOfBounds("subtasks"))
        assertRefused(
            OnlineJSON.turn(actions: [["type": "create_subtasks", "parent_ref": "bad ref!", "subtasks": [thirteen[0]]]]),
            .outOfBounds("parent_ref"))
        let none: [String: Any] = ["type": "create_event_plan", "title": "Fête", "event_kind": "party",
                                   "event_date": "2024-04-10", "milestones": [Any]()]
        assertRefused(OnlineJSON.turn(actions: [none]), .outOfBounds("milestones"))
        var wrongKind = none
        wrongKind["event_kind"] = "wedding"
        wrongKind["milestones"] = [["title": "x", "date": "2024-04-01", "duration_minutes": 30]]
        assertRefused(OnlineJSON.turn(actions: [wrongKind]), .outOfBounds("event_kind"))
    }

    func testShoppingAndQuotaBounds() {
        let twentyOne = (0..<21).map { ["name": "Article \($0)"] }
        assertRefused(OnlineJSON.turn(actions: [["type": "add_shopping", "items": twentyOne]]), .outOfBounds("items"))
        assertRefused(OnlineJSON.turn(actions: [["type": "add_shopping", "items": [Any]()]]), .outOfBounds("items"))
        assertRefused(
            OnlineJSON.turn(meta: ["request_id": "r", "quota_remaining": -1]), .outOfBounds("meta.quota"))
    }

    // MARK: Dates and clock

    func testCivilDatesAreStrictAndCountDaysOnTheCivilCalendar() {
        XCTAssertEqual(CivilDate(iso: "2024-02-29")?.iso, "2024-02-29")
        XCTAssertNil(CivilDate(iso: "2023-02-29"))
        XCTAssertNil(CivilDate(iso: " 2024-02-29"))
        XCTAssertNil(CivilDate(iso: "2024-02-29 "))
        XCTAssertNil(CivilDate(iso: "٢٠٢٤-٠٢-٢٩"))
        let a = CivilDate(iso: "2024-03-15")!
        XCTAssertEqual(CivilDate(iso: "2024-03-16")!.days(since: a), 1)
        XCTAssertEqual(CivilDate(iso: "2025-03-15")!.days(since: a), 365)
        XCTAssertEqual(CivilDate(iso: "2026-03-15")!.days(since: a), 730)
        XCTAssertEqual(CivilDate(iso: "2024-03-01")!.days(since: a), -14)
        XCTAssertLessThan(a, CivilDate(iso: "2024-03-16")!)
        XCTAssertEqual(CivilDate(date: OnlineClock.now, calendar: OnlineClock.calendar).iso, "2024-03-15")
    }

    func testClockTextRoundTrips() {
        XCTAssertEqual(ClockText.minutes(from: "00:00"), 0)
        XCTAssertEqual(ClockText.minutes(from: "23:59"), 1439)
        XCTAssertNil(ClockText.minutes(from: "7:05"))
        XCTAssertEqual(ClockText.text(fromMinutes: 545), "09:05")
        XCTAssertEqual(ClockText.text(fromMinutes: 5000), "23:59")
    }

    // MARK: Failures of the HTTP layer

    func testStatusCodesBecomeFailuresTheAppUnderstands() {
        func failure(_ status: Int, _ code: String? = nil, retry: Int? = nil, header: String? = nil) -> OnlineFailure {
            let body = code.map { OnlineJSON.error($0, retryAfter: retry) } ?? Data()
            return OnlineErrorBody.failure(
                status: status, data: body, headers: header.map { ["retry-after": $0] } ?? [:])
        }
        XCTAssertEqual(failure(401), .unauthorized)
        XCTAssertEqual(failure(403, "consent_required"), .consentRequired)
        XCTAssertEqual(failure(403, "age_restricted"), .unavailable(retryAfter: nil))
        XCTAssertEqual(failure(429, "quota_exceeded"), .quota)
        XCTAssertEqual(failure(429, "rate_limited", retry: 20), .rateLimited(retryAfter: 20))
        XCTAssertEqual(failure(429, header: "30"), .rateLimited(retryAfter: 30))
        XCTAssertEqual(failure(502, "ai_invalid_response"), .unavailable(retryAfter: nil))
        XCTAssertEqual(failure(503, "ai_busy", retry: 5), .unavailable(retryAfter: 5))
        XCTAssertEqual(failure(504, "ai_timeout"), .unavailable(retryAfter: nil))
        XCTAssertEqual(failure(500, "internal_error"), .unavailable(retryAfter: nil))
        XCTAssertEqual(failure(422, "unsupported_schema_version"), .unsupportedVersion)
        XCTAssertEqual(failure(400, "invalid_request"), .rejected)
        XCTAssertEqual(failure(413), .rejected)
        XCTAssertEqual(failure(418, "weird"), .unavailable(retryAfter: nil), "an unknown status never crashes")
    }

    func testEveryFailureHasAHonestSentenceInTheBank() throws {
        let bank = try ConversationBank.loadBundled()
        let failures: [OnlineFailure] = [
            .network, .unavailable(retryAfter: nil), .invalidResponse, .quota, .rateLimited(retryAfter: nil),
            .unauthorized, .consentRequired, .unsupportedVersion, .privateContent
        ]
        for failure in failures {
            for tone in AssistantTone.allCases {
                for language in OnboardingLanguage.allCases {
                    let text = bank.sentence(failure.sentenceID, tone: tone, language: language, seed: 0)
                    XCTAssertFalse(text.isEmpty, "\(failure) \(tone) \(language)")
                    XCTAssertLessThanOrEqual(text.count, ConversationBank.maxSentenceLength)
                }
            }
        }
        XCTAssertEqual(OnlineFailure.quota.sentenceID, .onlineQuota)
        XCTAssertEqual(OnlineFailure.privateContent.sentenceID, .onlinePrivate)
        XCTAssertEqual(OnlineFailure.network.sentenceID, .onlineUnavailable)
    }
}
