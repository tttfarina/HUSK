import XCTest
@testable import ProfileCore

final class SpiritLookTests: XCTestCase {
    func testDefaultAndUnknownValues() {
        let profile = Profile()
        XCTAssertEqual(profile.spirit, SpiritLook())
        profile.spiritNatureRaw = "dragon"
        XCTAssertEqual(profile.spirit.nature, .flame)
        profile.spirit = SpiritLook(nature: .moon, tint: .plum, eyes: .peaceful)
        XCTAssertEqual(profile.spirit, SpiritLook(nature: .moon, tint: .plum, eyes: .peaceful))
    }

    func testSeasons() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func season(_ m: Int, _ d: Int) -> Season {
            Season.current(on: calendar.date(from: DateComponents(year: 2026, month: m, day: d))!, calendar: calendar)
        }
        let expected: [(Int, Int, Season)] = [
            (12, 1, .christmas), (1, 6, .christmas), (1, 7, .none), (2, 28, .none), (3, 1, .spring), (5, 31, .spring),
            (6, 1, .summer), (9, 21, .summer), (9, 22, .autumn), (10, 19, .autumn), (10, 20, .halloween),
            (11, 1, .halloween), (11, 2, .autumn), (11, 30, .autumn)
        ]
        for (m, d, value) in expected { XCTAssertEqual(season(m, d), value, "\(d)/\(m)") }
    }
}
