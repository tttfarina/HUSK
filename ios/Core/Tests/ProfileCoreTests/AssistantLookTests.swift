import XCTest
import SwiftData
@testable import ProfileCore

@MainActor
final class AssistantLookTests: XCTestCase {
    private var container: ModelContainer?

    private func makeStore() throws -> ProfileStore {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: Profile.self, configurations: config)
        self.container = container // keep alive: the context does not retain it
        return ProfileStore(context: container.mainContext)
    }

    func testTheClosedListsHaveTheAgreedSizes() {
        XCTAssertEqual(AvatarShape.allCases.count, 4)
        XCTAssertEqual(AvatarColor.allCases.count, 8)
        XCTAssertEqual(AvatarFace.allCases.count, 4)
        XCTAssertEqual(AvatarAccessory.allCases.count, 6)
        XCTAssertEqual(AssistantTone.allCases.map(\.rawValue), ["warm", "neutral", "concise"])
    }

    func testAnEmptyProfileGivesTheDefaultLook() {
        XCTAssertEqual(Profile().assistantLook, .default)
    }

    func testUnknownRawValuesFallBackToTheDefault() {
        let profile = Profile()
        profile.assistantShapeRaw = "banana"
        profile.assistantColorRaw = "ultraviolet"
        profile.assistantToneRaw = ""
        XCTAssertEqual(profile.assistantLook, .default)
    }

    func testTheLookIsSavedAndRestored() throws {
        let store = try makeStore()
        let profile = try store.loadOrCreate()
        let look = AssistantLook(shape: .cloud, color: .lilac, face: .wink, accessory: .bow, tone: .concise)
        profile.assistantLook = look
        try store.save(profile)
        XCTAssertEqual(try XCTUnwrap(try store.current()).assistantLook, look)
    }

    func testDiscardingChangesRestoresTheSavedLook() throws {
        let store = try makeStore()
        let profile = try store.loadOrCreate()
        profile.assistantLook = AssistantLook(shape: .drop, color: .sky)
        try store.save(profile)
        profile.assistantLook = AssistantLook(shape: .cloud, color: .rose)
        store.discardChanges()
        XCTAssertEqual(profile.assistantLook.shape, .drop)
        XCTAssertEqual(profile.assistantLook.color, .sky)
    }

    func testTheLookIsPartOfTheExport() throws {
        let store = try makeStore()
        let profile = try store.loadOrCreate()
        profile.assistantLook = AssistantLook(face: .calm, tone: .neutral)
        try store.save(profile)
        XCTAssertEqual(ProfileExport(profile).assistantLook?.face, .calm)
    }
}
