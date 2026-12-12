import Foundation
import CryptoKit
import SwiftUI

struct SoundDraft: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var summary: String
    var settings: EQSettings
    var updated: Date
    let productID: Int

    init(id: UUID, title: String, settings: EQSettings, updated: Date, productID: Int, summary: String = "") {
        self.id = id
        self.title = title
        self.summary = summary
        self.settings = settings
        self.updated = updated
        self.productID = productID
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = try fields.decode(UUID.self, forKey: .id)
        title = try fields.decode(String.self, forKey: .title)
        summary = try fields.decodeIfPresent(String.self, forKey: .summary) ?? ""
        settings = try fields.decode(EQSettings.self, forKey: .settings)
        updated = try fields.decode(Date.self, forKey: .updated)
        // 1.1 only supported Phantom; all pre-model drafts belong to that product.
        productID = try fields.decodeIfPresent(Int.self, forKey: .productID) ?? 6
    }
}

enum LibrarySection: String, CaseIterable, Identifiable {
    case official = "官方精调", community = "社区作品", drafts = "我的调音"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .official: return "checkmark.seal"
        case .community: return "person.2"
        case .drafts: return "slider.horizontal.3"
        }
    }
}

enum SoundSelection: Hashable {
    case online(String)
    case local(UUID)
    case personal(String)
}

private struct PersonalCache: Codable {
    var configurations: [PersonalConfiguration]
    let updated: Date
    let skippedCount: Int
}

@MainActor final class LibraryStore: ObservableObject {
    @Published private(set) var presets: [CatalogPreset] = []
    @Published private var storedDrafts: [SoundDraft] = []
    @Published private(set) var activeProductID: Int
    @Published private(set) var connectedProductID: Int?
    @Published private(set) var followsConnectedProduct: Bool
    private static let menuOrder = ProductCatalog.headphones + ProductCatalog.all
        .filter { !$0.isHeadphone }.sorted { $0.id < $1.id }
    @Published private var presetCounts: [Int: Int]
    @Published private(set) var checkingModels = false
    var browsableProducts: [FeaulleProduct] {
        Self.menuOrder.filter { (presetCounts[$0.id] ?? 0) > 0 }
    }
    var drafts: [SoundDraft] { storedDrafts.filter { $0.productID == activeProductID } }
    var activeProduct: FeaulleProduct? { ProductCatalog.product(activeProductID) }
    @Published private(set) var syncing = false
    @Published private(set) var syncedAt: Date?
    @Published var libraryError: String?
    @Published var section: LibrarySection = .official
    @Published var selection: SoundSelection?
    @Published var query = ""
    private let directory: URL
    private let defaults: UserDefaults
    private var refreshes = [Int: Task<[CatalogPreset], Error>]()
    @Published private(set) var offlineStatus = ""
    private(set) var personalAccount: String?
    private var personalTicket: UUID?
    private var removedDuringPersonalRefresh = Set<String>()
    @Published private var pendingPersonalDeletes: [String: String] = [:]
    var deletingPersonalID: String? { personalAccount.flatMap { pendingPersonalDeletes[$0] } }
    private var restorePersonalSelection: String?
    @Published private(set) var personalConfigurations: [PersonalConfiguration] = []
    @Published private(set) var syncingPersonal = false
    @Published private(set) var personalError: String?
    @Published private(set) var personalUpdated: Date?
    @Published private(set) var personalSkipped = 0

