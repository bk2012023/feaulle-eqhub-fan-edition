import Foundation

struct CatalogGameTag: Codable, Hashable, Sendable {
    let id: Int?
    let name: String
    let sourceURL: URL?

    // Older saved directories kept the publisher's scene names only. Match an
    // exact name from the manufacturer's game category for their offline upgrade.
    fileprivate static let officialByName: [String: Self] = {
        guard let url = StudioResource.url("game-tags", "json"),
              let data = try? Data(contentsOf: url),
              let games = try? JSONDecoder().decode([Self].self, from: data) else { return [:] }
        return Dictionary(games.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
    }()

    var localIconURL: URL? {
        guard let id, let bundled = Self.officialByName[name], id == bundled.id,
              sourceURL == bundled.sourceURL else { return nil }
        return StudioResource.url("GameTag-" + String(id), "png")
    }
}

/// Fields that affect the official USB download independently of its visible filter parameters.
struct EQDownloadSource: Codable, Hashable, Sendable {
    let configURL: String?
    let reportID: Int
}

/// A published work in Feaulle's model-specific library. A title is never used as an identifier.
struct CatalogPreset: Identifiable, Codable, Hashable, Sendable {
    let id: String
    // Prior releases cached only Phantom works without their product IDs.
    private let catalogProduct: Int?
    var productID: Int { catalogProduct ?? 6 }
    let title: String
    let author: String
    let summary: String
    let tags: [String]
    private let publishedGames: [CatalogGameTag]?
    var gameTags: [CatalogGameTag] {
        if let publishedGames { return publishedGames }
        var names = Set<String>()
        return tags.filter { names.insert($0).inserted }.compactMap { CatalogGameTag.officialByName[$0] }
    }
    let isOfficial: Bool
    fileprivate(set) var downloads: Int?
    fileprivate(set) var price: Double
    let curveURL: URL?
    // The directory's revision governs EQ cache matching. A date learned only
    // from public metadata can still be shown when the DSP parameters are withheld.
    fileprivate let listingUpdatedAt: String?
    fileprivate var detailUpdatedAt: String?
    fileprivate(set) var downloadSource: EQDownloadSource?
    var updatedAt: String? { [listingUpdatedAt, detailUpdatedAt].compactMap { $0 }.max() }

    private enum CodingKeys: String, CodingKey {
        case id, title, author, summary, tags, publishedGames, isOfficial, downloads, price, curveURL, detailUpdatedAt, downloadSource
        case listingUpdatedAt = "updatedAt"
        case catalogProduct = "productID"
    }

    var isPaid: Bool { price > 0 }
    var detailURL: URL { URL(string: "https://eqhub.feaulle.com/eq/detail/")!.appendingPathComponent(id) }

    /// A short excerpt for the hero. The detail view retains the author's complete description.
    var heroCaption: String {
        let shortTitle = displayTitle
        func key(_ value: String) -> String {
            value.lowercased().filter { $0.isLetter || $0.isNumber }
        }
        let titles = Set([key(title), key(shortTitle), key("影的" + shortTitle)])
        let excerpts: [String] = summary.split(whereSeparator: \.isNewline).compactMap { raw in
            // Pasted EQ tables and setup metadata have their own dedicated detail view.
            if raw.filter({ $0 == "\t" || $0 == "|" }).count >= 2 { return nil }
            var line = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if line.localizedCaseInsensitiveContains("http://") || line.localizedCaseInsensitiveContains("https://") {
                return nil
            }
            if let delimiter = line.firstIndex(where: { $0 == ":" || $0 == "：" }) {
                let prefix = String(line[..<delimiter]).trimmingCharacters(in: .whitespaces)
                if ["设备", "滤波器", "参数"].contains(prefix) { return nil }
                if titles.contains(key(prefix)) || prefix == "核心思路" {
                    line = String(line[line.index(after: delimiter)...]).trimmingCharacters(in: .whitespaces)
                }
            }
            guard line.contains(where: \.isLetter), !titles.contains(key(line)) else { return nil }
            return line
        }
        guard var caption = excerpts.first else { return "" }
        // The vendor's game blurbs open with a two-part tagline, followed by the audible changes.
        if isOfficial, caption.contains("・"), excerpts.count > 1 {
            caption = excerpts[1]
        }
        guard caption.count > 64 else { return caption }
        let limit = caption.prefix(64)
        if let stop = limit.lastIndex(where: { "。！？!?".contains($0) }) {
            return String(limit[...stop])
        }
        if let pause = limit.lastIndex(where: { "，,；;".contains($0) }), limit.distance(from: limit.startIndex, to: pause) >= 24 {
            return String(limit[..<pause]) + "…"
        }
        return String(limit) + "…"
    }

