import Foundation
import XCTest
@testable import PhantomStudio

final class OfflinePresetTests: XCTestCase {
    @MainActor func testIncrementalDownloadAndOfflineUSB() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let row = try XCTUnwrap(PhantomCatalog.bundled(cacheDirectory: dir).first { PhantomCatalog.cachedSettings(for: $0, cacheDirectory: dir) != nil })
        let settings = try XCTUnwrap(PhantomCatalog.cachedSettings(for: row, cacheDirectory: dir))
        let count = 2 + settings.bands.count * 6
        let frame = Data([0xaa,0xff,1,1,UInt8(count)] + Array(repeating: 0, count: count+1))
        var fetches = 0
        func obtain(_ row: CatalogPreset) async throws -> OfflinePreset {
            try await OfflinePreset.obtain(row, settings: settings, in: dir) {
                fetches += 1
                return OfflinePreset(id: row.id, productID: row.productID, revision: row.updatedAt,
                                     settings: settings, frame: frame, reportID: 0x54)
            }
        }
        _ = try await obtain(row)
        let stored = try await obtain(row)
        XCTAssertEqual(fetches, 1)
        try await stored.write { bytes, report in
            XCTAssertEqual(bytes, frame)
            XCTAssertEqual(report, 0x54)
            return Data([0xff,0xaa,1,1,1,1,0x2b])
        }
        let suite = UUID().uuidString, defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        do {
            try await stored.write(exchange: { _,_ in Data([0xff,0xaa,1,1,1,1,0x88]) }, defaults: defaults)
            XCTFail("Unknown receipt was promoted to a confirmed write")
        } catch is UnconfirmedEQWrite {}
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(row)) as? [String: Any])
        json["updatedAt"] = "9999"
        json["downloadSource"] = ["reportID": 0x54, "configURL": ""]
        let statsOnly = try JSONDecoder().decode(CatalogPreset.self, from: JSONSerialization.data(withJSONObject: json))
        _ = try await obtain(statsOnly)
        XCTAssertEqual(fetches, 1)
        var edited = settings
        edited.preamp += 1
        XCTAssertNil(OfflinePreset.read(statsOnly, settings: edited, in: dir))
        json["downloadSource"] = ["reportID": 0x53]
        let newReport = try JSONDecoder().decode(CatalogPreset.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(OfflinePreset.read(newReport, settings: settings, in: dir))
        json["downloadSource"] = nil
        let updated = try JSONDecoder().decode(CatalogPreset.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(OfflinePreset.read(updated, settings: settings, in: dir))
        _ = try await obtain(updated)
        XCTAssertEqual(fetches, 2)
        try OfflinePreset.reconcile([], productID: row.productID, in: dir)
        XCTAssertNil(OfflinePreset.read(updated, settings: settings, in: dir))
    }
}