    init(directory: URL? = nil, defaults: UserDefaults = .standard) {
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhantomStudio", isDirectory: true)
        self.defaults = defaults
        let pinned = defaults.object(forKey: "pinnedProductID") as? Int
        let last = defaults.object(forKey: "libraryProductID") as? Int ?? 6
        let chosen = pinned ?? last
        let ids = Self.menuOrder.map(\.id)
        var counts = PresetAvailability.localCounts(productIDs: ids)
        for id in ids {
            if let count = defaults.object(forKey: "catalogWorkCount.\(id)") as? Int {
                counts[id] = count
            }
        }
        presetCounts = counts
        let initialProduct = (counts[chosen] ?? 0) > 0 ? chosen : ids.first { (counts[$0] ?? 0) > 0 } ?? 6
        activeProductID = initialProduct
        followsConnectedProduct = pinned != initialProduct
        if let pinned, (counts[pinned] ?? 0) == 0 {
            defaults.removeObject(forKey: "pinnedProductID")
            followsConnectedProduct = true
        }
        presets = PhantomCatalog.bundled(productID: activeProductID)
        syncedAt = defaults.object(forKey: "catalogUpdated.\(activeProductID)") as? Date
            ?? (activeProductID == 6 ? defaults.object(forKey: "catalogUpdated") as? Date : nil)
        let draftFile = self.directory.appendingPathComponent("drafts.json")
        if FileManager.default.fileExists(atPath: draftFile.path) {
            do { storedDrafts = try JSONDecoder().decode([SoundDraft].self, from: Data(contentsOf: draftFile)) }
            catch { libraryError = "未能读取已保存的调音。请检查本机资料库文件。"; draftFileUnreadable = true }
        }
        if let name = defaults.string(forKey: "librarySection"), let previous = LibrarySection(rawValue: name) {
            section = previous
        }
        if let previous = defaults.string(forKey: "lastSelection") {
            switch section {
            case .drafts:
                if previous.hasPrefix("personal/") { restorePersonalSelection = previous }
                else { selection = UUID(uuidString: previous).map(SoundSelection.local) }
            default: selection = .online(previous)
            }
        }
        useAccount(defaults.string(forKey: "lastOfflineProfile"))
        choosePopulatedSection()
        reconcileSelection()
    }

    private var draftFileUnreadable = false

    private var sectionPresets: [CatalogPreset] {
        guard section != .drafts else { return [] }
        return presets.filter { $0.isOfficial == (section == .official) }
    }

    var visiblePresets: [CatalogPreset] {
        let terms = query.split(whereSeparator: { $0.isWhitespace })
        guard !terms.isEmpty else { return sectionPresets }
        return sectionPresets.filter { preset in
            let haystack = ([preset.title, preset.author] + preset.tags).joined(separator: " ")
            return terms.allSatisfy { haystack.localizedCaseInsensitiveContains(String($0)) }
        }
    }
    var visibleDrafts: [SoundDraft] {
        drafts.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
    }
    var selectedPreset: CatalogPreset? {
        guard case let .online(id) = selection else { return nil }
        return presets.first { $0.id == id }
    }
    private var previewCache: (preset: CatalogPreset, syncedAt: Date?, settings: EQSettings?)?

    // The first frame of a new selection can use its local curve while the live request starts.
    var cachedPresetSettings: EQSettings? {
        guard let preset = selectedPreset else { return nil }
        if let previewCache, previewCache.preset == preset, previewCache.syncedAt == syncedAt {
            return previewCache.settings
        }
        let settings = PhantomCatalog.cachedSettings(for: preset)
        previewCache = (preset, syncedAt, settings)
        return settings
    }
    var selectedDraft: SoundDraft? {
        guard case let .local(id) = selection else { return nil }
        return drafts.first { $0.id == id }
    }
    private var personalForProduct: [PersonalConfiguration] {
        personalConfigurations.filter { $0.productID == activeProductID }
    }
    var hasMyTunings: Bool { !drafts.isEmpty || !personalForProduct.isEmpty }

    var visiblePersonal: [PersonalConfiguration] {
        personalForProduct.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
    }
    var selectedPersonal: PersonalConfiguration? {
        guard case let .personal(id) = selection else { return nil }
        return personalForProduct.first { $0.id == id }
    }

