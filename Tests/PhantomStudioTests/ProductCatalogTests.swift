import XCTest
@testable import PhantomStudio

final class ProductCatalogTests: XCTestCase {
    func testAuthorGameTagsKeepTheOrderAndIconsFromOldListings() throws {
        let tags = ["CS2", "流行", "无畏契约", "战地1", "战地5", "APEX", "CS2"]
        let legacy: [String: Any] = [
            "id": "8320eef7-1694-477d-8e53-97bdb826e84b", "productID": 8, "title": "还想玩守望先锋",
            "author": "DSP仙人", "summary": "绝地求生", "tags": tags, "isOfficial": false, "downloads": 0, "price": 0
        ]
        let work = try JSONDecoder().decode(CatalogPreset.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertEqual(work.gameTags.map(\.name), ["CS2", "无畏契约", "战地1", "战地5", "APEX"])
        XCTAssertTrue(work.gameTags.allSatisfy { $0.localIconURL != nil })
        var updated = legacy
        updated["publishedGames"] = []
        let cleared = try JSONDecoder().decode(CatalogPreset.self, from: JSONSerialization.data(withJSONObject: updated))
        XCTAssertTrue(cleared.gameTags.isEmpty)
    }

    func testGameLabelsUseTheServerCategoryForNewOrAmbiguousNames() throws {
        let data = Data(#"[{"id":777,"name":"新作","root_category_id":1},{"id":778,"name":"CS2","root_category_id":2},{"name":"战地5"}]"#.utf8)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let tags = try decoder.decode([CatalogSceneCategory].self, from: data).compactMap(\.gameTag)
        XCTAssertEqual(tags.map(\.name), ["新作", "战地5"])
        XCTAssertNil(tags[0].localIconURL)
        XCTAssertNotNil(tags[1].localIconURL)
    }

    func testLegacyPhantomListingsAndModelAwareListingsRoundTrip() throws {
        var legacy: [String: Any] = [
            "id": UUID().uuidString, "title": "测试预设", "author": "作者", "summary": "",
            "tags": [String](), "isOfficial": false, "downloads": 0, "price": 0
        ]
        let previous = try JSONDecoder().decode(CatalogPreset.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertEqual(previous.productID, 6)
        legacy["productID"] = 5
        let rainbow = try JSONDecoder().decode(CatalogPreset.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertEqual(rainbow.productID, 5)
        let reopened = try JSONDecoder().decode(CatalogPreset.self, from: JSONEncoder().encode(rainbow))
        XCTAssertEqual(reopened.productID, 5)
    }

    func testBundledModelsHavePicturesAndKeepSharedUSBIdentitiesAmbiguous() throws {
        let models = ProductCatalog.headphones
        XCTAssertEqual(Set(models.map(\.id)), [1, 2, 3, 4, 5, 6, 8])
        XCTAssertEqual(Set(models.filter(\.isPublished).map(\.id)), [5, 6, 8])
        XCTAssertTrue(models.allSatisfy { $0.imageURL != nil })
        XCTAssertTrue(models.allSatisfy { $0.darkHeroURL != nil })
        XCTAssertTrue(models.allSatisfy { $0.productDescription?.isEmpty == false })
        XCTAssertEqual(models.map(\.displayName), [
            "影 Phantom", "虹 Rainbow", "涟 LIAN III", "涟 LIAN II", "诗 Lyric", "世纪 Century", "曜 SHINE"
        ])
        XCTAssertEqual(ProductCatalog.product(8)?.tuningTitlePrefix, "涟3")
        XCTAssertEqual(Set(ProductCatalog.all.filter { !$0.isHeadphone }.map(\.id)), [7, 12])

        let lyric = try XCTUnwrap(ProductCatalog.product(2))
        let shareUSB = models.filter { $0.vendorID == lyric.vendorID && $0.usbProductID == lyric.usbProductID }
        XCTAssertEqual(Set(shareUSB.map(\.id)), [1, 2, 3])
    }

    func testFlatEditorUsesTheSelectedModelsPublishedBandLayout() throws {
        for (id, expectedCount) in [(6, 6), (5, 8), (8, 6)] {
            let product = try XCTUnwrap(ProductCatalog.product(id))
            let template = try XCTUnwrap(product.flatSettings)
            XCTAssertEqual(template.bands.count, expectedCount)
            XCTAssertTrue(template.bands.allSatisfy { $0.type == .peak && $0.gain == 0 })
            XCTAssertEqual(template.preamp, 0)
        }
        XCTAssertNil(ProductCatalog.product(2)?.flatSettings)
    }

    func testMagicHasOfficialDecoderPresetsAndBothProductPhotos() throws {
        let magic = try XCTUnwrap(ProductCatalog.product(7))
        XCTAssertEqual(magic.displayName, "幻 MAGIC")
        XCTAssertFalse(magic.isHeadphone)
        XCTAssertNotNil(magic.imageURL)
        XCTAssertNotNil(magic.darkHeroURL)
        XCTAssertEqual(magic.decoderEditorURL?.absoluteString, "https://eqhub.feaulle.com/eq/decoder")
        XCTAssertNil(ProductCatalog.product(6)?.decoderEditorURL)

        let emptyCache = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let works = PhantomCatalog.bundled(productID: magic.id, cacheDirectory: emptyCache)
        XCTAssertEqual(Set(works.map(\.title)), ["摇滚", "流行", "三角洲行动", "APEX", "绝地求生", "CS2", "无畏契约"])
        for work in works {
            XCTAssertTrue(work.isOfficial)
            XCTAssertEqual(work.productID, magic.id)
            let settings = try XCTUnwrap(PhantomCatalog.cachedSettings(for: work, cacheDirectory: emptyCache))
            XCTAssertEqual(settings.bands.count, 8)
        }
    }
}
