import Foundation
import CryptoKit
import IOKit

/// One physical USB attachment, even when a DSP exports multiple HID/audio interfaces.
struct HeadphoneAttachment: Equatable {
    let registryID: UInt64
    let vendorID: Int
    let usbProductID: Int
    let productID: Int?
    let serialDigest: String?
    var locationID: Int? = nil

    static func match(vendorID: Int, usbProductID: Int, usbName: String,
                      products: [FeaulleProduct] = ProductCatalog.headphones, allowUSBIdentity: Bool = false) -> Int? {
        // This is the same normalization used by the manufacturer's device picker.
        func normalized(_ s: String) -> String {
            s.lowercased().filter { !($0.isWhitespace || $0 == "-") }
        }
        let name = normalized(usbName)
        let candidates = products.filter { $0.vendorID == vendorID && $0.usbProductID == usbProductID }
        if allowUSBIdentity, candidates.count == 1, let model = candidates.first, OfflinePreset.supportedModels.contains(model.id) {
            if products.contains(where: { normalized($0.shortName) == name && $0.id != model.id }) { return nil }
            return model.id
        }
        guard !name.isEmpty else { return nil }
        let matches = products.filter {
            $0.vendorID == vendorID && $0.usbProductID == usbProductID && normalized($0.shortName) == name
        }
        return matches.count == 1 ? matches[0].id : nil
    }

    static func scan() -> [HeadphoneAttachment] {
        guard let matching = IOServiceMatching("IOUSBHostDevice") else { return [] }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var devices = [HeadphoneAttachment]()
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func property(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            guard let vid = property("idVendor") as? Int, let pid = property("idProduct") as? Int,
                  ProductCatalog.headphones.contains(where: { $0.vendorID == vid && $0.usbProductID == pid })
            else { continue }
            var identifier: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(service, &identifier) == KERN_SUCCESS else { continue }
            let name = property("USB Product Name") as? String ?? ""
            devices.append(.init(registryID: identifier, vendorID: vid, usbProductID: pid,
                                 productID: match(vendorID: vid, usbProductID: pid, usbName: name, allowUSBIdentity: true),
                                 serialDigest: serialDigest(property("USB Serial Number") as? String),
                                 locationID: property("locationID") as? Int))
        }
        return devices.sorted { $0.registryID < $1.registryID }
    }

    /// Never store a raw serial number or use a USB port as a device identifier.
    static func serialDigest(_ value: String?) -> String? {
        guard let serial = value?.trimmingCharacters(in: .whitespacesAndNewlines), serial.count >= 6,
              Set(serial).count > 2, !["0123456789", "123456", "12345678", "00000001", "1234567890"].contains(serial)
        else { return nil }
        return SHA256.hash(data: Data(serial.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// A registry ID is valid only for this boot and this USB attachment.
    static let bootID: String = {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 1 else { return UUID().uuidString }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &buffer, &size, nil, 0) == 0 else { return UUID().uuidString }
        return String(cString: buffer)
    }()
    var key: String {
        "\(productID ?? 0):" + (serialDigest.map { "usb-serial-" + $0 } ?? "attachment-\(Self.bootID)-\(registryID)")
    }
}