    // Search narrows the cards; the hero keeps its target as long as the item still exists.
    func reconcileSelection() {
        if section == .drafts {
            if selectedDraft != nil || selectedPersonal != nil { return }
            selection = drafts.first.map { .local($0.id) } ?? personalForProduct.first.map { .personal($0.id) }
        } else {
            let rows = sectionPresets
            if case let .online(id) = selection, rows.contains(where: { $0.id == id }) { return }
            let first = section == .official ? rows.first(where: { $0.title == "影-流行女声" }) ?? rows.first : rows.first
            selection = first.map { .online($0.id) }
        }
    }
    func remember() {
        defaults.set(section.rawValue, forKey: "librarySection")
        switch selection {
        case .online(let id): defaults.set(id, forKey: "lastSelection")
        case .local(let id): defaults.set(id.uuidString, forKey: "lastSelection")
        case .personal(let id):
            if let account = personalAccount {
                defaults.set("personal/" + accountKey(account) + "/" + id, forKey: "lastSelection")
            }
        case nil: defaults.removeObject(forKey: "lastSelection")
        }
    }
    func switchSection(_ next: LibrarySection) {
        guard section != next else { return }
        query = ""
        section = next
        reconcileSelection()
    }
    func selectProduct(_ id: Int) {
        guard (presetCounts[id] ?? 0) > 0 else { return }
        followsConnectedProduct = false
        defaults.set(id, forKey: "pinnedProductID")
        showProduct(id)
    }

    func followConnectedProduct() {
        followsConnectedProduct = true
        defaults.removeObject(forKey: "pinnedProductID")
        showProduct(connectedProductID ?? activeProductID)
    }

    func connectionChanged(to id: Int?) {
        connectedProductID = id
        if followsConnectedProduct {
            if let id { showProduct(id) } else { reconcileBrowsableProduct() }
        }
    }

    private func showProduct(_ id: Int) {
        guard id != activeProductID, ProductCatalog.product(id) != nil else { return }
        syncing = refreshes[id] != nil
        activeProductID = id
        defaults.set(id, forKey: "libraryProductID")
        query = ""
        libraryError = nil
        syncedAt = defaults.object(forKey: "catalogUpdated.\(id)") as? Date
        presets = PhantomCatalog.bundled(productID: id)
        choosePopulatedSection()
        reconcileSelection()
        remember()
    }

    private func choosePopulatedSection() {
        guard section != .drafts, !presets.isEmpty,
              !presets.contains(where: { $0.isOfficial == (section == .official) }) else { return }
        section = section == .community ? .official : .community
    }

    private func reconcileBrowsableProduct() {
        // A connected headphone can still have this user's local drafts even when its public directory is empty.
        if followsConnectedProduct, connectedProductID == activeProductID { return }
        guard presetCounts[activeProductID] == 0 else { return }
        followsConnectedProduct = true
        defaults.removeObject(forKey: "pinnedProductID")
        if let destination = connectedProductID ?? browsableProducts.first?.id { showProduct(destination) }
    }

    func recordPresetCounts(_ confirmed: [Int: Int]) {
        var counts = presetCounts
        for (id, count) in confirmed where count >= 0 && ProductCatalog.product(id) != nil {
            counts[id] = count
            defaults.set(count, forKey: "catalogWorkCount.\(id)")
        }
        if counts != presetCounts { presetCounts = counts }
        reconcileBrowsableProduct()
    }

    func refreshAvailableProducts() async {
        guard !checkingModels else { return }
        checkingModels = true
        defer { checkingModels = false }
        // The selected product already gets a full catalog refresh.
        let otherIDs = Self.menuOrder.map(\.id).filter { $0 != activeProductID }
        guard let confirmed = try? await PresetAvailability.refresh(productIDs: otherIDs), !Task.isCancelled else { return }
        recordPresetCounts(confirmed.filter { $0.key != activeProductID })
    }

    @discardableResult
    func refresh(productID: Int? = nil) async -> [CatalogPreset]? {
        let id = productID ?? activeProductID
        if let existing = refreshes[id] { return try? await existing.value }
        let task = Task { try await PhantomCatalog.sync(productID: id) }
        refreshes[id] = task
        if activeProductID == id { syncing = true }
        defer {
            refreshes[id] = nil
            if activeProductID == id { syncing = false }
        }
        do {
            let fetched = try await task.value
            let stamp = Date()
            defaults.set(stamp, forKey: "catalogUpdated.\(id)")
            if activeProductID == id {
                let wasEmpty = presets.isEmpty
                presets = fetched
                syncedAt = stamp
                libraryError = nil
                if wasEmpty { choosePopulatedSection() }
                reconcileSelection()
            }
            recordPresetCounts([id: fetched.count])
            return fetched
        } catch {
            if activeProductID == id { libraryError = "预设同步未完成。可继续使用已缓存的预设。\n" + error.localizedDescription }
            return nil
        }
    }

