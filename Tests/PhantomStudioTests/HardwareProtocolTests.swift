import Foundation
import XCTest
@testable import PhantomStudio

final class HardwareProtocolTests: XCTestCase {
    // Report 0x54 on the Phantom exposes 56 payload bytes after its report ID.
    func testReportCapacityFromDescriptor() throws {
        let descriptor = Data([0x85,0x4b,0x75,8,0x95,56,0x91,2,
                               0x85,0x54,0x75,8,0x95,56,0x81,3,0x95,56,0x91,2])
        XCTAssertEqual(PhantomHID.outputBytes(descriptor, id: 0x54), 56)
        XCTAssertNil(PhantomHID.outputBytes(descriptor, id: 0x22))
        XCTAssertNil(PhantomHID.outputBytes(Data([0x85]), id: 0x54))
    }

    func testNumberedReportsIncludeIdAndAreZeroPadded() throws {
        let query = Data([0xaa,0xff,1,3,0,0x88])
        let packet = try PhantomHID.packet(for: query, command: 3, capacity: 56)
        XCTAssertEqual(packet.count, 57)
        XCTAssertEqual(Array(packet.prefix(7)), [0x54,0xaa,0xff,1,3,0,0x88])
        XCTAssertTrue(packet.dropFirst(7).allSatisfy { $0 == 0 })
    }

    func testDeviceInfoArrivesOnSeparateInputReport() {
        // The connected Phantom returned a 40-byte model payload inside a 56-byte report.
        // The identity bytes are synthetic. The real device's identifier is not in the fixture.
        let model = Data([0xff, 0xaa, 1, 3, 40]) + Data(repeating: 0, count: 51)
        let numberedModel = Data([0x4b]) + model
        XCTAssertEqual(PhantomHID.responsePayload(numberedModel, reportID: 0x4b, command: 3), model)
        XCTAssertEqual(PhantomHID.responsePayload(model, reportID: 0x4b, command: 3), model)

        let ack = Data([0xff, 0xaa, 1, 1, 1, 1, 0])
        XCTAssertEqual(PhantomHID.responsePayload(Data([0x4b]) + ack, reportID: 0x4b, command: 1), ack)
        XCTAssertEqual(PhantomHID.responsePayload(ack, reportID: 0x54, command: 1), ack)
    }

    func testResponseRequiresMatchingReportAndCompleteExpectedCommand() {
        let ack = Data([0xff, 0xaa, 1, 1, 1, 1, 0])
        XCTAssertNil(PhantomHID.responsePayload(ack, reportID: 0x22, command: 1))
        XCTAssertNil(PhantomHID.responsePayload(Data([0x54]) + ack, reportID: 0x4b, command: 1))
        XCTAssertNil(PhantomHID.responsePayload(ack, reportID: 0x4b, command: 3))
        XCTAssertNil(PhantomHID.responsePayload(ack.dropLast(), reportID: 0x4b, command: 1))
        XCTAssertNil(PhantomHID.responsePayload(Data([0xff, 0xaa, 1, 2, 1, 1, 0]), reportID: 0x4b, command: 2))
    }

    func testRejectsInvalidOrUnrelatedCommandsBeforeTransmission() {
        let malformed: [(Data, UInt8)] = [
            (Data([0xaa,0xff,1,5,0,0]),5),
            (Data([0xaa,0xff,1,1,0,0]),3),
            (Data([0xaa,0xff,1,3,1,0,0]),3),
            (Data([0xaa,0xff,1,1,8,0]),1),
            (Data([0xaa,0xff,1,3,0,0,0x42]),3),
        ]
        for (bytes, cmd) in malformed {
            XCTAssertThrowsError(try PhantomHID.packet(for: bytes, command: cmd, capacity: 56))
        }
    }
}

