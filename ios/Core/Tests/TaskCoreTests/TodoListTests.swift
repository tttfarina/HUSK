import XCTest
@testable import TaskCore

final class TodoListTests: XCTestCase {
    func testEveryDomainIsInExactlyOneList() {
        for domain in TaskDomain.allCases {
            XCTAssertEqual(TodoList.allCases.filter { $0.domains.contains(domain) }.count, 1, domain.rawValue)
        }
        for list in TodoList.allCases {
            if let domain = list.newTaskDomain { XCTAssertTrue(list.domains.contains(domain)) } else { XCTAssertTrue(list.domains.isEmpty) }
        }
    }

    func testIdeasAreUniqueAndValid() {
        let all = TodoList.allCases.flatMap(ListIdea.all)
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        for idea in all {
            XCTAssertEqual(idea.minutes == nil, idea.list.newTaskDomain == nil, idea.id)
            if let minutes = idea.minutes { XCTAssertTrue(TaskLimits.validMinutes.contains(minutes)) }
        }
    }

    func testPagesTurnAndStartAgain() {
        let ideas = ListIdea.all(for: .todo)
        XCTAssertEqual(ideas.count, 8)
        XCTAssertEqual(ListIdea.page(of: ideas, turn: 0), Array(ideas[0..<5]))
        XCTAssertEqual(ListIdea.page(of: ideas, turn: 1), Array(ideas[5...]) + Array(ideas[0..<2]))
        XCTAssertEqual(ListIdea.page(of: Array(ideas.prefix(3)), turn: 4).count, 3)
        XCTAssertEqual(ListIdea.page(of: [], turn: 1), [])
    }

    func testEmojiFollowsTheFirstKnownWord() {
        XCTAssertEqual(TitleEmoji.emoji(for: "Déjeuner avec Léa"), "🍽️")
        XCTAssertEqual(TitleEmoji.emoji(for: "ŒUFS"), "🥚")
        XCTAssertEqual(TitleEmoji.emoji(for: "Sortir les poubelles"), "🗑️")
        XCTAssertEqual(TitleEmoji.emoji(for: "Boire de l'eau"), "💧")
        XCTAssertEqual(TitleEmoji.emoji(for: "Call the dentist"), "📞")
        XCTAssertNil(TitleEmoji.emoji(for: "Truc machin42"))
        XCTAssertNil(TitleEmoji.emoji(for: ""))
    }
}