    func refreshOffline(hardware: HardwareController) async {
        var ready = 0, missing = 0, failed = 0
        let current = activeProductID
        let account = hardware.accountSubject
        let ids = [current] + OfflinePreset.supportedModels.sorted().filter { $0 != current }
        for id in ids {
            guard !Task.isCancelled else { return }
            guard let rows = await refresh(productID: id) else {
                failed += 1
                for row in PhantomCatalog.bundled(productID: id) where row.price == 0 {
                    if let settings = PhantomCatalog.cachedSettings(for: row), OfflinePreset.read(row, settings: settings) != nil {
                        ready += 1
                    }
                }
                continue
            }
            guard OfflinePreset.supportedModels.contains(id), let model = ProductCatalog.product(id) else { continue }
            do { try OfflinePreset.reconcile(rows, productID: id) } catch { failed += 1 }
            for row in rows where row.price == 0 {
                guard let settings = PhantomCatalog.cachedSettings(for: row) else { missing += 1; continue }
                do {
                    _ = try await OfflinePreset.obtain(row, settings: settings) {
                        guard let account, hardware.accountSubject == account else { throw HardwareIssue("请登录后下载预设。") }
                        self.offlineStatus = "正在保存 " + model.displayName + " 的预设 · 已就绪 " + String(ready) + " 套"
                        return try await hardware.fetchOffline(row, settings: settings, account: account)
                    }
                    ready += 1
                } catch { missing += 1 }
            }
        }
        offlineStatus = "可离线写入 \(ready) 套"
        if missing > 0 { offlineStatus += " · \(missing) 套" + (account == nil ? "需登录同步" : "待补齐") }
        if failed > 0 { offlineStatus += " · \(failed) 个型号同步未完成" }
    }

    private struct CustomTarget {
        let key: String
        let product: Int
        let settings: EQSettings
    }

    private func customTargets() -> [CustomTarget] {
        var rows = storedDrafts.map { CustomTarget(key: "local:" + $0.id.uuidString, product: $0.productID, settings: $0.settings) }
        if let account = personalAccount {
            rows += personalConfigurations.map { CustomTarget(key: "personal:" + accountKey(account) + ":" + $0.id, product: $0.productID, settings: $0.settings) }
        }
        return rows
    }

    private func customFile(_ key: String) -> URL {
        directory.appendingPathComponent("CustomEQ-v1").appendingPathComponent(accountKey(key) + ".eq")
    }

    func currentOffline(settings: EQSettings) -> OfflinePreset? {
        if let row = selectedPreset { return OfflinePreset.read(row, settings: settings) }
        let key: String
        if let draft = selectedDraft { key = "local:" + draft.id.uuidString }
        else if let row = selectedPersonal, let account = personalAccount { key = "personal:" + accountKey(account) + ":" + row.id }
        else { return nil }
        guard let packet = OfflinePreset.readFile(customFile(key)), packet.id == key,
              packet.productID == activeProductID, packet.settings == settings else { return nil }
        return packet
    }

    @Published private(set) var customOfflineStatus = ""
    private var preparingCustom = false
    private var retryCustom = false

