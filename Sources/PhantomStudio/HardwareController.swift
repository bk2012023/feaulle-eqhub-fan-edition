import Foundation
import Combine

@MainActor
final class HardwareController: ObservableObject {
    @Published private(set) var detected = false
    @Published private(set) var connectedProductID: Int?
    @Published private(set) var connectionID: UInt64?
    @Published private(set) var canWrite = false
    @Published private(set) var connectionDescription = "等待 USB 连接"
    @Published private(set) var appliedEQ: AppliedEQRecord?
    @Published private(set) var lastLocalWrite: AppliedEQRecord?
    @Published private(set) var isAppliedInThisSession = false
    private var attachments: [HeadphoneAttachment] = []
    private var ledger = AppliedEQLedger()
    private var confirmedConnection: ConfirmedUSBConnection?
    private var identification: Task<Void, Never>?
    private var identificationAttempt: UInt64?

    var appliedDetail: String {
        if isAppliedInThisSession { return "本次连接已收到耳机确认" }
        if appliedEQ != nil { return "此设备的本机写入记录，当前设置待确认" }
        return "设备信息未提供当前预设名称"
    }
    @Published private(set) var busy = false
    @Published private(set) var writeStage: EQWriteStage?
    @Published private(set) var accountSubject: String?
    var signedIn: Bool { accountSubject != nil }
    @Published private(set) var message = ""
    @Published private(set) var accountError: String?
    @Published var showAccount = false
    let session = HardwareSession()
    private var monitor: Task<Void, Never>?