    fileprivate init(_ record: Work) {
        id = record.id
        catalogProduct = record.product.id
        title = record.title
        author = record.author.username
        summary = record.description ?? ""
        let scenes = record.sceneCategories ?? []
        tags = scenes.map(\.name)
        var gameNames = Set<String>()
        publishedGames = scenes.compactMap(\.gameTag).filter { gameNames.insert($0.name).inserted }
        isOfficial = record.isOfficial
        downloads = record.stats?.downloads
        price = record.price
        if let url = record.curveUrl.flatMap(URL.init(string:)), url.scheme == "https",
           url.host == "library.feaulle.com" {
            curveURL = url
        } else {
            curveURL = nil
        }
        listingUpdatedAt = record.updatedAt
    }
}

enum CatalogError: LocalizedError {
    case invalidCatalog, changedDuringSync, unavailableSettings, incompatibleProduct, server(String)

    var errorDescription: String? {
        switch self {
        case .invalidCatalog: return "官网返回的预设目录无法读取，请稍后重新同步。"
        case .changedDuringSync: return "同步时官网目录发生了变化，请重试。"
        case .unavailableSettings: return "这套预设的完整 EQ 参数暂时无法读取。"
        case .incompatibleProduct: return "该配置与所选耳机型号不匹配。"
        case .server(let message): return message
        }
    }
}

struct CatalogSceneCategory: Decodable {
    let id: Int?
    let name: String
    let imageUrl: String?
    let rootCategoryId: Int?
    let rootCategoryName: String?

    var gameTag: CatalogGameTag? {
        if rootCategoryId == nil, rootCategoryName == nil {
            // The compact bundled listings for Rainbow and LIAN III keep scene names.
            return CatalogGameTag.officialByName[name]
        }
        let isGame = rootCategoryId.map { $0 == 1 } ?? (rootCategoryName == "游戏专题")
        guard isGame, !name.isEmpty else { return nil }
        return CatalogGameTag(id: id, name: name, sourceURL: imageUrl.flatMap(URL.init(string:)))
    }
}

fileprivate struct Work: Decodable {
    struct Product: Decodable {
        let id: Int
        let hidReportId: Int?
    }
    struct Author: Decodable { let username: String }
    struct Stats: Decodable { let downloads: Int? }

    let id: String
    let title: String
    let product: Product
    let author: Author
    let description: String?
    let sceneCategories: [CatalogSceneCategory]?
    let isOfficial: Bool
    let stats: Stats?
    let price: Double
    let curveUrl: String?
    let updatedAt: String?
    let overallGain: Double?
    let filterConfigs: [PublishedFilter]?

    func settings() throws -> EQSettings {
        guard let preamp = overallGain, preamp.isFinite, let filters = filterConfigs, !filters.isEmpty else {
            throw CatalogError.unavailableSettings
        }
        let bands = try filters.map { try $0.band() }
        return EQSettings(preamp: preamp, bands: bands)
    }
}

struct PublishedFilter: Decodable {
    let filterTypeName: String
    let frequency: Double
    let gain: Double
    let qValue: Double

    func band() throws -> EQBand {
        guard let type = EQFilterType(rawValue: filterTypeName) else { throw CatalogError.unavailableSettings }
        return try verifiedBand(type: type, frequency: frequency, gain: gain, q: qValue)
    }
}

private func verifiedBand(type: EQFilterType, frequency: Double, gain: Double, q: Double) throws -> EQBand {
    guard frequency.isFinite, frequency > 0, gain.isFinite, q.isFinite, q > 0 else {
        throw CatalogError.unavailableSettings
    }
    return EQBand(type: type, frequency: frequency, gain: gain, q: q)
}

struct BasicModeParameters: Decodable {
    struct Filter: Decodable {
        let filterTypeName: String?
        let freq: Double
        let gain: Double
        let q: Double
    }

    let presets: [Filter]

    func settings(autoGain: Bool) throws -> EQSettings {
        guard !presets.isEmpty else { throw CatalogError.unavailableSettings }
        let bands = try presets.map { filter in
            // Basic mode uses peak when no explicit filter is present. Keep hidden bands for the DSP.
            guard let type = EQFilterType(rawValue: filter.filterTypeName ?? "peak") else { throw CatalogError.unavailableSettings }
            return try verifiedBand(type: type, frequency: filter.freq, gain: filter.gain, q: filter.q)
        }
        let highestBoost = max(0, bands.map(\.filterGain).max() ?? 0)
        let preamp = autoGain ? -ceil(highestBoost) : 0
        guard (-50...50).contains(preamp) else { throw CatalogError.unavailableSettings }
        return EQSettings(preamp: preamp, bands: bands)
    }
}

private struct WorkPage: Decodable {
    let total: Int
    let items: [Work]
    let hasMore: Bool
}

private struct CatalogSnapshot: Decodable {
    let page: WorkPage
    let details: [String: Work]
}

private struct ServerResponse<Value: Decodable>: Decodable {
    let code: Int?
    let msg: String?
    let error: String?
    let data: Value?