    func prepareCustomFiles(hardware: HardwareController) async {
        if preparingCustom { retryCustom = true; return }
        preparingCustom = true
        defer { preparingCustom = false }
        repeat {
            retryCustom = false
            let rows = customTargets()
            var ready = 0
            var failure: String?
            for row in rows {
                let file = customFile(row.key)
                if let packet = OfflinePreset.readFile(file), packet.id == row.key, packet.settings == row.settings, packet.productID == row.product {
                    ready += 1; continue
                }
                guard failure == nil, let account = hardware.accountSubject, hardware.canWrite, hardware.connectedProductID == row.product else { continue }
                do {
                    let packet = try await hardware.prepareCustom(row.settings, key: row.key, productID: row.product, account: account)
                    guard account == hardware.accountSubject, customTargets().contains(where: { $0.key == row.key && $0.product == row.product && $0.settings == row.settings }) else { continue }
                    try packet.writeFile(file)
                    ready += 1
                } catch { failure = error.localizedDescription }
            }
            customOfflineStatus = rows.isEmpty ? "" : "我的调音可离线写入 " + String(ready) + "/" + String(rows.count) + " 套"
            if ready < rows.count { customOfflineStatus += " · " + (failure ?? "联网登录并接上对应耳机后可补齐") }
        } while retryCustom
    }