    init() {
        lastLocalWrite = ledger.lastWrite(productID: nil)
        session.onChange = { [weak self] account in
            guard let self else { return }
            self.accountSubject = account
            self.identification?.cancel()
            self.identification = nil
            self.identificationAttempt = nil
            if account != nil { self.accountError = nil; self.showAccount = false }
            self.refreshDevice()
        }
        session.onLoadFailure = { [weak self] message in
            self?.accountError = message
        }
        refreshDevice()
        monitor = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.refreshDevice()
                await self?.session.refresh()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if self == nil { break }
            }
        }
    }

    deinit { monitor?.cancel(); identification?.cancel() }

    func refreshDevice() {
        let scanned = HeadphoneAttachment.scan()
        guard scanned != attachments else {
            if let attachment = scanned.first, scanned.count == 1 {
                if let id = connectedProductID {
                    let ready = PhantomHID.candidates(for: attachment).count == 1
                    if ready != canWrite { setConnectedModel(id, attachment: attachment) }
                } else { identifyIfPossible(attachment) }
            }
            return
        }
        identification?.cancel()
        identification = nil
        identificationAttempt = nil
        attachments = scanned
        isAppliedInThisSession = confirmedConnection?.observe(scanned, at: ProcessInfo.processInfo.systemUptime) == true
        let one = scanned.count == 1 ? scanned[0] : nil
        connectionID = one?.registryID
        setConnectedModel(one?.productID, attachment: one)
        if let one, one.productID == nil { identifyIfPossible(one) }
    }

    func redetect() {
        // Explicit retry also recovers an unidentified shared-ID device after a network failure.
        if identification == nil { identificationAttempt = nil }
        refreshDevice()
    }

    private func setConnectedModel(_ id: Int?, attachment: HeadphoneAttachment?) {
        connectedProductID = id
        detected = id != nil
        canWrite = id != nil && attachment.map { PhantomHID.candidates(for: $0).count == 1 } == true
        if attachments.count > 1 { connectionDescription = "已连接多台耳机，请仅保留要调音的一台" }
        else if let id, let product = ProductCatalog.product(id) {
            connectionDescription = product.displayName + (canWrite ? " · USB 已连接" : " · 已连接，调音接口不可用")
        } else {
            connectionDescription = attachment == nil ? "等待 USB 连接" : "已连接绯乐 USB 设备，型号待确认"
        }
        appliedEQ = attachment.flatMap { ledger.byDevice[$0.key] }.flatMap { $0.productID == id ? $0 : nil }
        lastLocalWrite = ledger.lastWrite(productID: id)
    }

    /// For a shared VID/PID, an unknown USB name cannot justify picking the first model.
    /// Query only when the official service supplies the very same read-only query for all candidates.
    private func identifyIfPossible(_ attachment: HeadphoneAttachment) {
        guard signedIn, !busy, identificationAttempt != attachment.registryID,
              PhantomHID.candidates(for: attachment).count == 1,
              let account = session.subject else { return }
        identificationAttempt = attachment.registryID
        identification = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled, connectionID == attachment.registryID { identification = nil }
            }
            do {
                let models = ProductCatalog.headphones.filter {
                    $0.vendorID == attachment.vendorID && $0.usbProductID == attachment.usbProductID
                }
                var readQuery: Data?
                for model in models {
                    let data = try await object("/eq/tuning/encode", payload: ["cmd": 3, "product_id": model.id], account: account)
                    let frame = try Self.bytes(data["hex_data"])
                    guard readQuery == nil || readQuery == frame else { return }
                    readQuery = frame
                }
                try Task.checkCancellation()
                let interfaces = PhantomHID.candidates(for: attachment)
                guard let query = readQuery, interfaces.count == 1, let device = interfaces.first else { return }
                try device.open()
                defer { device.close() }
                let response = try await device.exchange(frame: query, command: 3)
                let decoded = try await decode(response, for: attachment, productID: nil, account: account)
                guard decoded["cmd"] as? Int == 3, let result = decoded["result"] as? [String: Any],
                      result["code"] == nil || result["code"] as? Int == 0,
                      let info = result["device_info"] as? [String: Any], info["product_type"] as? String == "headphone",
                      let id = info["product_id"] as? Int, let name = info["name"] as? String,
                      HeadphoneAttachment.match(vendorID: attachment.vendorID, usbProductID: attachment.usbProductID,
                                               usbName: name, products: models) == id,
                      !Task.isCancelled, attachments == [attachment], HeadphoneAttachment.scan() == [attachment]
                else { return }
                setConnectedModel(id, attachment: attachment)
            } catch {
                // Keep the actual attachment visible, with no write target, until it can be identified.
            }
        }
    }

    func signIn() {
        showAccount = true
        session.login()
    }

    func reloadAccount() {
        accountError = nil
        session.web.load(URLRequest(url: session.origin))
        session.login()
    }

    func fetchPersonalConfigurations() async throws -> PersonalConfigurationSnapshot {
        await session.refresh()
        guard let account = session.subject else {
            throw HardwareIssue("请登录绯乐账号后同步个人配置。")
        }
        let snapshot = try await PersonalConfigurations.fetch(accountID: account) { path in
            try await self.readPersonalData(path, account: account)
        }
        guard account == session.subject else { throw HardwareIssue("绯乐账号已切换，请重新同步。") }
        return snapshot
    }

    func deletePersonalConfiguration(_ configuration: PersonalConfiguration, account: String) async throws {
        await session.refresh()
        guard account == session.subject else { throw HardwareIssue("绯乐账号已改变，请重新确认。") }
        try await PersonalConfigurations.delete(configuration) { path in
            try await self.readPersonalData(path, account: account)
        } remove: { path in
            try await self.session.deletePersonalConfiguration(at: path, account: account)
        }
    }

    private func readPersonalData(_ path: String, account: String) async throws -> Data {
        let envelope = try await session.request(path, account: account)
        guard let contents = envelope["data"], JSONSerialization.isValidJSONObject(contents) else {
            throw HardwareIssue("官网未返回个人配置，稍后可以重试。")
        }
        return try JSONSerialization.data(withJSONObject: contents)
    }

    private func accountID() async throws -> String {
        await session.refresh()
        guard let account = session.subject else {
            signIn()
            throw HardwareIssue("请先在绯乐官网登录，完成后即可应用。")
        }
        return account
    }

    func apply(presetID: String, title: String, productID: Int, connectionID: UInt64, selectionKey: String, snapshot: EQSettings, offline: OfflinePreset? = nil) async throws {
        guard UUID(uuidString: presetID) != nil else { throw HardwareIssue("这套预设缺少有效的官网编号。") }
        if let offline {
            guard offline.id == presetID, offline.productID == productID, offline.settings == snapshot else {
                throw HardwareIssue("离线文件与所选预设不匹配。")
            }
            try offline.validate()
        }
        try await perform(title: title, productID: productID, connectionID: connectionID, selectionKey: selectionKey, settings: snapshot, offline: offline) { [self] account, _ in
            let packet = try await self.download(presetID: presetID, productID: productID, settings: snapshot, source: nil, account: account)
            return (packet.frame, packet.source.reportID)
        }
    }

    func fetchOffline(_ row: CatalogPreset, settings: EQSettings, account: String) async throws -> OfflinePreset {
        let packet = try await download(presetID: row.id, productID: row.productID, settings: settings,
                                                 source: row.downloadSource, account: account)
        return OfflinePreset(id: row.id, productID: row.productID, revision: row.updatedAt, settings: settings, frame: packet.frame, reportID: packet.source.reportID, configURL: packet.source.configURL)
    }

    private func download(presetID: String, productID: Int, settings snapshot: EQSettings, source: EQDownloadSource?, account: String) async throws -> (frame: Data, source: EQDownloadSource) {
        let detail = try await object("/frontend/eqs/" + presetID, account: account)
        guard let id = detail["id"] as? String, id.lowercased() == presetID.lowercased(),
              (detail["product"] as? [String: Any])?["id"] as? Int == productID else {
            throw HardwareIssue("该作品与当前耳机型号不匹配。")
        }
        // The vendor may return a purchase-required item: downloading here must never purchase it.
        guard let price = detail["price"], Double(String(describing: price)) == 0 else {
            throw HardwareIssue("这套作品涉及付费权限，请在绯乐官网查看。")
        }
        guard (try? PhantomCatalog.publishedSettings(in: detail)) == snapshot else {
            throw HardwareIssue("官网预设参数已更新或不可读取，请重新同步并确认。")
        }
        let product = detail["product"] as? [String: Any]
        let report = product?["hid_report_id"] as? Int ?? PhantomHID.report
        let actual = EQDownloadSource(configURL: detail["config_url"] as? String, reportID: report)
        if let source, source.reportID != actual.reportID || (source.configURL ?? "") != (actual.configURL ?? "") {
            throw HardwareIssue("官网预设已更新，请重新同步。")
        }
        let data = try await object("/frontend/eqs/download", payload: ["eq_id": presetID], account: account)
        return (try Self.bytes(data["encode_data"]), actual)
    }

    func apply(custom settings: EQSettings, title: String, productID: Int, connectionID: UInt64, selectionKey: String, offline: OfflinePreset? = nil) async throws {
        if let offline {
            guard offline.productID == productID, offline.settings == settings else { throw HardwareIssue("离线调音文件已过期。") }
            try offline.validate()
        }
        try await perform(title: title, productID: productID, connectionID: connectionID, selectionKey: selectionKey, settings: settings, offline: offline) { account, context in
            try await self.encodeCustom(settings, productID: productID, account: account, context: context)
        }
    }

    /// Obtain the vendor's encoder context using the read-only identification command.
    func prepareCustom(_ settings: EQSettings, key: String, productID: Int, account: String) async throws -> OfflinePreset {
        refreshDevice()
        guard !busy, signedIn, account == session.subject, connectedProductID == productID, canWrite,
              attachments.count == 1, let attachment = attachments.first,
              let target = PhantomHID.candidates(for: attachment).first else {
            throw HardwareIssue("请联网登录并连接对应耳机，再同步离线调音文件。")
        }
        busy = true
        defer { busy = false }
        try target.open()
        defer { target.close() }
        let (context, expires) = try await PhantomWriteTransaction.authorize(productID: productID, infoFrame: {
            let data = try await self.object("/eq/tuning/encode", payload: ["cmd": 3, "product_id": productID], account: account)
            return try Self.bytes(data["hex_data"])
        }, exchange: { try await target.exchange(frame: $0, command: $1) },
        decode: { try await self.decode($0, for: attachment, productID: productID, account: account) })
        let packet = try await encodeCustom(settings, productID: productID, account: account, context: context)
        guard session.subject == account, HeadphoneAttachment.scan() == [attachment], expires > Date().timeIntervalSince1970 else {
            throw HardwareIssue("设备或账号已变化，请重新同步。")
        }
        return OfflinePreset(id: key, productID: productID, revision: nil, settings: settings, frame: packet.0, reportID: packet.1)
    }

    private func encodeCustom(_ settings: EQSettings, productID: Int, account: String, context: String) async throws -> (Data, Int) {
        let types: [EQFilterType: Int] = [.peak: 0, .lowShelf: 1, .highShelf: 2, .lowPass: 3, .highPass: 4]
        guard !settings.bands.isEmpty, settings.bands.count <= 8,
              settings.preamp.isFinite,
              settings.bands.allSatisfy({ (20...20_000).contains($0.frequency) && $0.frequency.rounded() == $0.frequency &&
                  (0.001...999).contains($0.q) && $0.gain.isFinite }) else {
            throw HardwareIssue("请检查频率、增益与 Q 值。")
        }
        let bands: [[String: Any]] = settings.bands.map {
            ["type": types[$0.type]!, "freq": $0.frequency, "gain": $0.filterGain, "q": $0.q]
        }
        let limits = try await object("/eq/tuning/preload", payload: ["target_device_id": productID], context: context, account: account)
        let overallGain = try Self.effectiveOverallGain(settings, limits: limits)
        let data = try await object("/eq/tuning/encode", payload: ["cmd": 1, "product_id": productID,
            "overall_gain": overallGain, "eq_bands": bands], context: context, account: account)
        let frame = try Self.bytes(data["hex_data"])
        guard frame.count > 4, Int(frame[4]) == 2 + 6 * bands.count else {
            throw HardwareIssue("官网返回的频段数量与待应用的配置不符。")
        }
        return (frame, limits["hid_report_id"] as? Int ?? PhantomHID.report)
    }

    static func effectiveOverallGain(_ settings: EQSettings, limits: [String: Any]) throws -> Double {
        guard limits["product_type"] as? String == "headphone",
              let available = limits["filter_configs"] as? [[String: Any]], settings.bands.count == available.count,
              let low = limits["eq_gain_min"] as? Double, let high = limits["eq_gain_max"] as? Double,
              low <= high, settings.bands.allSatisfy({ (low...high).contains($0.filterGain) }) else {
            throw HardwareIssue("当前设备允许的频段数量或增益范围有变化，请参照绯乐专业模式核对。")
        }
        let gain = limits["gain_protocol"] as? [String: Any] ?? ["min_db": -50, "max_db": 50, "step_db": 1]
        guard let minimum = (gain["min_db"] as? NSNumber)?.doubleValue,
              let maximum = (gain["max_db"] as? NSNumber)?.doubleValue,
              let step = (gain["step_db"] as? NSNumber)?.doubleValue,
              [minimum, maximum, step].allSatisfy({ $0.isFinite && $0 == $0.rounded() }),
              minimum < maximum, step > 0 else {
            throw HardwareIssue("设备的整体增益协议无效，请重新加载配置。")
        }
        let automatic = (limits["gain_settings"] as? [String: Any])?["auto_gain_enabled"] as? Bool == true
        let master: Double
        if automatic {
            let peak = max(0, settings.bands.map(\.filterGain).max() ?? 0)
            // Feaulle's professional editor rounds the highest boost up, then places
            // the compensating attenuation on the device's grid anchored at min_db.
            master = peak == 0 ? 0 : minimum + floor((-ceil(peak) - minimum) / step) * step
        } else {
            master = settings.preamp
            guard (low...high).contains(master) else {
                throw HardwareIssue("整体增益须在 \(low) 至 \(high) dB 之间。")
            }
        }
        guard master.isFinite, master == master.rounded(), (minimum...maximum).contains(master),
              (master - minimum).truncatingRemainder(dividingBy: step) == 0 else {
            throw HardwareIssue(automatic ? "自动增益超出耳机支持的范围，请降低频段增益后重试。" : "整体增益超出设备协议允许的范围或步长。")
        }
        return master

    }

    private func perform(title: String, productID: Int, connectionID: UInt64, selectionKey: String, settings: EQSettings,
                         offline: OfflinePreset? = nil, prepare: (String, String) async throws -> (frame: Data, reportID: Int)) async throws {
        guard !busy else { throw HardwareIssue("正在应用另一套配置。") }
        writeStage = .connection
        message = EQWriteStage.connection.rawValue
        busy = true
        defer { writeStage = nil; busy = false }
        do {
            refreshDevice()
            guard connectedProductID == productID, self.connectionID == connectionID, attachments.count == 1,
                  let attachment = attachments.first, canWrite else {
                throw HardwareIssue("当前耳机与确认时的目标不同，请重新选择。")
            }
            let candidates = PhantomHID.candidates(for: attachment)
            guard let target = candidates.first, candidates.count == 1 else {
                throw HardwareIssue("请确认耳机已连接且只有一个可用的 USB 调音接口。")
            }
            let account = offline == nil ? try await accountID() : nil
            try target.open()
            defer { target.close() }
            var writeReportID = PhantomHID.report
            var acknowledgedAt: TimeInterval?
            if let packet = offline {
                writeStage = .writing
                confirmedConnection = nil
                isAppliedInThisSession = false
                try await packet.write { frame, report in
                    try await target.exchange(frame: frame, command: 1, outputReportID: report)
                }
                acknowledgedAt = ProcessInfo.processInfo.systemUptime
            } else if let account {
                var ack: Data?
                try await PhantomWriteTransaction.run(
                    productID: productID,
                    infoFrame: {
                        let data = try await self.object("/eq/tuning/encode", payload: ["cmd": 3, "product_id": productID], account: account)
                        return try Self.bytes(data["hex_data"])
                    },
                    exchange: { frame, command in
                        if command == 1 {
                            self.confirmedConnection = nil
                            self.isAppliedInThisSession = false
                        }
                        let response = try await target.exchange(frame: frame, command: command,
                                                                 outputReportID: command == 1 ? writeReportID : PhantomHID.report)
                        if command == 1 { acknowledgedAt = ProcessInfo.processInfo.systemUptime; ack = response }
                        return response
                    },
                    decode: { try await self.decode($0, for: attachment, productID: productID, account: account) },
                    prepare: { context in
                        let packet = try await prepare(account, context)
                        writeReportID = packet.reportID
                        return packet.frame
                    },
                    accountCurrent: { self.session.subject == account },
                    status: { self.writeStage = $0; self.message = $0.rawValue }
                )
                if let ack, let sample = OfflinePreset.receiptSample(ack) {
                    UserDefaults.standard.set(true, forKey: OfflinePreset.receiptKey(sample, productID))
                }
            }
            let record = AppliedEQRecord(title: title, productID: productID, selectionKey: selectionKey, settings: settings, date: Date())
            do { try ledger.record(record, for: attachment.key); message = "耳机已确认应用" }
            catch { message = "耳机已确认应用，但本机记录未能保存。" }
            if let acknowledgedAt { confirmedConnection = ConfirmedUSBConnection(attachment, acknowledgedAt: acknowledgedAt) }
            // The ACK was received from the original open handle. Recheck which
            // device is visible now, since server verification is asynchronous.
            refreshDevice()
            isAppliedInThisSession = confirmedConnection?.observe(attachments, at: ProcessInfo.processInfo.systemUptime) == true
            setConnectedModel(connectedProductID, attachment: attachments.count == 1 ? attachments[0] : nil)
        } catch {
            message = error.localizedDescription
            throw error
        }
    }

    func verifyPendingReceipts(account: String) async {
        for model in ProductCatalog.headphones {
            let key = "pendingAck.\(model.id)"
            guard let sample = UserDefaults.standard.data(forKey: key), OfflinePreset.receiptSample(sample) == sample else { continue }
            let payload: [String: Any] = ["vendor_id": String(format: "0x%X", model.vendorID),
                "device_product_id": String(format: "0x%X", model.usbProductID), "product_id": model.id,
                "hex_data": sample.map { String(format: "%02X", $0) }.joined()]
            if let result = try? await object("/eq/tuning/decode", payload: payload, account: account),
               result["cmd"] as? Int == 1, (result["result"] as? [String: Any])?["code"] as? Int == 0,
               session.subject == account {
                UserDefaults.standard.set(true, forKey: OfflinePreset.receiptKey(sample, model.id))
                if UserDefaults.standard.data(forKey: key) == sample { UserDefaults.standard.removeObject(forKey: key) }
            }
        }
    }

    private func object(_ path: String, payload: [String: Any]? = nil, context: String? = nil, account: String) async throws -> [String: Any] {
        let response = try await session.request(path, payload: payload, context: context, account: account)
        guard let object = response["data"] as? [String: Any] else { throw HardwareIssue("官网未提供所需的配置。") }
        return object
    }

    private func decode(_ bytes: Data, for attachment: HeadphoneAttachment, productID: Int?, account: String) async throws -> [String: Any] {
        var input: [String: Any] = ["vendor_id": String(format: "0x%X", attachment.vendorID),
                                    "device_product_id": String(format: "0x%X", attachment.usbProductID),
                                    "hex_data": bytes.map { String(format: "%02X", $0) }.joined()]
        if let productID { input["product_id"] = productID }
        return try await object("/eq/tuning/decode", payload: input, account: account)
    }

    private static func bytes(_ value: Any?) throws -> Data {
        guard let source = value as? String else { throw HardwareIssue("官网未返回可应用的 EQ 数据。") }
        let chars = source.utf8.filter { $0 != 32 && $0 != 10 && $0 != 13 && $0 != 9 }
        func nibble(_ value: UInt8) -> UInt8? {
            switch value { case 48...57: return value - 48; case 65...70: return value - 55; case 97...102: return value - 87; default: return nil }
        }
        guard !chars.isEmpty, chars.count <= 1024, chars.count.isMultiple(of: 2) else { throw HardwareIssue("官网指令长度无效。") }
        var data = Data()
        for i in stride(from: 0, to: chars.count, by: 2) {
            guard let a = nibble(chars[i]), let b = nibble(chars[i + 1]) else { throw HardwareIssue("官网指令格式无效。") }
            data.append(a << 4 | b)
        }
        return data
    }
}
