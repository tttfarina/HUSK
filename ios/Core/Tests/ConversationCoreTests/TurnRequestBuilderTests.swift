import XCTest
import OnboardingCore
import ProfileCore
@testable import ConversationCore

/// The context sent with a sentence is minimal and built on the phone.
final class TurnRequestBuilderTests: XCTestCase {
    private func builder(
        names: [String] = ["Timothé"], language: OnboardingLanguage = .fr, tone: AssistantTone = .warm,
        calendar: Calendar = OnlineClock.calendar
    ) -> TurnRequestBuilder {
        TurnRequestBuilder(
            now: OnlineClock.now, calendar: calendar, language: language, tone: tone,
            filter: SensitiveDataFilter(protectedNames: names))
    }

    private func item(
        _ title: String, day: String? = nil, start: Int? = nil, minutes: Int = 30, done: Bool = false
    ) -> OnlineItemSource {
        OnlineItemSource(
            id: UUID(), title: title, plannedDate: day.map(OnlineClock.day), startMinute: start, minutes: minutes, isDone: done)
    }

    private func ready(_ build: TurnRequestBuild) throws -> (TurnRequest, [String: OnlineItemSource]) {
        guard case .ready(let request, let refs) = build else { throw TestFailure.unexpected("blocked") }
        return (request, refs)
    }