    private func accountKey(_ account: String) -> String {
        SHA256.hash(data: Data(account.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func personalCacheName(_ account: String) -> String {
        "personal-" + accountKey(account) + ".json"
    }

    private func readPersonalCache(_ account: String) throws -> PersonalCache {
        let name = personalCacheName(account)
        let data = try Data(contentsOf: directory.appendingPathComponent(name))
        var cache = try JSONDecoder().decode(PersonalCache.self, from: data)
        let removed = Set(defaults.stringArray(forKey: name + ".deleted") ?? [])
        cache.configurations.removeAll { removed.contains($0.id.lowercased()) }
        return cache
    }

    private func writePersonalCache(_ cache: PersonalCache, account: String) throws {
        let name = personalCacheName(account)
        try write(cache, name: name)
        defaults.removeObject(forKey: name + ".deleted")
    }

    func useAccount(_ account: String?) {
        guard personalAccount != account else { return }
        personalTicket = nil
        removedDuringPersonalRefresh.removeAll()
        syncingPersonal = false
        personalAccount = account
        defaults.set(account, forKey: "lastOfflineProfile")
        personalError = nil
        let cached = account.flatMap { try? readPersonalCache($0) }
        personalConfigurations = cached?.configurations ?? []
        personalUpdated = cached?.updated
        personalSkipped = cached?.skippedCount ?? 0
        if case .personal = selection { selection = nil }
        if let account, let restore = restorePersonalSelection {
            restorePersonalSelection = nil
            if section == .drafts, let record = personalForProduct.first(where: { "personal/" + accountKey(account) + "/" + $0.id == restore }) {
                selection = .personal(record.id)
            }
        }
        if section == .drafts { reconcileSelection() }
    }

    func refreshPersonal(account: String, read: () async throws -> PersonalConfigurationSnapshot) async {
        guard account == personalAccount, personalTicket == nil else { return }
        let ticket = UUID()
        personalTicket = ticket
        syncingPersonal = true
        personalError = nil
        defer {
            if personalTicket == ticket {
                personalTicket = nil
                syncingPersonal = false
                removedDuringPersonalRefresh.removeAll()
            }
        }
        do {
            let snapshot = try await read()
            guard !Task.isCancelled, personalTicket == ticket, personalAccount == account, snapshot.accountID == account else { return }
            // A read started before the delete receipt can still include the deleted configuration.
            let remaining = snapshot.configurations.filter { !removedDuringPersonalRefresh.contains($0.id.lowercased()) }
            let cache = PersonalCache(configurations: remaining, updated: Date(), skippedCount: snapshot.skippedCount)
            personalConfigurations = cache.configurations
            personalUpdated = cache.updated
            personalSkipped = cache.skippedCount
            if section == .drafts { reconcileSelection() }
            do { try writePersonalCache(cache, account: account) }
            catch { personalError = "已读取官网配置，本机缓存写入失败。" }
        } catch {
            guard !Task.isCancelled, personalTicket == ticket, personalAccount == account else { return }
            personalError = error.localizedDescription
        }
    }

    func deletePersonalConfiguration(_ configuration: PersonalConfiguration, account: String,
                                     remove: () async throws -> Void) async throws {
        guard personalAccount == account else { throw CatalogError.server("绯乐账号已切换，请重新确认。") }
        guard deletingPersonalID == nil else { throw CatalogError.server("正在删除官网配置，请稍候。") }
        guard personalConfigurations.contains(configuration) else {
            throw CatalogError.server("这套官网配置已发生变化，请重新同步并确认。")
        }
        pendingPersonalDeletes[account] = configuration.id
        defer { pendingPersonalDeletes.removeValue(forKey: account) }
        try Task.checkCancellation()
        try await remove()

        let id = configuration.id.lowercased()
        do {
            var cache: PersonalCache
            if personalAccount == account {
                if personalTicket != nil { removedDuringPersonalRefresh.insert(id) }
                personalConfigurations.removeAll { $0.id.lowercased() == id }
                if section == .drafts {
                    reconcileSelection()
                    remember()
                }
                cache = PersonalCache(configurations: personalConfigurations, updated: personalUpdated ?? Date(),
                                      skippedCount: personalSkipped)
            } else {
                // A late receipt belongs to the original user's offline cache.
                cache = try readPersonalCache(account)
                cache.configurations.removeAll { $0.id.lowercased() == id }
            }
            try writePersonalCache(cache, account: account)
            try? FileManager.default.removeItem(at: customFile("personal:" + accountKey(account) + ":" + configuration.id))
        } catch {
            // A stale, unwritable cache must not bring this record back at the next offline launch.
            let key = personalCacheName(account) + ".deleted"
            var removed = Set(defaults.stringArray(forKey: key) ?? [])
            removed.insert(id)
            defaults.set(Array(removed), forKey: key)
            if personalAccount == account { personalError = "官网已删除该配置，本机缓存未能保存。请重新同步。" }
        }
    }

    func saveDraft(id: UUID?, title: String, settings: EQSettings, productID: Int? = nil, summary: String? = nil) throws {
        if draftFileUnreadable { throw CocoaError(.fileReadCorruptFile) }
        let target = productID ?? activeProductID
        let previous = id.flatMap { draftID in storedDrafts.first { $0.id == draftID } }
        if id != nil && previous == nil { throw CocoaError(.fileNoSuchFile) }
        guard ProductCatalog.product(target)?.isHeadphone == true, previous == nil || previous?.productID == target else {
            throw CatalogError.incompatibleProduct
        }
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let draft = SoundDraft(id: id ?? UUID(), title: clean.isEmpty ? "未命名调音" : clean,
                              settings: settings, updated: Date(), productID: target,
                              summary: summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? previous?.summary ?? "")
        let next = [draft] + storedDrafts.filter { $0.id != draft.id }
        try write(next, name: "drafts.json")
        storedDrafts = next
        if target != activeProductID { selectProduct(target) }
        section = .drafts
        query = ""
        selection = .local(draft.id)
        remember()
    }

    func deleteDraft(id: UUID, productID: Int) throws {
        if draftFileUnreadable { throw CocoaError(.fileReadCorruptFile) }
        guard let draft = storedDrafts.first(where: { $0.id == id }) else { return }
        guard draft.productID == productID else { throw CatalogError.incompatibleProduct }
        let oldIndex = drafts.firstIndex { $0.id == id } ?? 0
        let remaining = storedDrafts.filter { $0.id != id }
        try write(remaining, name: "drafts.json")
        storedDrafts = remaining
        try? FileManager.default.removeItem(at: customFile("local:" + id.uuidString))
        if selection == .local(id) {
            let siblings = drafts
            selection = siblings.isEmpty ? personalForProduct.first.map { .personal($0.id) } : .local(siblings[min(oldIndex, siblings.count - 1)].id)
        }
        remember()
    }
    private func write<T: Encodable>(_ value: T, name: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: directory.appendingPathComponent(name), options: .atomic)
    }
}

extension CatalogPreset {
    var displayTitle: String {
        guard isOfficial, let name = ProductCatalog.product(productID)?.tuningTitlePrefix,
              title.hasPrefix(name + "-") else { return title }
        return String(title.dropFirst(name.count + 1))
    }
}
