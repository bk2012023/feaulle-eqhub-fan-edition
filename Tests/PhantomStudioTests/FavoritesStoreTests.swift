import XCTest
@testable import PhantomStudio

final class FavoritesStoreTests: XCTestCase {
    @MainActor func testFavoritesSurviveRelaunchAndKeepModelsAndSourcesSeparate() throws {
        let suite = "FavoritePresetsTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["6/scene/2"], forKey: "favoritePresets.v1")
        let original = FavoritesStore(defaults: defaults)
        original.toggle(.online("2"), productID: 5)
        let reopened = FavoritesStore(defaults: defaults)
        XCTAssertFalse(reopened.contains(.personal("2"), productID: 5))
        XCTAssertFalse(reopened.contains(.online("2"), productID: 6))
        XCTAssertTrue(reopened.contains(.online("2"), productID: 5))
        reopened.toggle(.online("2"), productID: 6)
        XCTAssertTrue(reopened.contains(.online("2"), productID: 6))

        reopened.toggle(.online("2"), productID: 6)
        let afterRemoval = FavoritesStore(defaults: defaults)
        XCTAssertFalse(afterRemoval.contains(.online("2"), productID: 6))
        XCTAssertTrue(afterRemoval.contains(.online("2"), productID: 5))
    }
}