    func value() throws -> Value {
        guard code == 200, let data else {
            throw CatalogError.server(error ?? msg ?? "暂时无法读取官网数据。")
        }
        return data
    }
}

// Public work pages can provide a timestamp even when this visitor cannot
// read a configuration. Decode their metadata independently of the filters.
private struct WorkMetadata: Decodable {
    let id: String
    let configUrl: String?
    let product: Work.Product
    let price: Double
    let updatedAt: String?
    let stats: Work.Stats?
}

enum PhantomCatalog {
    private static let api = URL(string: "https://api.feaulle.com/api/v1")!
    private static let cache = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PhantomStudio/Catalog", isDirectory: true)
    private static func listingFile(for productID: Int, in directory: URL) -> URL {
        directory.appendingPathComponent("product-\(productID)-listing-v2.json")
    }

    private static let snapshots: [Int: CatalogSnapshot] = {
        var snapshots: [Int: CatalogSnapshot] = [:]
        for product in ProductCatalog.all {
            let name = product.id == 6 ? "phantom-catalog" : "catalog-\(product.id)"
            guard let url = StudioResource.url(name, "json"),
                  let data = try? Data(contentsOf: url),
                  let snapshot = try? decoder().decode(CatalogSnapshot.self, from: data),
                  snapshot.page.total == snapshot.page.items.count,
                  snapshot.page.items.allSatisfy({ $0.product.id == product.id }) else { continue }
            snapshots[product.id] = snapshot
        }
        return snapshots
    }()

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    private static func cachedListing(productID: Int, in directory: URL) -> [CatalogPreset]? {
        let urls = productID == 6
            ? [listingFile(for: productID, in: directory), directory.appendingPathComponent("listing-v1.json")]
            : [listingFile(for: productID, in: directory)]
        for url in urls {
            if let data = try? Data(contentsOf: url),
               let entries = try? JSONDecoder().decode([CatalogPreset].self, from: data),
               entries.allSatisfy({ $0.productID == productID && UUID(uuidString: $0.id) != nil }),
               Set(entries.map(\.id)).count == entries.count {
                return entries
            }
        }
        return nil
    }

    static func localPresetCount(productID: Int, cacheDirectory: URL = cache) -> Int? {
        guard ProductCatalog.product(productID) != nil else { return nil }
        return cachedListing(productID: productID, in: cacheDirectory)?.count ?? snapshots[productID]?.page.total
    }

    static func bundled(productID: Int = 6, cacheDirectory: URL = cache) -> [CatalogPreset] {
        guard ProductCatalog.product(productID) != nil else { return [] }
        var presets = cachedListing(productID: productID, in: cacheDirectory)
            ?? snapshots[productID]?.page.items.map(CatalogPreset.init) ?? []
        for index in presets.indices where !presets[index].isOfficial {
            let preset = presets[index]
            // Older directories have the download count but omit updated_at.
            let details = cachedWorks(for: preset, in: cacheDirectory)
            let dates = details.compactMap(\.updatedAt)
            presets[index].detailUpdatedAt = (dates + [preset.detailUpdatedAt].compactMap { $0 }).max()
            if preset.downloads == nil { presets[index].downloads = details.compactMap { $0.stats?.downloads }.first }
        }
        return presets
    }

    typealias Load = @Sendable (URL) async throws -> Data

    static func sync(productID: Int = 6, cacheDirectory: URL = cache,
                     load: @escaping Load = { try await request($0) }) async throws -> [CatalogPreset] {
        guard ProductCatalog.product(productID) != nil else { throw CatalogError.incompatibleProduct }
        let entries: [CatalogPreset]
        do { entries = try await fetchAllPages(productID: productID, load: load) }
        catch CatalogError.changedDuringSync { entries = try await fetchAllPages(productID: productID, load: load) }
        let previous = Dictionary(uniqueKeysWithValues: bundled(productID: productID, cacheDirectory: cacheDirectory).map { ($0.id, $0) })
        var refreshed = entries
        try await refreshPublicDetails(&refreshed, previous: previous, in: cacheDirectory, load: load)
        try Task.checkCancellation()
        for index in refreshed.indices {
            let work = refreshed[index]
            if let last = previous[work.id] {
                if work.downloadSource == nil && work.updatedAt == last.updatedAt {
                    refreshed[index].downloadSource = last.downloadSource
                }
                refreshed[index].downloads = work.downloads ?? last.downloads
                if let date = last.updatedAt {
                    refreshed[index].detailUpdatedAt = max(work.detailUpdatedAt ?? date, date)
                }
            }
        }
        try Task.checkCancellation()
        try save(JSONEncoder().encode(refreshed), to: listingFile(for: productID, in: cacheDirectory))
        return refreshed
    }

