import CryptoKit
import Foundation

struct OfflinePreset: Codable {
    let id: String
    let productID: Int
    let revision: String?
    let settings: EQSettings
    let frame: Data
    let reportID: Int
    var configURL: String? = nil

    static let supportedModels: Set<Int> = [5, 6, 8]

    private struct Envelope: Codable {
        let payload: Data
        let digest: Data
    }

    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PhantomStudio/OfflineEQ-v1", isDirectory: true)

    private static func location(_ row: CatalogPreset, in directory: URL) -> URL? {
        guard let id = UUID(uuidString: row.id), row.price == 0,
              supportedModels.contains(row.productID) else { return nil }
        return directory.appendingPathComponent(String(row.productID)).appendingPathComponent(id.uuidString + ".eq")
    }

    func validate() throws {
        guard (1...8).contains(settings.bands.count), frame.count > 4,
              Int(frame[4]) == 2 + 6 * settings.bands.count else { throw HardwareIssue("离线指令与预设频段不匹配。") }
        _ = try PhantomHID.packet(for: frame, command: 1, capacity: 512, reportID: reportID)
    }

    static func read(_ row: CatalogPreset, settings: EQSettings, in directory: URL = directory) -> Self? {
        guard let url = location(row, in: directory), let packet = readFile(url),
              packet.id == row.id, packet.productID == row.productID,
              (row.downloadSource.map { $0.reportID == packet.reportID && ($0.configURL ?? "") == (packet.configURL ?? "") } ?? (packet.revision == row.updatedAt)),
              packet.settings == settings else { return nil }
        return packet
    }

    static func readFile(_ url: URL) -> Self? {
        guard let data = try? Data(contentsOf: url),
              let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.digest == Data(SHA256.hash(data: envelope.payload)),
              let packet = try? JSONDecoder().decode(Self.self, from: envelope.payload),
              (try? packet.validate()) != nil else { return nil }
        return packet
    }

    static func obtain(_ row: CatalogPreset, settings: EQSettings, in directory: URL = directory,
                       fetch: () async throws -> Self) async throws -> Self {
        if let cached = read(row, settings: settings, in: directory) { return cached }
        let packet = try await fetch()
        guard packet.settings == settings else { throw HardwareIssue("预设参数已更新，请重新同步。") }
        try packet.save(for: row, in: directory)
        return packet
    }

    func save(for row: CatalogPreset, in directory: URL = directory) throws {
        guard let url = Self.location(row, in: directory), row.id == id, row.productID == productID,
              row.updatedAt == revision else { throw HardwareIssue("预设已更新，请重新同步。") }
        try writeFile(url)
    }

    func writeFile(_ url: URL) throws {
        try validate()
        let payload = try JSONEncoder().encode(self)
        let data = try JSONEncoder().encode(Envelope(payload: payload, digest: Data(SHA256.hash(data: payload))))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    static func reconcile(_ rows: [CatalogPreset], productID: Int, in directory: URL = directory) throws {
        let folder = directory.appendingPathComponent(String(productID))
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        let keep = Set(rows.compactMap { location($0, in: directory)?.lastPathComponent })
        for url in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        where url.pathExtension == "eq" && !keep.contains(url.lastPathComponent) {
            try FileManager.default.removeItem(at: url)
        }
    }

    @MainActor
    func write(exchange: (Data, Int) async throws -> Data, defaults: UserDefaults = .standard) async throws {
        try validate()
        let response: Data
        do { response = try await exchange(frame, reportID) }
        catch PhantomExchangeError.responseTimeout { throw UnconfirmedEQWrite("已发送 EQ，等待耳机回执超时。") }
        guard Self.knownReceipt(response, productID: productID, defaults: defaults) else {
            if let sample = Self.receiptSample(response) {
                defaults.set(sample, forKey: "pendingAck.\(productID)")
            }
            throw UnconfirmedEQWrite("写入结果待确认。联网同步可校验新型号的接受回执。")
        }
    }

    static func receiptSample(_ ack: Data) -> Data? {
        guard ack.count >= 7, ack.starts(with: [0xff,0xaa,1,1,1,1]) else { return nil }
        return Data(ack.prefix(7))
    }

    static func knownReceipt(_ ack: Data, productID: Int, defaults: UserDefaults = .standard) -> Bool {
        guard let sample = receiptSample(ack) else { return false }
        return (productID == 6 && sample.last == 0x2b) || defaults.bool(forKey: receiptKey(sample, productID))
    }

    static func receiptKey(_ sample: Data, _ productID: Int) -> String {
        "offlineAck.\(productID)." + sample.base64EncodedString()
    }
}
