import XCTest
import OnboardingCore
@testable import IntentCore

/// Preparing something by talking: the topic, what the first sentence already says, one question at a time, and
/// tasks that follow from the answers.
final class GuidedFlowTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_710_496_800) // Friday 2024-03-15 10:00 UTC
    private let calendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "UTC")!
        return value
    }()

    private func start(_ text: String, language: OnboardingLanguage = .fr) throws -> GuidedFlow? {
        GuidedFlow.requested(
            by: text, bank: try GuidedBank.loadBundled(), language: language, now: now, calendar: calendar)
    }

    private func iso(_ date: Date?) -> String? {
        guard let date else { return nil }
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private func day(_ text: String) -> String? {
        iso(GuidedDate.parse(text, now: now, calendar: calendar, isAnswer: true))
    }

    private func cards(_ flow: GuidedFlow) -> [ActionCard] {
        flow.cards(now: now, calendar: calendar, makeID: UUID.init)
    }

    // MARK: The topic

    func testTheTopicIsUnderstood() throws {
        let expected: [(text: String, topic: String)] = [
            (text: "Organiser une fete chez moi", topic: "party"),
            (text: "Peux-tu m'aider à organiser une grosse fête ?", topic: "party"),
            (text: "Je fais une fête samedi", topic: "party"),
            (text: "Je déménage le 16 janvier", topic: "move"),
            (text: "Organise mes vacances en train", topic: "trip"),
            (text: "Préparer mon examen de maths", topic: "exam"),
            (text: "Organiser un grand ménage", topic: "cleaning"),
            (text: "Plan my trip", topic: "trip")
        ]
        for entry in expected { XCTAssertEqual(try start(entry.text)?.topic.id, entry.topic, entry.text) }
    }

    func testOtherSentencesDoNotStartAProject() throws {
        for text in [
            "Planifie ma journée", "Planifie ma soirée", "Appeler Paul pour la fête", "Ajoute organiser la fête",
            "Acheter un cadeau d'anniversaire", "Faire le ménage", "Appeler le dentiste"
        ] { XCTAssertNil(try start(text), text) }
    }

    // MARK: The questions

    func testWhatIsAlreadySaidIsNotAskedAgain() throws {
        var flow = try XCTUnwrap(try start("Organiser une fete chez moi"))
        XCTAssertEqual(flow.answers["place"], .option("home", value: nil))
        var asked: [String] = []
        for answer in ["Samedi", "15", "Je cuisine"] {
            asked.append(try XCTUnwrap(flow.question?.id))
            XCTAssertEqual(flow.answer(answer, now: now, calendar: calendar), .advanced)
        }
        XCTAssertEqual(asked, ["when", "guests", "food"])
        XCTAssertTrue(flow.isReady)
    }

    func testARichSentenceLeavesOneQuestion() throws {
        let flow = try XCTUnwrap(try start("Je voudrais organiser une fête samedi chez moi pour une vingtaine d'amis"))
        XCTAssertEqual(flow.question?.id, "food")
        XCTAssertEqual(flow.answers["guests"], .option("some", value: 20))
    }

    func testAnswersCanBeTypedFreely() throws {
        var flow = try XCTUnwrap(try start("Organiser une fête"))
        XCTAssertEqual(flow.answer("blabla", now: now, calendar: calendar), .unclear)
        XCTAssertEqual(flow.answer("le 20 avril", now: now, calendar: calendar), .advanced)
        XCTAssertEqual(flow.answer("chez mes parents", now: now, calendar: calendar), .advanced)
        XCTAssertEqual(flow.answers["place"], .option("other", value: nil))
        XCTAssertEqual(flow.answer("Moins de 10", now: now, calendar: calendar), .advanced)
        XCTAssertEqual(flow.answers["guests"], .option("few", value: nil))
        XCTAssertEqual(flow.answer("je ne sais pas", now: now, calendar: calendar), .advanced)
        XCTAssertEqual(flow.answers["food"], .unknown)
    }

    func testTheProjectCanBeLeft() throws {
        var flow = try XCTUnwrap(try start("Organiser une fête"))
        XCTAssertEqual(flow.answer("Laisse tomber", now: now, calendar: calendar), .cancelled)
    }

    func testEverySuggestionAnswersItsQuestion() throws {
        let bank = try GuidedBank.loadBundled()
        for topic in bank.topics {
            for language in OnboardingLanguage.allCases {
                let goal = topic.words.first ?? "Refaire mon CV"
                let first = try XCTUnwrap(GuidedFlow.forGoal(
                    goal, text: goal, bank: bank, language: language, now: now,
                    calendar: calendar))
                XCTAssertEqual(first.topic.id, topic.id)
                var flow = first
                var turns = 0
                while !flow.isReady, turns < 10 {
                    turns += 1
                    let id = flow.question?.id ?? ""
                    XCTAssertFalse((flow.questionText ?? "").isEmpty)
                    for suggestion in flow.suggestions {
                        var copy = flow
                        XCTAssertEqual(
                            copy.answer(suggestion, now: now, calendar: calendar), .advanced,
                            "\(topic.id) \(id) \(suggestion)")
                    }
                    flow.skip()
                }
                XCTAssertTrue(flow.isReady, topic.id)
                XCTAssertFalse(cards(flow).isEmpty, topic.id)
                XCTAssertTrue(cards(flow).allSatisfy { $0.isComplete && !$0.title.contains("{") }, topic.id)
            }
        }
    }

    // MARK: The tasks

    func testThePartyTasksFollowTheAnswers() throws {
        var flow = try XCTUnwrap(try start("Organiser une fete chez moi"))
        for answer in ["Dans un mois", "15", "Je cuisine"] {
            XCTAssertEqual(flow.answer(answer, now: now, calendar: calendar), .advanced, answer)
        }
        let cards = self.cards(flow)
        let titles = cards.map(\.title)
        for title in ["Inviter tout le monde", "Prévenir les voisins", "Faire les courses", "Faire le ménage"] {
            XCTAssertTrue(titles.contains(title), title)
        }
        for title in ["Réserver le lieu", "Commander à manger", "Choisir la date"] {
            XCTAssertFalse(titles.contains(title), title)
        }
        XCTAssertEqual(iso(cards.first { $0.title == "Faire le ménage" }?.exactDay), "2024-04-14")
        let days = cards.compactMap(\.exactDay)
        XCTAssertEqual(days.count, cards.count)
        XCTAssertEqual(days, days.sorted())
    }

    func testNothingIsPlannedInThePast() throws {
        var flow = try XCTUnwrap(try start("Organiser une fete chez moi"))
        for answer in ["Demain", "Plus de 20", "Je commande"] { _ = flow.answer(answer, now: now, calendar: calendar) }
        let today = calendar.startOfDay(for: now)
        XCTAssertTrue(cards(flow).allSatisfy { ($0.exactDay ?? .distantPast) >= today })
    }

    func testAGoalGetsAFewSessions() throws {
        var flow = try XCTUnwrap(GuidedFlow.forGoal(
            "apprendre la guitare", text: "Je veux apprendre la guitare", bank: try GuidedBank.loadBundled(),
            language: .fr, now: now, calendar: calendar))
        XCTAssertEqual(flow.answer("2 fois", now: now, calendar: calendar), .advanced)
        XCTAssertEqual(flow.answer("45 min", now: now, calendar: calendar), .advanced)
        let sessions = cards(flow).filter { $0.title == "Apprendre la guitare" }
        XCTAssertEqual(sessions.count, 4)
        XCTAssertTrue(sessions.allSatisfy { $0.minutes == 45 })
    }

    func testWithoutAGoalTheFirstAnswerChoosesTheTopic() throws {
        var flow = try XCTUnwrap(GuidedFlow.forGoal(
            nil, text: "", bank: try GuidedBank.loadBundled(), language: .fr, now: now, calendar: calendar))
        XCTAssertEqual(flow.question?.id, "goal")
        XCTAssertEqual(flow.answer("une fête chez moi", now: now, calendar: calendar), .advanced)
        XCTAssertEqual(flow.topic.id, "party")
        XCTAssertEqual(flow.question?.id, "when")
    }

    // MARK: Days in free words

    func testDaysAreRead() {
        let expected: [(text: String, day: String)] = [
            (text: "samedi", day: "2024-03-16"), (text: "vendredi", day: "2024-03-22"),
            (text: "ce week-end", day: "2024-03-16"), (text: "le week-end prochain", day: "2024-03-23"),
            (text: "demain", day: "2024-03-16"), (text: "après-demain", day: "2024-03-17"),
            (text: "dans 3 semaines", day: "2024-04-05"), (text: "dans un mois", day: "2024-04-15"),
            (text: "In a month", day: "2024-04-15"), (text: "le 15 janvier", day: "2025-01-15"),
            (text: "le 1er avril", day: "2024-04-01"), (text: "April 20th", day: "2024-04-20"),
            (text: "20/04", day: "2024-04-20"), (text: "20/04/2025", day: "2025-04-20"),
            (text: "le 10", day: "2024-04-10"), (text: "à Noël", day: "2024-12-25"), (text: "en mai", day: "2024-05-15")
        ]
        for entry in expected { XCTAssertEqual(day(entry.text), entry.day, entry.text) }
        for text in ["blabla", "31 février", "une vingtaine"] { XCTAssertNil(day(text), text) }
    }

    func testDurationsAreRead() {
        XCTAssertEqual(GuidedWords("45 min").minutes, 45)
        XCTAssertEqual(GuidedWords("1h30").minutes, 90)
        XCTAssertEqual(GuidedWords("2 heures").minutes, 120)
        XCTAssertEqual(GuidedWords("une demi-heure").minutes, 30)
        XCTAssertNil(GuidedWords("beaucoup").minutes)
    }
}
