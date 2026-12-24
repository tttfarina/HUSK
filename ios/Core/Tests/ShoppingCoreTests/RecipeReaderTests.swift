import XCTest
@testable import ShoppingCore

final class RecipeReaderTests: XCTestCase {
    private func page(_ json: String) -> String {
        "<html><head><script type=\"application/ld+json\">\(json)</script></head></html>"
    }

    func testReadsARecipePage() throws {
        let html = page("""
        {"@context":"https://schema.org","@graph":[{"@type":"WebPage","name":"x"},{"@type":["Recipe"],
        "name":"Soupe de courge &amp; crème","recipeYield":"4 personnes","totalTime":"PT1H10M",
        "recipeIngredient":["1 courge","20 cl de crème","Sel"],
        "recipeInstructions":[{"@type":"HowToStep","text":"<b>Couper</b> la courge."},
        {"@type":"HowToStep","text":"Cuire 25 minutes."}]}]}
        """)
        let recipe = try XCTUnwrap(RecipeReader.recipe(html: html))
        XCTAssertEqual(recipe.name, "Soupe de courge & crème")
        XCTAssertEqual(recipe.servings, 4)
        XCTAssertEqual(recipe.minutes, 70)
        XCTAssertEqual(recipe.lines.map(\.name), ["Courge", "Crème", "Sel"])
        XCTAssertEqual(recipe.lines[1].amount, ShoppingAmount(20, .centilitre))
        XCTAssertEqual(recipe.steps.map(\.text), ["Couper la courge.", "Cuire 25 minutes."])
        XCTAssertEqual(recipe.steps.map(\.minutes), [0, 25])
    }

    func testTextWithManyTagsAndDoubleEntities() throws {
        let tags = String(repeating: "<b></b>", count: 20_000)
        let recipe = try XCTUnwrap(RecipeReader.recipe(html: page("""
        {"@type":"Recipe","name":"\(tags)Pain &amp;nbsp; sel < 2 g","recipeIngredient":["Farine"]}
        """)))
        XCTAssertEqual(recipe.name, "Pain &nbsp; sel < 2 g")
    }

    func testAPageWithoutRecipeGivesNothing() {
        XCTAssertNil(RecipeReader.recipe(html: "<html>rien</html>"))
        XCTAssertNil(RecipeReader.recipe(html: page("{\"@type\":\"Recipe\",\"name\":\"Vide\"}")))
        XCTAssertNil(RecipeReader.recipe(html: page("{pas du json")))
    }

    func testOnlySecureLinks() {
        XCTAssertEqual(RecipeReader.link(in: " https://exemple.fr/a ")?.host, "exemple.fr")
        XCTAssertEqual(RecipeReader.link(in: "http://exemple.fr/a")?.scheme, "https")
        XCTAssertEqual(RecipeReader.link(in: "www.exemple.fr")?.scheme, "https")
        XCTAssertNil(RecipeReader.link(in: "javascript:alert(1)"))
        XCTAssertNil(RecipeReader.link(in: "file:///etc/passwd"))
        XCTAssertNil(RecipeReader.link(in: "https://a:b@exemple.fr"))
        XCTAssertNil(RecipeReader.link(in: "Curry de pois chiches"))
    }

    func testAddressesOfTheHomeNetworkAreRefused() {
        let refused = [
            "https://192.168.1.1/a", "https://127.0.0.1", "https://[::1]/a", "https://box.local", "https://nas.lan/a",
            "https://localhost", "https://localhost./a", "https://1.0x7f"
        ]
        for text in refused { XCTAssertNil(RecipeReader.link(in: text), text) }
        XCTAssertEqual(URL(string: "http://exemple.fr").map(RecipeReader.isPublicPage), false)
        XCTAssertEqual(URL(string: "https://www.exemple.fr/a").map(RecipeReader.isPublicPage), true)
    }

    func testAPageFullOfBrokenBlocksIsGivenUp() {
        let broken = String(repeating: page("{"), count: RecipeReader.maxBlocks)
        let good = page("{\"@type\":\"Recipe\",\"name\":\"Tarte\",\"recipeIngredient\":[\"3 pommes\"]}")
        XCTAssertNotNil(RecipeReader.recipe(html: good))
        XCTAssertNil(RecipeReader.recipe(html: broken + good))
    }

    func testReadsASheet() {
        let lines = RecipeReader.lines(sheet: ["- Beurre", "• 2 kg de pommes", "", "---", "12"])
        XCTAssertEqual(lines.map(\.name), ["Beurre", "Pommes"])
        XCTAssertEqual(lines[1].amount, ShoppingAmount(2000, .gram))
    }

    func testDurations() {
        XCTAssertEqual(RecipeReader.minutes("PT45M"), 45)
        XCTAssertNil(RecipeReader.minutes("45"))
        XCTAssertEqual(RecipeReader.duration(in: "Enfourner 1h à 180 degrés"), 60)
        XCTAssertNil(RecipeReader.duration(in: "Mélanger 3 œufs"))
    }
}
