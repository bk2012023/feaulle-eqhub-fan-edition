import Foundation
import IOKit
import IOKit.hid

struct HardwareIssue: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// Only the numbered EQ interface of the selected physical headphone is eligible. The codec and
/// acknowledgement interpretation belong to Feaulle's authenticated service.
final class PhantomHID {
    static let report = 0x54

    let handle: IOHIDDevice
    let registryID: UInt64
    let attachment: HeadphoneAttachment
    private let outputSizes: [Int: Int]
    private let inputReportIDs: Set<UInt32>
    private let input = UnsafeMutablePointer<UInt8>.allocate(capacity: 513)
    private var opened = false
    private var expected: UInt8 = 0
    private var waiting: CheckedContinuation<Data, Error>?
    private var timeout: Task<Void, Never>?

    private init(handle: IOHIDDevice, registryID: UInt64, attachment: HeadphoneAttachment, outputSizes: [Int: Int], inputReportIDs: Set<UInt32>) {
        self.handle = handle
        self.registryID = registryID
        self.attachment = attachment
        self.outputSizes = outputSizes
        self.inputReportIDs = inputReportIDs
    }

    static func candidates(for attachment: HeadphoneAttachment) -> [PhantomHID] {
        guard let matching = IOServiceMatching("IOHIDDevice") as NSMutableDictionary? else { return [] }
        matching[kIOPropertyMatchKey] = [kIOHIDVendorIDKey: attachment.vendorID, kIOHIDProductIDKey: attachment.usbProductID]
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var devices = [PhantomHID]()
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard usbAncestorID(of: service) == attachment.registryID,
                  let handle = IOHIDDeviceCreate(kCFAllocatorDefault, service),
                  let descriptor = IOHIDDeviceGetProperty(handle, kIOHIDReportDescriptorKey as CFString) as? Data,
                  let outputs = reportSizes(descriptor, mainItem: 0x90),
                  let bytes = outputs[report], (6...512).contains(bytes),
                  let inputSizes = reportSizes(descriptor, mainItem: 0x80) else { continue }
            let inputs = Set(inputSizes.compactMap { id, count in
                (1...255).contains(id) && (6...512).contains(count) ? UInt32(id) : nil
            })
            guard !inputs.isEmpty else { continue }
            var identifier: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(service, &identifier) == KERN_SUCCESS else { continue }
            devices.append(PhantomHID(handle: handle, registryID: identifier, attachment: attachment, outputSizes: outputs, inputReportIDs: inputs))
        }
        return devices
    }

    private static func usbAncestorID(of service: io_service_t) -> UInt64? {
        var current = service
        IOObjectRetain(current)
        defer { IOObjectRelease(current) }
        while IOObjectConformsTo(current, "IOUSBHostDevice") == 0 {
            var parent = io_registry_entry_t()
            guard IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent) == KERN_SUCCESS else { return nil }
            IOObjectRelease(current)
            current = parent
        }
        var id: UInt64 = 0
        return IORegistryEntryGetRegistryEntryID(current, &id) == KERN_SUCCESS ? id : nil
    }

    /// HID short items specify sizes in bits and can split one output report into several fields.
    static func outputBytes(_ descriptor: Data, id: Int) -> Int? {
        reportSizes(descriptor, mainItem: 0x90)?[id]
    }

    private static func reportSizes(_ descriptor: Data, mainItem: Int) -> [Int: Int]? {
        let bytes = Array(descriptor)
        var state = (id: 0, size: 0, count: 0)
        var stack: [(id: Int, size: Int, count: Int)] = []
        var offset = 0
        var bits = [Int: Int]()
        while offset < bytes.count {
            let key = Int(bytes[offset])
            offset += 1
            if key == 0xfe {
                guard offset + 2 <= bytes.count else { return nil }
                offset += 2 + Int(bytes[offset])
                guard offset <= bytes.count else { return nil }
                continue
            }
            let length = [0, 1, 2, 4][key & 3]
            guard offset + length <= bytes.count else { return nil }
            var value = 0
            for index in 0..<length { value |= Int(bytes[offset + index]) << (8 * index) }
            offset += length
            switch key & 0xfc {
            case 0x74: state.size = value
            case 0x84: state.id = value
            case 0x94: state.count = value
            case 0xa4: stack.append(state)
            case 0xb4:
                guard let previous = stack.popLast() else { return nil }
                state = previous
            case mainItem:
                guard state.size <= 4096, state.count <= 4096 else { return nil }
                bits[state.id, default: 0] += state.size * state.count
                guard (bits[state.id] ?? 0) <= 4096 else { return nil }
            default: break
            }
        }
        return bits.filter { $0.value > 0 }.mapValues { ($0 + 7) / 8 }
    }

    @MainActor func open() throws {
        guard IOHIDDeviceOpen(handle, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            throw HardwareIssue("无法打开耳机的 USB 调音接口。请关闭正在写入的调音窗口，重新插入 USB-C 后重试。")
        }
        opened = true
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceScheduleWithRunLoop(handle, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceRegisterInputReportCallback(handle, input, 513, { raw, result, _, type, id, pointer, length in
            guard let raw, result == kIOReturnSuccess, type == kIOHIDReportTypeInput,
                  length > 0, length <= 513 else { return }
            let transport = Unmanaged<PhantomHID>.fromOpaque(raw).takeUnretainedValue()
            // The source is scheduled exclusively on the main run loop above.
            MainActor.assumeIsolated { transport.received(Data(bytes: pointer, count: length), reportID: id) }
        }, context)
    }

    @MainActor func close() {
        guard opened else { return }
        opened = false
        IOHIDDeviceRegisterInputReportCallback(handle, input, 513, nil, nil)
        IOHIDDeviceUnscheduleFromRunLoop(handle, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceClose(handle, IOOptionBits(kIOHIDOptionsTypeNone))
        finish(.failure(HardwareIssue("耳机已断开，当前操作已结束。")))
    }

    deinit { input.deallocate() }

    @MainActor func exchange(frame: Data, command: UInt8, outputReportID: Int = PhantomHID.report) async throws -> Data {
        guard opened, waiting == nil, HeadphoneAttachment.scan() == [attachment],
              Self.candidates(for: attachment).contains(where: { $0.registryID == registryID }) else {
            throw HardwareIssue("耳机连接已变化，请重新选择应用。")
        }
        guard let capacity = outputSizes[outputReportID], (6...512).contains(capacity) else {
            throw HardwareIssue("此 USB 接口未提供官网指定的输出报告。")
        }
        let packet = try Self.packet(for: frame, command: command, capacity: capacity, reportID: outputReportID)
        return try await withCheckedThrowingContinuation { continuation in
            waiting = continuation
            expected = command
            timeout = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                guard !Task.isCancelled else { return }
                self?.finish(.failure(PhantomExchangeError.responseTimeout))
            }
            let result = packet.withUnsafeBufferPointer { buffer in
                IOHIDDeviceSetReport(handle, kIOHIDReportTypeOutput, CFIndex(outputReportID), buffer.baseAddress!, buffer.count)
            }
            if result != kIOReturnSuccess { finish(.failure(HardwareIssue("USB 指令发送失败，请重新连接耳机后重试。"))) }
        }
    }

    static func packet(for frame: Data, command: UInt8, capacity: Int, reportID: Int = PhantomHID.report) throws -> [UInt8] {
        let bytes = [UInt8](frame)
        guard (1...255).contains(reportID), command == 1 || command == 3,
              bytes.count >= 6, Array(bytes.prefix(4)) == [0xaa, 0xff, 1, command],
              bytes.count >= 6 + Int(bytes[4]), bytes.count <= capacity,
              bytes.dropFirst(6 + Int(bytes[4])).allSatisfy({ $0 == 0 }),
              command != 3 || bytes[4] == 0,
              command != 1 || (bytes[4] >= 8 && (Int(bytes[4]) - 2).isMultiple(of: 6)) else {
            throw HardwareIssue("官网返回的指令与耳机的 EQ 接口不匹配，已取消发送。")
        }
        // IOHIDDeviceSetReport includes the numbered report ID in the report buffer.
        var packet = [UInt8](repeating: 0, count: capacity + 1)
        packet[0] = UInt8(reportID)
        packet.replaceSubrange(1..<(1 + bytes.count), with: bytes)
        return packet
    }

    /// The Phantom sends queries and EQ settings on 0x54, but can answer on 0x4B.
    /// Match the callback ID to its optional prefix before matching the pending command.
    static func responsePayload(_ report: Data, reportID: UInt32, command: UInt8, allowedIDs: Set<UInt32> = [0x4B, 0x54]) -> Data? {
        guard allowedIDs.contains(reportID), (1...255).contains(reportID), command == 1 || command == 3 else { return nil }
        let payload = report.first == UInt8(reportID) ? report.dropFirst() : report[...]
        guard payload.count >= 6, payload.starts(with: [0xFF, 0xAA, 1, command]),
              payload.count >= 6 + Int(payload[payload.startIndex + 4]) else { return nil }
        return Data(payload)
    }

    @MainActor private func received(_ report: Data, reportID: UInt32) {
        guard waiting != nil, let response = Self.responsePayload(report, reportID: reportID, command: expected, allowedIDs: inputReportIDs)
        else { return }
        finish(.success(response))
    }

    @MainActor private func finish(_ result: Result<Data, Error>) {
        timeout?.cancel()
        timeout = nil
        let continuation = waiting
        waiting = nil
        continuation?.resume(with: result)
    }
}
