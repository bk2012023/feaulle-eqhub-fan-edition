import XCTest
@testable import PhantomStudio

final class PresetAvailabilityTests: XCTestCase {
    private func response(total: Int, product: Int? = nil, hasMore: Bool) throws -> Data {
        var items: [[String: Any]] = []
        if let product {
            items.append(["id": UUID().uuidString, "product": ["id": product], "title": "公开 EQ",
                          "author": ["username": "作者"], "is_official": false, "price": 0])
        }
        return try JSONSerialization.data(withJSONObject: [
            "code": 200, "data": ["total": total, "items": items, "has_more": hasMore]
        ])
    }

    func testProbeCountsCommunityAndOfficialTogetherAndValidatesModel() async throws {
        let page = try response(total: 7, product: 7, hasMore: true)
        let count = try await PhantomCatalog.publicPresetCount(productID: 7) { url in
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value) })
            XCTAssertEqual(query, ["type": "all", "product_ids": "7", "page_size": "1", "page": "1"])
            return page
        }
        XCTAssertEqual(count, 7)

        let empty = try response(total: 0, hasMore: false)
        let missing = try response(total: 3, hasMore: true)
        let wrong = try response(total: 1, product: 8, hasMore: false)
        let contradictory = try response(total: 0, hasMore: true)
        let confirmed = try await PresetAvailability.refresh(productIDs: [1, 2, 3, 4, 5, 6, 7]) { id in
            if id == 6 { throw URLError(.notConnectedToInternet) }
            let raw = [1: empty, 2: missing, 3: wrong, 4: contradictory, 5: Data(), 7: page][id]!
            return try await PhantomCatalog.publicPresetCount(productID: id) { _ in raw }
        }
        XCTAssertEqual(confirmed, [1: 0, 7: 7])
    }

    func testOfflineCountsDistinguishKnownEmptyFromMissingAndPreferSavedDirectory() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        XCTAssertEqual(PhantomCatalog.localPresetCount(productID: 3, cacheDirectory: directory), 0)
        XCTAssertNil(PhantomCatalog.localPresetCount(productID: -1, cacheDirectory: directory))
        XCTAssertGreaterThan(PhantomCatalog.localPresetCount(productID: 6, cacheDirectory: directory) ?? 0, 0)
        let file = directory.appendingPathComponent("product-6-listing-v2.json")
        try Data("[]".utf8).write(to: file)
        XCTAssertEqual(PhantomCatalog.localPresetCount(productID: 6, cacheDirectory: directory), 0)
        try Data("invalid".utf8).write(to: file)
        XCTAssertGreaterThan(PhantomCatalog.localPresetCount(productID: 6, cacheDirectory: directory) ?? 0, 0)
    }
}
