import Foundation

struct AppliedEQRecord: Codable, Equatable {
    let title: String
    let productID: Int
    let selectionKey: String
    let settings: EQSettings?
    let date: Date
    var presetID: String? {
        selectionKey.hasPrefix("online:") ? String(selectionKey.dropFirst(7)) : nil
    }
}

/// An ACK attests to a write. The device information query does not expose an active preset name.
struct AppliedEQLedger {
    private(set) var byDevice: [String: AppliedEQRecord]
    private let directory: URL

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("PhantomStudio", isDirectory: true)) {
        self.directory = directory
        let decoder = JSONDecoder()
        let file = directory.appendingPathComponent("confirmed-writes.json")
        byDevice = (try? Data(contentsOf: file)).flatMap { try? decoder.decode([String: AppliedEQRecord].self, from: $0) } ?? [:]

    }

    func lastWrite(productID: Int?) -> AppliedEQRecord? {
        byDevice.values
            .filter { productID == nil || $0.productID == productID }
            .max { $0.date < $1.date }
    }

    mutating func record(_ record: AppliedEQRecord, for deviceKey: String) throws {
        byDevice[deviceKey] = record
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(byDevice).write(to: directory.appendingPathComponent("confirmed-writes.json"), options: .atomic)
    }
}

/// Some DSPs restart their USB interface just after acknowledging a write. On the
/// Phantom this occurs about a second after the ACK. Never carry confirmation
/// to a different unit, USB port, or a later unrelated attachment.
struct ConfirmedUSBConnection {
    private var allowedAttachment: HeadphoneAttachment?
    private var restartUntil: TimeInterval?

    init(_ attachment: HeadphoneAttachment, acknowledgedAt uptime: TimeInterval) {
        allowedAttachment = attachment
        restartUntil = uptime + 5
    }

    mutating func observe(_ scanned: [HeadphoneAttachment], at uptime: TimeInterval) -> Bool {
        guard let previous = allowedAttachment else { return false }
        if scanned.isEmpty { return false }
        guard scanned.count == 1 else {
            allowedAttachment = nil
            return false
        }
        let next = scanned[0]
        if previous.registryID == next.registryID { return true }
        guard let deadline = restartUntil, uptime <= deadline,
              previous.serialDigest != nil, previous.serialDigest == next.serialDigest,
              previous.locationID != nil, previous.locationID == next.locationID,
              previous.vendorID == next.vendorID, previous.usbProductID == next.usbProductID,
              previous.productID == next.productID else {
            allowedAttachment = nil
            return false
        }
        restartUntil = nil
        allowedAttachment = next
        return true
    }
}