    private static func readPage(productID: Int, page: Int, pageSize: Int, load: Load) async throws -> WorkPage {
        let endpoint = api.appendingPathComponent("frontend/home/search/scene")
        let url = endpoint.appending(queryItems: [
            URLQueryItem(name: "type", value: "all"),
            URLQueryItem(name: "product_ids", value: String(productID)),
            URLQueryItem(name: "page_size", value: String(pageSize)),
            URLQueryItem(name: "page", value: String(page))
        ])
        let bytes = try await load(url)
        let result = try decoder().decode(ServerResponse<WorkPage>.self, from: bytes).value()
        guard result.total >= 0,
              result.items.allSatisfy({ $0.product.id == productID && UUID(uuidString: $0.id) != nil }) else {
            throw CatalogError.invalidCatalog
        }
        return result
    }

    static func publicPresetCount(productID: Int, load: Load = { try await request($0) }) async throws -> Int {
        guard ProductCatalog.product(productID) != nil else { throw CatalogError.incompatibleProduct }
        let page = try await readPage(productID: productID, page: 1, pageSize: 1, load: load)
        guard page.items.count == min(page.total, 1), page.hasMore == (page.total > 1) else {
            throw CatalogError.invalidCatalog
        }
        return page.total
    }

    private static func fetchAllPages(productID: Int, load: Load) async throws -> [CatalogPreset] {
        var page = 1
        var expectedTotal: Int?
        var entries = [CatalogPreset]()
        var ids = Set<String>()
        while true {
            try Task.checkCancellation()
            let result = try await readPage(productID: productID, page: page, pageSize: 50, load: load)
            guard expectedTotal == nil || expectedTotal == result.total else { throw CatalogError.changedDuringSync }
            expectedTotal = result.total
            for work in result.items {
                guard ids.insert(work.id).inserted else { throw CatalogError.changedDuringSync }
                entries.append(CatalogPreset(work))
            }
            guard result.hasMore else { break }
            guard !result.items.isEmpty, entries.count < result.total else { throw CatalogError.changedDuringSync }
            page += 1
        }
        guard entries.count == expectedTotal else { throw CatalogError.changedDuringSync }
        return entries
    }

    /// The public directory usually has no revision. Revalidate community
    /// details even if an older copy of the work already has readable filters.
    private static func refreshPublicDetails(_ presets: inout [CatalogPreset], previous: [String: CatalogPreset], in directory: URL,
                                             load: @escaping Load) async throws {
        let pending = presets.enumerated().filter { _, work in
            if ((!work.isPaid || !work.isOfficial) && work.listingUpdatedAt == nil) || (!work.isOfficial && work.downloads == nil) { return true }
            if !work.isPaid && previous[work.id]?.isPaid == true { return true }
            return !work.isPaid && cachedSettings(for: work, cacheDirectory: directory) == nil
        }
        var remaining = pending.makeIterator()
        try await withThrowingTaskGroup(of: (Int, WorkMetadata?).self) { jobs in
            func scheduleNext() {
                guard let (index, preset) = remaining.next() else { return }
                jobs.addTask {
                    try Task.checkCancellation()
                    do {
                        let (metadata, raw) = try await publicDetail(for: preset, load: load)
                        if metadata.price == 0 && !preset.isPaid,
                           let work = try? decoder().decode(ServerResponse<Work>.self, from: raw).value(),
                           (try? work.settings()) != nil {
                            try? await detailCache.store(work, raw: raw, in: directory)
                        }
                        return (index, metadata)
                    } catch {
                        try Task.checkCancellation()
                        // One private, removed or unavailable work cannot discard the new directory.
                        return (index, nil)
                    }
                }
            }
            for _ in 0..<min(3, pending.count) { scheduleNext() }
            while let (index, metadata) = try await jobs.next() {
                try Task.checkCancellation()
                if let metadata {
                    presets[index].detailUpdatedAt = metadata.updatedAt
                    presets[index].downloadSource = EQDownloadSource(configURL: metadata.configUrl, reportID: metadata.product.hidReportId ?? PhantomHID.report)
                    if !presets[index].isOfficial {
                        if presets[index].downloads == nil { presets[index].downloads = metadata.stats?.downloads }
                    }
                    if metadata.price > 0 { presets[index].price = metadata.price }
                } else if !presets[index].isPaid, let last = previous[presets[index].id], last.isPaid {
                    // A stale free listing cannot establish renewed access while the detail is unavailable.
                    presets[index].price = last.price
                }
                scheduleNext()
            }
        }
    }

