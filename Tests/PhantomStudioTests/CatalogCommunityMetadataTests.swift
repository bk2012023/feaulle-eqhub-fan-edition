import XCTest
@testable import PhantomStudio

final class CatalogCommunityMetadataTests: XCTestCase {
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: url) }
        return url
    }

    private func response(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["code": 200, "data": object])
    }

    private func work(_ id: String, downloads: Int? = nil, updated: String? = nil,
                      price: Int = 0, gain: Double? = nil) -> [String: Any] {
        var record: [String: Any] = [
            "id": id, "title": "社区预设", "product": ["id": 6], "author": ["username": "作者"],
            "price": price, "is_official": false, "created_at": "2026-01-01 10:00:00"
        ]
        if let downloads { record["stats"] = ["downloads": downloads] }
        if let updated { record["updated_at"] = updated }
        if let gain {
            record["overall_gain"] = gain
            record["filter_configs"] = [["filter_type_name": "peak", "frequency": 100, "gain": 2, "q_value": 1.4]]
        }
        return record
    }

    func testSavedParametersOpenOfflineAfterDirectoryRefreshFails() async throws {
        let cache = try directory(), id = UUID().uuidString
        let row = work(id, updated: "2026-12-08", gain: -3)
        let page = try response(["items": [row], "total": 1, "has_more": false])
        let detail = try response(row)
        _ = try await PhantomCatalog.sync(cacheDirectory: cache) { url in
            url.path.hasSuffix("/home/search/scene") ? page : detail
        }
        do {
            _ = try await PhantomCatalog.sync(cacheDirectory: cache) { _ in throw URLError(.notConnectedToInternet) }
            XCTFail("Offline refresh must not replace the snapshot")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .notConnectedToInternet)
        }
        let saved = try XCTUnwrap(PhantomCatalog.bundled(cacheDirectory: cache).first)
        let settings = try await PhantomCatalog.settings(for: saved, cacheDirectory: cache) { _ in
            XCTFail("Opening synchronized parameters should not fetch the detail again")
            throw URLError(.notConnectedToInternet)
        }
        XCTAssertEqual(settings.preamp, -3)
        XCTAssertEqual(settings, try PhantomCatalog.publishedSettings(in: row))
    }

    func testLegacyOfflineListingFindsTimestampInBundledOrNewerMatchingDiskDetail() throws {
        let cache = try directory()
        let works = PhantomCatalog.bundled(productID: 6, cacheDirectory: cache)
        let jam = try XCTUnwrap(works.first { $0.title == "Jam EQ1" && !$0.isOfficial })
        let originalDate = try XCTUnwrap(jam.updatedAt)
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(jam)) as? [String: Any])
        legacy.removeValue(forKey: "detailUpdatedAt")
        legacy.removeValue(forKey: "productID")
        legacy["downloads"] = 0
        try JSONSerialization.data(withJSONObject: [legacy]).write(to: cache.appendingPathComponent("listing-v1.json"))
        let detail = cache.appendingPathComponent(jam.id + ".json")
        let laterDate = "2099-01-01 00:00:00"
        var diskWork = work(jam.id, downloads: 22, updated: laterDate, gain: -4)
        try response(diskWork).write(to: detail)
        let reopened = try XCTUnwrap(PhantomCatalog.bundled(cacheDirectory: cache).first)
        XCTAssertEqual(reopened.updatedAt, laterDate)
        XCTAssertEqual(reopened.downloads, 0)
        XCTAssertEqual(PhantomCatalog.cachedSettings(for: reopened, cacheDirectory: cache)?.preamp, -4)
        legacy.removeValue(forKey: "downloads")
        try JSONSerialization.data(withJSONObject: [legacy]).write(to: cache.appendingPathComponent("listing-v1.json"))
        XCTAssertEqual(PhantomCatalog.bundled(cacheDirectory: cache).first?.downloads, 22)
        diskWork["product"] = ["id": 8]
        try response(diskWork).write(to: detail)
        XCTAssertEqual(PhantomCatalog.bundled(cacheDirectory: cache).first?.updatedAt, originalDate)
    }

    func testPagedRefreshMergesStatisticsAndRevalidatesCommunityDetailsAcrossOfflineFailures() async throws {
        let cache = try directory()
        let free = UUID().uuidString, restricted = UUID().uuidString, undated = UUID().uuidString
        let first = "2026-08-01 02:00:00", next = "2026-08-03 08:44:00"
        func sync(downloads: Int?, details: [String: Data]) async throws -> [CatalogPreset] {
            let page1 = try response(["total": 3, "has_more": true, "items": [work(free, downloads: downloads)]])
            let page2 = try response(["total": 3, "has_more": false, "items": [work(restricted, downloads: 7, price: 1), work(undated)]])
            return try await PhantomCatalog.sync(cacheDirectory: cache) { url in
                if url.path.hasSuffix("/home/search/scene") {
                    return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                        .first { $0.name == "page" }?.value == "1" ? page1 : page2
                }
                guard url.deletingLastPathComponent().path.hasSuffix("/frontend/eqs"),
                      let data = details[url.lastPathComponent] else { throw URLError(.resourceUnavailable) }
                return data
            }
        }
        let initial = try await sync(downloads: 0, details: [
            free: response(work(free, downloads: 99, updated: first, gain: -1)),
            restricted: response(work(restricted, updated: first, price: 1, gain: 5))
        ])
        XCTAssertEqual(initial.map(\.downloads), [0, 7, nil])
        XCTAssertEqual(initial.map(\.updatedAt), [first, first, nil])
        XCTAssertNil(PhantomCatalog.cachedSettings(for: initial[1], cacheDirectory: cache))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.appendingPathComponent(restricted + ".json").path))

        let edited = try await sync(downloads: 42, details: [free: response(work(free, updated: next, gain: -3))])
        XCTAssertEqual(edited.map(\.updatedAt), [next, first, nil])
        XCTAssertEqual(edited[0].downloads, 42)
        XCTAssertEqual(PhantomCatalog.cachedSettings(for: edited[0], cacheDirectory: cache)?.preamp, -3)
        let newest = "2026-08-05 02:00:00"
        let metadataOnly = try await sync(downloads: nil, details: [free: response(work(free, downloads: 43, updated: newest))])
        XCTAssertEqual(metadataOnly[0].updatedAt, newest)
        XCTAssertEqual(metadataOnly[0].downloads, 43)
        XCTAssertNil(PhantomCatalog.cachedSettings(for: metadataOnly[0], cacheDirectory: cache))
        XCTAssertEqual(PhantomCatalog.bundled(cacheDirectory: cache), metadataOnly)
        let detailURL = cache.appendingPathComponent(free + ".json")
        let originalFile = try Data(contentsOf: detailURL)
        let revoked = try await sync(downloads: nil, details: [free: response(work(free, updated: newest, price: 8, gain: 9))])
        XCTAssertEqual(revoked[0].downloads, 43)
        XCTAssertTrue(revoked[0].isPaid)
        XCTAssertNil(PhantomCatalog.cachedSettings(for: revoked[0], cacheDirectory: cache))
        XCTAssertEqual(try Data(contentsOf: detailURL), originalFile)
        let stillRestricted = try await sync(downloads: 44, details: [:])
        XCTAssertTrue(stillRestricted[0].isPaid)
        let freeAgain = try await sync(downloads: 44, details: [free: response(work(free, updated: newest, gain: -6))])
        XCTAssertFalse(freeAgain[0].isPaid)
        XCTAssertEqual(PhantomCatalog.cachedSettings(for: freeAgain[0], cacheDirectory: cache)?.preamp, -6)
    }
}
