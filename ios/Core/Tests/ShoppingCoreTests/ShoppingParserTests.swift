import XCTest
@testable import ShoppingCore

final class ShoppingParserTests: XCTestCase {
    private func names(_ text: String) -> [String] { ShoppingParser.parse(text).lines.map(\.name) }

    func testOneLinePerArticle() {
        XCTAssertEqual(names("lait\npain\nœufs"), ["lait", "pain", "œufs"])
    }

    func testEmptyAndBlankTextGiveNothing() {
        XCTAssertTrue(ShoppingParser.parse("").lines.isEmpty)
        XCTAssertTrue(ShoppingParser.parse("   \n\t\n  ").lines.isEmpty)
        XCTAssertEqual(ShoppingParser.parse("\n\n").tooLongCount, 0)
    }

    func testBlankLinesBetweenArticlesAreSkipped() {
        XCTAssertEqual(names("lait\n\n\n   \npain\n"), ["lait", "pain"])
    }

    func testWindowsLineEndings() {
        XCTAssertEqual(names("lait\r\npain\r\n"), ["lait", "pain"])
    }

    func testBulletsAreRemoved() {
        XCTAssertEqual(names("- lait\n• pain\n* beurre\n– sel"), ["lait", "pain", "beurre", "sel"])
    }

    func testBulletAloneIsIgnored() {
        XCTAssertEqual(names("-\n•\nlait"), ["lait"])
    }

    func testSpacesAreCollapsed() {
        XCTAssertEqual(names("  pommes   de   terre  "), ["pommes de terre"])
    }

    func testQuantityPrefix() {
        let lines = ShoppingParser.parse("2x lait\n3 × yaourts\n12 x oeufs").lines
        XCTAssertEqual(lines, [
            ParsedShoppingLine(name: "lait", quantity: "2"),
            ParsedShoppingLine(name: "yaourts", quantity: "3"),
            ParsedShoppingLine(name: "oeufs", quantity: "12")
        ])
    }

    func testNumberThatIsNotAQuantityStaysInName() {
        XCTAssertEqual(names("2 pommes"), ["2 pommes"])
        XCTAssertEqual(names("2xlait"), ["2xlait"])
        XCTAssertEqual(names("7up"), ["7up"])
        XCTAssertEqual(names("3 xylophones"), ["3 xylophones"])
        XCTAssertEqual(names("2x"), ["2x"])
    }

    func testFourDigitPrefixIsNotAQuantity() {
        XCTAssertEqual(names("2024x lait"), ["2024x lait"])
    }

    func testNameAtLimitIsKeptAndOverLimitIsCounted() {
        let atLimit = String(repeating: "a", count: ShoppingLimits.nameMaxLength)
        let over = String(repeating: "b", count: ShoppingLimits.nameMaxLength + 1)
        let result = ShoppingParser.parse("\(atLimit)\n\(over)\nlait")
        XCTAssertEqual(result.lines.map(\.name), [atLimit, "lait"])
        XCTAssertEqual(result.tooLongCount, 1)
    }

    func testEmojisCountAsOneCharacter() {
        let name = String(repeating: "🥛", count: ShoppingLimits.nameMaxLength)
        XCTAssertEqual(ShoppingParser.parse(name).lines.count, 1)
    }

    func testDuplicateKeyIgnoresCaseAccentsAndSpaces() {
        XCTAssertEqual(ShoppingParser.duplicateKey("  Crème  Fraîche "), ShoppingParser.duplicateKey("creme fraiche"))
        XCTAssertNotEqual(ShoppingParser.duplicateKey("lait"), ShoppingParser.duplicateKey("laitue"))
    }

    func testEstimateIsBoundedAndRounded() {
        XCTAssertEqual(ShoppingEstimate.minutes(forItemCount: 0), 20)
        XCTAssertEqual(ShoppingEstimate.minutes(forItemCount: 1), 25)
        XCTAssertEqual(ShoppingEstimate.minutes(forItemCount: 3), 30)
        XCTAssertEqual(ShoppingEstimate.minutes(forItemCount: 10_000), 120)
        XCTAssertEqual(ShoppingEstimate.minutes(forItemCount: -5), 20)
    }
}