    private static func cachedWorks(for preset: CatalogPreset, in directory: URL) -> [Work] {
        let file = directory.appendingPathComponent(preset.id + ".json")
        let disk = (try? Data(contentsOf: file)).flatMap { bytes in
            try? decoder().decode(ServerResponse<Work>.self, from: bytes).value()
        }
        return [disk, snapshots[preset.productID]?.details[preset.id]].compactMap { $0 }.filter {
            $0.id == preset.id && $0.product.id == preset.productID
        }.sorted { ($0.updatedAt ?? "") > ($1.updatedAt ?? "") }
    }

    static func cachedSettings(for preset: CatalogPreset, cacheDirectory: URL = cache) -> EQSettings? {
        guard !preset.isPaid, UUID(uuidString: preset.id) != nil else { return nil }
        for work in cachedWorks(for: preset, in: cacheDirectory) where work.price == 0 {
            if let revision = preset.updatedAt, (work.updatedAt ?? "") < revision { continue }
            if let settings = try? work.settings() { return settings }
        }
        return nil
    }

    static func settings(for preset: CatalogPreset, cacheDirectory: URL = cache,
                         load: @escaping Load = { try await request($0) }) async throws -> EQSettings {
        if let local = cachedSettings(for: preset, cacheDirectory: cacheDirectory) { return local }
        guard !preset.isPaid else { throw CatalogError.server("请先在绯乐官网确认此作品的获取权限。") }
        let (metadata, raw) = try await publicDetail(for: preset, load: load)
        guard metadata.price == 0 else { throw CatalogError.server("此作品的价格有变化，请重新同步。") }
        if let revision = preset.updatedAt, (metadata.updatedAt ?? "") < revision { throw CatalogError.changedDuringSync }
        let work = try decoder().decode(ServerResponse<Work>.self, from: raw).value()
        let settings = try work.settings()
        // Keep the live preview available even when the user's disk is read-only.
        try? await detailCache.store(work, raw: raw, in: cacheDirectory)
        return settings
    }

    static func publishedSettings(in detail: [String: Any]) throws -> EQSettings {
        struct Parameters: Decodable {
            let overallGain: Double
            let filterConfigs: [PublishedFilter]
        }
        let raw = try JSONSerialization.data(withJSONObject: detail)
        let parameters = try decoder().decode(Parameters.self, from: raw)
        guard !parameters.filterConfigs.isEmpty else { throw CatalogError.unavailableSettings }
        return EQSettings(preamp: parameters.overallGain, bands: try parameters.filterConfigs.map { try $0.band() })
    }

    private static func publicDetail(for preset: CatalogPreset, load: Load) async throws -> (WorkMetadata, Data) {
        guard UUID(uuidString: preset.id) != nil else { throw CatalogError.invalidCatalog }
        let url = api.appendingPathComponent("frontend/eqs").appendingPathComponent(preset.id)
        let raw = try await load(url)
        let work = try decoder().decode(ServerResponse<WorkMetadata>.self, from: raw).value()
        guard work.id == preset.id, work.product.id == preset.productID else { throw CatalogError.incompatibleProduct }
        try Task.checkCancellation()
        return (work, raw)
    }

    private static func request(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            if let error = try? JSONDecoder().decode([String: String].self, from: data), let message = error["error"] {
                throw CatalogError.server(message)
            }
            throw CatalogError.server("暂时无法连接官方 EQ 服务，请稍后重试。")
        }
        return data
    }

    private static func save(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    private static let detailCache = DetailCache()

    private actor DetailCache {
        func store(_ work: Work, raw: Data, in directory: URL) throws {
            let file = directory.appendingPathComponent(work.id + ".json")
            // Detail selection and library refresh may fetch the same work concurrently.
            if let previous = try? Data(contentsOf: file),
               let cached = try? decoder().decode(ServerResponse<Work>.self, from: previous).value(),
               cached.id == work.id, cached.product.id == work.product.id,
               let cachedDate = cached.updatedAt, cachedDate > (work.updatedAt ?? "") { return }
            try save(raw, to: file)
        }
    }
}