extension HardwareProtocolTests {
    @MainActor
    func testOfficialConfirmationRequiresDeviceContextAndMatchingAck() async throws {
        enum Outcome: CaseIterable {
            case accepted, rejected, wrongDevice, expired, changedAccount
            case serverRefused, badAckCommand, decodeFailed, infoTimeout, writeTimeout
        }
        for outcome in Outcome.allCases {
            var sent = [UInt8]()
            var stages = [EQWriteStage]()
            var prepared = false
            let info = Data([0xff,0xaa,1,3,0,0])
            let ack = Data([0xff,0xaa,1,1,1, outcome == .rejected ? 0 : 1,0])
            var success = false
            do {
                try await PhantomWriteTransaction.run(
                    infoFrame: { Data([3]) },
                    exchange: { bytes, cmd in
                        sent.append(cmd)
                        if (cmd == 3 && outcome == .infoTimeout) || (cmd == 1 && outcome == .writeTimeout) {
                            throw PhantomExchangeError.responseTimeout
                        }
                        return cmd == 3 ? info : ack
                    },
                    decode: { bytes in
                        if bytes == info {
                            let expiry = floor(Date().timeIntervalSince1970) + (outcome == .expired ? -1 : 300)
                            return ["cmd": 3, "result": ["code": 0, "device_info": ["product_id": outcome == .wrongDevice ? 5 : 6, "product_type": "headphone"]],
                                    "device_context_token": "test-only", "device_context_expires_at": expiry]
                        }
                        if outcome == .decodeFailed { throw HardwareIssue("network") }
                        return ["cmd": outcome == .badAckCommand ? 3 : 1, "result": ["code": outcome == .serverRefused ? 9 : 0]]
                    },
                    prepare: { context in
                        XCTAssertEqual(context, "test-only")
                        prepared = true
                        return Data([1])
                    },
                    accountCurrent: { outcome != .changedAccount }, status: { stages.append($0) }
                )
                success = true
            } catch {
                XCTAssertNotEqual(outcome, .accepted)
                let uncertain = [.rejected, .badAckCommand, .decodeFailed, .writeTimeout].contains(outcome)
                let feedback = ApplyButtonFeedback.failure(error)
                XCTAssertEqual(feedback, uncertain ? .unconfirmed(error.localizedDescription) : .failed(error.localizedDescription))
                XCTAssertEqual(feedback.reason, error.localizedDescription)
                if outcome == .infoTimeout { XCTAssertTrue(error.localizedDescription.contains("EQ 尚未发送")) }
                if outcome == .writeTimeout { XCTAssertTrue(error.localizedDescription.contains("写入结果尚未确认")) }
            }
            XCTAssertEqual(success, outcome == .accepted)
            XCTAssertEqual(prepared, ![.wrongDevice, .expired, .infoTimeout].contains(outcome))
            XCTAssertEqual(sent, [.expired, .wrongDevice, .changedAccount, .infoTimeout].contains(outcome) ? [3] : [3,1])
            var expectedStages: [EQWriteStage] = [.identifying]
            if prepared { expectedStages.append(.preparing) }
            if sent.contains(1) {
                expectedStages.append(.writing)
                if outcome != .writeTimeout { expectedStages.append(.verifying) }
            }
            XCTAssertEqual(stages, expectedStages)
        }
    }
}

extension HardwareProtocolTests {
    @MainActor
    func testAutomaticAndManualPreampMatchOfficialGainGrid() throws {
        var settings = EQSettings.flat
        settings.preamp = 4
        settings.bands[2].gain = 3
        var limits: [String: Any] = [
            "product_type": "headphone", "filter_configs": [[String: Any]](repeating: [:], count: 6),
            "eq_gain_min": -10.0, "eq_gain_max": 10.0,
            "gain_settings": ["auto_gain_enabled": true]
        ]
        XCTAssertEqual(try HardwareController.effectiveOverallGain(settings, limits: limits), -3)
        for type in [EQFilterType.highPass, .lowPass] {
            settings.bands[2].type = type
            settings.bands[2].gain = 16
            XCTAssertEqual(try HardwareController.effectiveOverallGain(settings, limits: limits), 0)
            XCTAssertEqual(settings.bands[2].filterGain, 0)
        }
        settings.bands[2].type = .peak
        settings.bands[2].gain = 3.2
        limits["gain_protocol"] = ["min_db": -9, "max_db": 9, "step_db": 2]
        XCTAssertEqual(try HardwareController.effectiveOverallGain(settings, limits: limits), -5)
        limits["gain_protocol"] = ["min_db": -2, "max_db": 10, "step_db": 1]
        XCTAssertThrowsError(try HardwareController.effectiveOverallGain(settings, limits: limits))
        settings.bands[2].gain = -2
        XCTAssertEqual(try HardwareController.effectiveOverallGain(settings, limits: limits), 0)
        limits["gain_settings"] = ["auto_gain_enabled": false]
        XCTAssertEqual(try HardwareController.effectiveOverallGain(settings, limits: limits), 4)
    }
}

