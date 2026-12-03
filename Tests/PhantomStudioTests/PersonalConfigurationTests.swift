import XCTest
@testable import PhantomStudio

final class PersonalConfigurationTests: XCTestCase {
    private let proID = "c30254c4-c3c5-4456-9bf6-b19c5518b173"
    private let decoderID = "f9a9ea1d-d268-42f3-af52-94738c43bfd0"
    private let firstPage = "/frontend/personal/eq-configs?page=1&page_size=10"

    @MainActor
    func testSavedProfessionalAndBasicModesUseTheirOwnDetailRoutes() async throws {
        let summary = "第一行\n第二行"
        let replies: [String: [String: Any]] = [
            firstPage: ["total": 3, "has_more": true, "items": [["id": proID, "eq_type": "professional"]]],
            "/frontend/personal/eq-configs?page=2&page_size=10": [
                "total": 3, "has_more": false, "items": [
                    ["id": 19, "eq_type": "basic"], ["id": decoderID, "eq_type": "professional"]
                ]
            ],
            "/eq/published-eqs/\(proID)/author": [
                "target_device_id": "6", "product_type": "headphone", "eq_intro": [
                    "title": "我的专业配置", "description": summary, "overall_gain": -2,
                    "product": ["id": 8], // Different presentation model; target_device_id drives hardware compatibility.
                    "filter_configs": [["filter_type_name": "lowshelf", "frequency": 80, "gain": 1.9, "q_value": 1.4]]
                ]
            ],
            "/frontend/personal/eq-basic-mode?eq_id=19": [
                "target_device_id": 6, "title": "我的基础配置",
                "presets": [["freq": 500, "gain": 2.6, "q": 1.25, "is_frontend_display": false]]
            ],
            "/eq/scene-presets/by-product/6": ["auto_gain_enabled": true],
            "/eq/published-eqs/\(decoderID)/author": ["target_device_id": 9, "product_type": "decoder"]
        ]
        let snapshot = try await PersonalConfigurations.fetch(accountID: "test") { path in
            try JSONSerialization.data(withJSONObject: XCTUnwrap(replies[path], "Unexpected request"))
        }
        XCTAssertEqual(snapshot.accountID, "test")
        XCTAssertEqual(snapshot.skippedCount, 1)
        XCTAssertEqual(snapshot.configurations.map(\.id), [proID, "19"])
        let pro = try XCTUnwrap(snapshot.configurations.first)
        XCTAssertEqual(pro.productID, 6)
        XCTAssertEqual(pro.summary, summary)
        XCTAssertEqual(pro.settings, EQSettings(preamp: -2, bands: [EQBand(type: .lowShelf, frequency: 80, gain: 1.9, q: 1.4)]))
        XCTAssertEqual(snapshot.configurations.last?.settings, EQSettings(preamp: -3, bands: [EQBand(frequency: 500, gain: 2.6, q: 1.25)]))
    }

    @MainActor
    func testDeletionUsesPrivateListModeRatherThanIdentifierShape() async throws {
        let list: [String: Any] = ["total": 2, "has_more": false, "items": [
            ["id": 19, "eq_type": "professional"], ["id": proID, "eq_type": "basic"]
        ]]
        let replies: [String: [String: Any]] = [
            firstPage: list,
            "/eq/published-eqs/19/author": ["target_device_id": 6, "eq_intro": [
                "title": "测试", "overall_gain": 0, "filter_configs": []
            ]],
            "/frontend/personal/eq-basic-mode?eq_id=\(proID)": ["target_device_id": 6, "title": "测试"]
        ]
        var removals: [String] = []
        for id in ["19", proID] {
            let entry = PersonalConfiguration(id: id, productID: 6, title: "测试", summary: "", settings: .init(preamp: 0, bands: []))
            try await PersonalConfigurations.delete(entry) { path in
                try JSONSerialization.data(withJSONObject: XCTUnwrap(replies[path]))
            } remove: { removals.append($0) }
        }
        XCTAssertEqual(removals, ["/frontend/personal/eqs/19", "/frontend/personal/eq-basic-mode?eq_id=\(proID)"])
    }

    @MainActor
    func testDeletionRechecksPrivateMembershipAndConfirmedTarget() async throws {
        let entry = PersonalConfiguration(id: "19", productID: 6, title: "此前缓存的配置", summary: "", settings: .init(preamp: 0, bands: []))
        for (exists, title, product) in [(false, entry.title, 6), (true, "另一个名称", 6), (true, entry.title, 8)] {
            do {
                try await PersonalConfigurations.delete(entry) { path in
                    if path == self.firstPage {
                        let items: [[String: Any]] = exists ? [["id": 19, "eq_type": "basic"]] : []
                        return try JSONSerialization.data(withJSONObject: ["total": items.count, "has_more": false, "items": items])
                    }
                    XCTAssertTrue(exists)
                    XCTAssertEqual(path, "/frontend/personal/eq-basic-mode?eq_id=19")
                    return try JSONSerialization.data(withJSONObject: ["title": title, "target_device_id": product])
                } remove: { _ in XCTFail("A stale confirmation must not issue a website deletion") }
                XCTFail("Expected private configuration identity check to fail")
            } catch is HardwareIssue {} catch { XCTFail("\(error)") }
        }
    }

    @MainActor
    func testRepeatedPageCannotReplaceTheAccountSnapshot() async {
        var calls = 0
        do {
            _ = try await PersonalConfigurations.fetch(accountID: "test") { _ in
                calls += 1
                return try JSONSerialization.data(withJSONObject: ["total": 2, "has_more": true,
                    "items": [["id": self.proID, "eq_type": "professional"]]])
            }
            XCTFail("Expected a changed list error")
        } catch CatalogError.changedDuringSync {
            XCTAssertEqual(calls, 2)
        } catch { XCTFail("\(error)") }
    }

    @MainActor
    func testMalformedDetailFailsTheEntireSync() async {
        do {
            _ = try await PersonalConfigurations.fetch(accountID: "test") { path in
                if path == self.firstPage {
                    return try JSONSerialization.data(withJSONObject: ["total": 1, "has_more": false,
                        "items": [["id": self.proID, "eq_type": "professional"]]])
                }
                return Data(#"{"eq_intro":{}}"#.utf8)
            }
            XCTFail("An unrecognized response must not appear as a successfully synced empty list")
        } catch is DecodingError {} catch { XCTFail("\(error)") }
    }
}
