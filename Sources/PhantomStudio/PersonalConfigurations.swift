import Foundation

struct PersonalConfiguration: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let productID: Int
    let title: String
    let summary: String
    let settings: EQSettings
}

struct PersonalConfigurationSnapshot: Equatable, Sendable {
    let accountID: String
    let configurations: [PersonalConfiguration]
    let skippedCount: Int
}

/// The signed-in profile’s “我的配置”. Its adjacent “投稿作品” tab uses a separate list.
enum PersonalConfigurations {
    private struct RemoteID: Decodable {
        let text: String

        init(from decoder: Decoder) throws {
            let box = try decoder.singleValueContainer()
            if let number = try? box.decode(Int.self) {
                text = String(number)
            } else {
                text = try box.decode(String.self)
            }
        }

        var isValid: Bool {
            if let uuid = UUID(uuidString: text), uuid.uuidString.lowercased() == text.lowercased() { return true }
            guard let number = Int(text), number >= 0 else { return false }
            return String(number) == text
        }
    }

    private struct Item: Decodable {
        let id: RemoteID
        let eqType: String

        // The official private configuration card uses its professional route only for this value.
        var isProfessional: Bool { eqType == "professional" }

        var detailPath: String {
            isProfessional ? "/eq/published-eqs/\(id.text)/author" : "/frontend/personal/eq-basic-mode?eq_id=\(id.text)"
        }

        var deletionPath: String {
            isProfessional ? "/frontend/personal/eqs/\(id.text)" : "/frontend/personal/eq-basic-mode?eq_id=\(id.text)"
        }
    }

    private struct Page: Decodable {
        let items: [Item]
        let hasMore: Bool
        let total: Int
    }

    private struct Target: Decodable {
        let targetDeviceId: RemoteID?
        let productType: String?

        private enum CodingKeys: String, CodingKey { case targetDeviceId, productType }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            targetDeviceId = try values.decode(RemoteID?.self, forKey: .targetDeviceId)
            productType = try values.decodeIfPresent(String.self, forKey: .productType)
        }

        var headphoneID: Int? {
            guard productType == nil || productType == "headphone",
                  let rawID = targetDeviceId?.text, let id = Int(rawID),
                  ProductCatalog.product(id)?.isHeadphone == true else { return nil }
            return id
        }
    }

    private struct Professional: Decodable {
        struct Intro: Decodable {
            let title: String
            let description: String?
            let overallGain: Double
            let filterConfigs: [PublishedFilter]
        }
        let eqIntro: Intro
    }

    private struct Basic: Decodable {
        let title: String
        let description: String?
    }

    private struct GainPolicy: Decodable {
        let autoGainEnabled: Bool
    }

    @MainActor
    private static func privateItems(decoder: JSONDecoder, read: (String) async throws -> Data) async throws -> [Item] {
        var items = [Item]()
        var identifiers = Set<String>()
        var total: Int?
        var pageNumber = 1
        while true {
            try Task.checkCancellation()
            let data = try await read("/frontend/personal/eq-configs?page=\(pageNumber)&page_size=10")
            let page = try decoder.decode(Page.self, from: data)
            guard total == nil || total == page.total,
                  page.items.allSatisfy({ $0.id.isValid && identifiers.insert($0.id.text.lowercased()).inserted }) else {
                throw CatalogError.changedDuringSync
            }
            items.append(contentsOf: page.items)
            total = page.total
            if !page.hasMore {
                guard items.count == page.total else { throw CatalogError.changedDuringSync }
                break
            }
            guard !page.items.isEmpty, items.count < page.total else { throw CatalogError.changedDuringSync }
            pageNumber += 1
        }

        return items
    }

    @MainActor
    static func delete(_ configuration: PersonalConfiguration, read: (String) async throws -> Data,
                       remove: (String) async throws -> Void) async throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        // The professional deletion route is shared with published works. Resolve ownership and
        // mode via the private list immediately before writing, including for previously cached EQs.
        let items = try await privateItems(decoder: decoder, read: read)
        guard let item = items.first(where: { $0.id.text.lowercased() == configuration.id.lowercased() }) else {
            throw HardwareIssue("此配置已不在官网「我的配置」中，请重新同步。")
        }
        let detail = try await read(item.detailPath)
        let target = try decoder.decode(Target.self, from: detail)
        let title = try item.isProfessional ? decoder.decode(Professional.self, from: detail).eqIntro.title :
            decoder.decode(Basic.self, from: detail).title
        guard target.headphoneID == configuration.productID, title == configuration.title else {
            throw HardwareIssue("官网配置的名称或型号已更改，请同步后重新确认。")
        }
        try Task.checkCancellation()
        try await remove(item.deletionPath)
    }

    @MainActor
    static func fetch(accountID: String, read: (String) async throws -> Data) async throws -> PersonalConfigurationSnapshot {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let items = try await privateItems(decoder: decoder, read: read)
        var configurations = [PersonalConfiguration]()
        var autoGainByProduct = [Int: Bool]()
        for item in items {
            try Task.checkCancellation()
            let id = item.id.text
            let data = try await read(item.detailPath)
            let target = try decoder.decode(Target.self, from: data)
            guard let productID = target.headphoneID else { continue }

            let configuration: PersonalConfiguration
            if item.isProfessional {
                let intro = try decoder.decode(Professional.self, from: data).eqIntro
                guard intro.overallGain.isFinite, !intro.filterConfigs.isEmpty else { throw CatalogError.unavailableSettings }
                let bands = try intro.filterConfigs.map { try $0.band() }
                configuration = PersonalConfiguration(id: id, productID: productID, title: intro.title,
                    summary: intro.description ?? "", settings: EQSettings(preamp: intro.overallGain, bands: bands))
            } else {
                let detail = try decoder.decode(Basic.self, from: data)
                let parameters = try decoder.decode(BasicModeParameters.self, from: data)
                if autoGainByProduct[productID] == nil {
                    let policy = try await read("/eq/scene-presets/by-product/\(productID)")
                    autoGainByProduct[productID] = try decoder.decode(GainPolicy.self, from: policy).autoGainEnabled
                }
                let settings = try parameters.settings(autoGain: autoGainByProduct[productID] == true)
                configuration = PersonalConfiguration(id: id, productID: productID, title: detail.title,
                    summary: detail.description ?? "", settings: settings)
            }
            configurations.append(configuration)
        }
        return PersonalConfigurationSnapshot(accountID: accountID, configurations: configurations,
                                             skippedCount: items.count - configurations.count)
    }
}