    private func json(_ request: TurnRequest) throws -> [String: Any] {
        let data = try JSONEncoder().encode(request)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    // MARK: The sentence and the clock

    func testTheRequestCarriesOnlyTheFieldsOfTheContract() throws {
        let (request, _) = try ready(builder().build(message: "Ajoute appeler le plombier", items: [], history: []))
        let object = try json(request)
        XCTAssertEqual(Set(object.keys), ["schema_version", "message", "context"], "no history, no items: nothing more")
        let context = try XCTUnwrap(object["context"] as? [String: Any])
        XCTAssertEqual(Set(context.keys), ["today", "local_time", "timezone", "language", "tone"])
        XCTAssertEqual(context["today"] as? String, "2024-03-15")
        XCTAssertEqual(context["local_time"] as? String, "10:00")
        // Apple platforms report the UTC time zone's identifier as "GMT".
        XCTAssertTrue(["UTC", "GMT"].contains(context["timezone"] as? String ?? ""), "the time zone is sent by name")
        XCTAssertEqual(context["language"] as? String, "fr")
        XCTAssertEqual(context["tone"] as? String, "gentle")
        XCTAssertEqual(object["schema_version"] as? Int, 1)
    }

    func testTheLocalDayAndTimeFollowTheTimeZone() throws {
        var paris = Calendar(identifier: .gregorian)
        paris.timeZone = TimeZone(identifier: "Europe/Paris")!
        let (request, _) = try ready(builder(calendar: paris).build(message: "bonjour demain", items: [], history: []))
        XCTAssertEqual(request.context.timezone, "Europe/Paris")
        XCTAssertEqual(request.context.localTime, "11:00", "10:00 UTC is 11:00 in Paris in March")
        XCTAssertEqual(request.context.today, "2024-03-15")
    }

    func testLanguageAndToneAreMapped() throws {
        let cases: [(AssistantTone, String)] = [(.warm, "gentle"), (.neutral, "neutral"), (.concise, "neutral")]
        for (tone, expected) in cases {
            let (request, _) = try ready(builder(language: .en, tone: tone).build(message: "plan my day", items: [], history: []))
            XCTAssertEqual(request.context.tone, expected)
            XCTAssertEqual(request.context.language, "en")
        }
    }

    func testTheSentenceIsTidiedAndCutAtAThousandCharacters() throws {
        let long = String(repeating: "mot ", count: 600)
        let (request, _) = try ready(builder().build(message: "  " + long + "\r\n", items: [], history: []))
        XCTAssertLessThanOrEqual(request.message.utf16.count, OnlineLimits.maxMessageChars)
        XCTAssertFalse(request.message.hasSuffix(" "))
        let (clean, _) = try ready(builder().build(message: "a\u{202E}b\r\nc", items: [], history: []))
        XCTAssertEqual(clean.message, "ab\nc")
    }

    // MARK: Sentences that stay on the phone

    func testAPersonalSentenceIsNeverBuilt() {
        let personal = [
            "écris à marie@example.com", "appelle le 06 12 34 56 78", "j'habite 12 rue de la Paix",
            "ma chimio est jeudi", "rendez-vous de Timothé", "va sur www.exemple.fr"
        ]
        for sentence in personal {
            guard case .blocked = builder().build(message: sentence, items: [], history: []) else {
                return XCTFail("should stay local: \(sentence)")
            }
        }
        guard case .blocked = builder().build(message: "   ", items: [], history: []) else {
            return XCTFail("an empty sentence is not sent")
        }
    }

    // MARK: Items

    func testAtMostFiveItemsAreSentTheOpenOnesFirstThenTheNearest() throws {
        let items = [
            item("Lointain", day: "2024-06-01"), item("Demain", day: "2024-03-16"), item("Aujourd'hui", day: "2024-03-15"),
            item("Sans jour"), item("Fini hier", day: "2024-03-14", done: true), item("Dans 3 jours", day: "2024-03-18"),
            item("Dans 5 jours", day: "2024-03-20")
        ]
        let (request, refs) = try ready(builder().build(message: "organise ma semaine", items: items, history: []))
        let titles = try XCTUnwrap(request.context.items).map(\.title)
        XCTAssertEqual(titles, ["Aujourd'hui", "Demain", "Dans 3 jours", "Dans 5 jours", "Lointain"])
        XCTAssertEqual(refs.count, 5)
        XCTAssertEqual(try XCTUnwrap(request.context.items).map(\.done), [false, false, false, false, false])
    }

    func testDoneItemsComeLast() throws {
        let items = [item("Fini", day: "2024-03-15", done: true), item("Ouvert", day: "2024-12-01")]
        let (request, _) = try ready(builder().build(message: "où j'en suis", items: items, history: []))
        XCTAssertEqual(try XCTUnwrap(request.context.items).map(\.title), ["Ouvert", "Fini"])
    }

    func testItemsAreMinimisedAndReferencedByShortNames() throws {
        let long = String(repeating: "x", count: 90)
        let items = [
            item("Réunion", day: "2024-03-15", start: 9 * 60 + 30, minutes: 90),
            item(long, day: "2024-03-16"), item("Acheter du pain")
        ]
        let (request, refs) = try ready(builder().build(message: "organise ma journée", items: items, history: []))
        let sent = try XCTUnwrap(request.context.items)
        XCTAssertEqual(sent.first?.ref, "e1")
        XCTAssertEqual(sent.first?.kind, .event)
        XCTAssertEqual(sent.first?.startTime, "09:30")
        XCTAssertEqual(sent.first?.date, "2024-03-15")
        XCTAssertEqual(sent.first?.durationMinutes, 90)
        XCTAssertEqual(sent[1].ref, "t1")
        XCTAssertEqual(sent[1].title.count, OnlineLimits.maxItemTitleSent, "titles are cut")
        XCTAssertEqual(sent[2].kind, .task)
        XCTAssertNil(sent[2].date)
        XCTAssertEqual(Set(refs.keys), ["e1", "t1", "t2"])
        XCTAssertEqual(refs["e1"]?.title, "Réunion", "the phone remembers which task each name stands for")
        // Only the contract's fields: the identifier of the task never leaves the phone.
        let encoded = try json(request)
        let context = try XCTUnwrap(encoded["context"] as? [String: Any])
        let first = try XCTUnwrap((context["items"] as? [[String: Any]])?.first)
        XCTAssertEqual(Set(first.keys), ["ref", "kind", "title", "date", "start_time", "duration_minutes", "done"])
        for source in items { XCTAssertFalse(String(decoding: try JSONEncoder().encode(request), as: UTF8.self).contains(source.id.uuidString)) }
    }

    func testItemsWithPersonalTitlesAreLeftOut() throws {
        let items = [
            item("Appeler marie@example.com"), item("Ordonnance du médecin"), item("Anniversaire de Timothé"),
            item("Voir https://exemple.fr"), item("Appeler le 06 12 34 56 78"), item("Acheter du lait")
        ]
        let (request, refs) = try ready(builder().build(message: "organise ma journée", items: items, history: []))
        XCTAssertEqual(try XCTUnwrap(request.context.items).map(\.title), ["Acheter du lait"])
        XCTAssertEqual(refs.count, 1)
    }

    // MARK: History

    func testAtMostFourTurnsAreSentEachCutShort() throws {
        let turns = (1...7).map { OnlineHistoryTurn(role: $0 % 2 == 0 ? .assistant : .user, text: "tour \($0)") }
        let (request, _) = try ready(builder().build(message: "et ensuite ?", items: [], history: turns))
        XCTAssertEqual(try XCTUnwrap(request.history).map(\.text), ["tour 4", "tour 5", "tour 6", "tour 7"])
        let long = [OnlineHistoryTurn(role: .assistant, text: String(repeating: "a", count: 500))]
        let (cut, _) = try ready(builder().build(message: "ok", items: [], history: long))
        XCTAssertEqual(cut.history?.first?.text.count, OnlineLimits.maxHistoryTextSent)
    }

    func testPersonalTurnsAreLeftOutAndTheSentenceIsNotRepeated() throws {
        let turns = [
            OnlineHistoryTurn(role: .user, text: "mon mail est a@b.fr"), OnlineHistoryTurn(role: .assistant, text: "D'accord."),
            OnlineHistoryTurn(role: .user, text: "organise mon déménagement")
        ]
        let (request, _) = try ready(builder().build(message: "organise mon déménagement", items: [], history: turns))
        XCTAssertEqual(try XCTUnwrap(request.history).map(\.text), ["D'accord."])
        XCTAssertEqual(request.history?.first?.role, .assistant)
    }

    func testNothingPersonalIsAnywhereInTheEncodedRequest() throws {
        let items = [item("Anniversaire de Timothé"), item("Acheter du lait")]
        let turns = [OnlineHistoryTurn(role: .user, text: "je m'appelle Timothé"), OnlineHistoryTurn(role: .user, text: "salut")]
        let (request, _) = try ready(builder().build(message: "organise ma journée", items: items, history: turns))
        let text = String(decoding: try JSONEncoder().encode(request), as: UTF8.self).lowercased()
        XCTAssertFalse(text.contains("timoth"))
        XCTAssertFalse(text.contains("@"))
    }
}