extension HardwareProtocolTests {
    func testOfficialUSBIdentificationDisambiguatesSharedTuplesWithoutGuessing() throws {
        let lyric = try XCTUnwrap(ProductCatalog.product(2))
        let century = try XCTUnwrap(ProductCatalog.product(3))
        let lian = try XCTUnwrap(ProductCatalog.product(1))
        let models = [lyric, century, lian]
        XCTAssertEqual(Set(models.map(\.vendorID)).count, 1)
        XCTAssertEqual(Set(models.map(\.usbProductID)).count, 1)
        XCTAssertEqual(HeadphoneAttachment.match(vendorID: lyric.vendorID, usbProductID: lyric.usbProductID,
                                                 usbName: " L-y rIc\t", products: models), lyric.id)
        XCTAssertNil(HeadphoneAttachment.match(vendorID: lyric.vendorID, usbProductID: lyric.usbProductID,
                                               usbName: "USB Headset", products: models))
        XCTAssertNil(HeadphoneAttachment.match(vendorID: lyric.vendorID, usbProductID: 0, usbName: "Lyric", products: models))
        XCTAssertNil(HeadphoneAttachment.match(vendorID: lyric.vendorID, usbProductID: lyric.usbProductID,
                                               usbName: "Lyric", products: [lyric, lyric]))
    }

    func testConfirmedWritesAreScopedByDeviceAndSurviveRelaunch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var ledger = AppliedEQLedger(directory: directory)
        let first = HeadphoneAttachment(registryID: 123, vendorID: 1, usbProductID: 2, productID: 6, serialDigest: nil)
        let second = HeadphoneAttachment(registryID: 124, vendorID: 1, usbProductID: 2, productID: 6, serialDigest: nil)
        let record = AppliedEQRecord(title: "测试调音", productID: 6, selectionKey: "local:example", settings: .flat, date: Date())
        try ledger.record(record, for: first.key)
        let restored = AppliedEQLedger(directory: directory)
        XCTAssertEqual(restored.byDevice[first.key], record)
        XCTAssertNil(restored.byDevice[second.key])
        XCTAssertEqual(restored.lastWrite(productID: 6), record)
        XCTAssertNil(restored.lastWrite(productID: 8))
    }

    func testReportOverrideIsValidatedAgainstItsNumber() throws {
        let query = Data([0xaa, 0xff, 1, 3, 0, 0x88])
        let customProfile = try PhantomHID.packet(for: query, command: 3, capacity: 56, reportID: 0x53)
        XCTAssertEqual(customProfile.first, 0x53)
        XCTAssertThrowsError(try PhantomHID.packet(for: query, command: 3, capacity: 56, reportID: 0))
        let ack = Data([0x58, 0xff, 0xaa, 1, 1, 1, 1, 0])
        XCTAssertNil(PhantomHID.responsePayload(ack, reportID: 0x58, command: 1))
        XCTAssertEqual(PhantomHID.responsePayload(ack, reportID: 0x58, command: 1, allowedIDs: [0x58]), Data(ack.dropFirst()))
    }
}

extension HardwareProtocolTests {
    func testOnlyImmediateSamePortFirmwareRestartKeepsAnAcknowledgedWrite() {
        func device(_ id: UInt64, port: Int? = 7, serial: String? = "A") -> HeadphoneAttachment {
            HeadphoneAttachment(registryID: id, vendorID: 1, usbProductID: 2, productID: 6,
                               serialDigest: serial, locationID: port)
        }
        let first = device(10)
        var connection = ConfirmedUSBConnection(first, acknowledgedAt: 100)
        XCTAssertTrue(connection.observe([first], at: 100.5))
        XCTAssertFalse(connection.observe([], at: 101))
        XCTAssertTrue(connection.observe([device(11)], at: 102))
        XCTAssertTrue(connection.observe([device(11)], at: 200))
        XCTAssertFalse(connection.observe([device(12)], at: 201))

        var twice = ConfirmedUSBConnection(first, acknowledgedAt: 100)
        XCTAssertTrue(twice.observe([device(11)], at: 101))
        XCTAssertFalse(twice.observe([device(12)], at: 102))
        for (attached, elapsed) in [([device(11)], 6.0), ([device(11, port: 8)], 1),
                                    ([device(11, serial: "B")], 1), ([device(11, serial: nil)], 1),
                                    ([device(10), device(11)], 1)] {
            var connection = ConfirmedUSBConnection(first, acknowledgedAt: 0)
            XCTAssertFalse(connection.observe(attached, at: elapsed))
            XCTAssertFalse(connection.observe([device(12)], at: elapsed + 0.1))
        }
    }
}
