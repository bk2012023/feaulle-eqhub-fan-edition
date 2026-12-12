import Foundation

enum PhantomExchangeError: Error {
    case responseTimeout
}

/// A command was sent, but the UI cannot establish which settings are now active.
struct UnconfirmedEQWrite: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}

enum EQWriteStage: String, CaseIterable {
    case connection = "检查连接"
    case identifying = "确认型号"
    case preparing = "获取配置"
    case writing = "写入并等待回执"
    case verifying = "校验回执"
}

/// Every write starts with independent device identification. An accepted USB
/// transfer alone does not prove the EQ was accepted by the DSP.
@MainActor
enum PhantomWriteTransaction {
    static func authorize(productID: Int, infoFrame: () async throws -> Data,
                          exchange: (Data, UInt8) async throws -> Data,
                          decode: (Data) async throws -> [String: Any]) async throws -> (String, TimeInterval) {
        let query = try await infoFrame()
        try Task.checkCancellation()
        let infoReport: Data
        do { infoReport = try await exchange(query, 3) }
        catch PhantomExchangeError.responseTimeout {
            throw HardwareIssue("读取耳机型号超时，EQ 尚未发送。请重新连接 USB-C 后再试。")
        }
        let info = try await decode(infoReport)
        guard info["cmd"] as? Int == 3, let result = info["result"] as? [String: Any],
              result["code"] == nil || result["code"] as? Int == 0,
              let device = result["device_info"] as? [String: Any], device["product_id"] as? Int == productID,
              device["product_type"] as? String == "headphone",
              let context = info["device_context_token"] as? String, !context.isEmpty,
              let expires = info["device_context_expires_at"] as? TimeInterval,
              expires.isFinite, expires.rounded() == expires, expires > Date().timeIntervalSince1970 else {
            throw HardwareIssue("绯乐服务未确认当前耳机与目标型号一致，请重新连接后重试。")
        }
        return (context, expires)
    }

    static func run(
        productID: Int = 6,
        infoFrame: () async throws -> Data,
        exchange: (Data, UInt8) async throws -> Data,
        decode: (Data) async throws -> [String: Any],
        prepare: (String) async throws -> Data,
        accountCurrent: () -> Bool,
        status: (EQWriteStage) -> Void
    ) async throws {
        status(.identifying)
        let (context, expires) = try await authorize(productID: productID, infoFrame: infoFrame, exchange: exchange, decode: decode)
        status(.preparing)
        let frame = try await prepare(context)
        try Task.checkCancellation()
        guard accountCurrent(), expires > Date().timeIntervalSince1970 else {
            throw HardwareIssue("设备或账号授权已变化，请重新确认应用。")
        }
        status(.writing)
        let acknowledgement: Data
        do { acknowledgement = try await exchange(frame, 1) }
        catch PhantomExchangeError.responseTimeout {
            throw UnconfirmedEQWrite("EQ 指令已发送，耳机回执超时。写入结果尚未确认，请先核对当前音色。")
        }
        status(.verifying)
        let decoded: [String: Any]
        do { decoded = try await decode(acknowledgement) }
        catch { throw UnconfirmedEQWrite("指令已发出，但官网未能校验回执。请核对耳机当前配置。") }
        guard accountCurrent(), decoded["cmd"] as? Int == 1, let result = decoded["result"] as? [String: Any],
              let code = result["code"] as? Int else {
            throw UnconfirmedEQWrite("未能校验本次写入的耳机回执，请核对当前配置。")
        }
        guard code == 0 else {
            throw HardwareIssue("官网校验返回状态码 \(code)，本次应用失败。")
        }
        guard acknowledgement.count >= 7,
              acknowledgement.starts(with: [0xff, 0xaa, 1, 1, 1, 1]) else {
            throw UnconfirmedEQWrite("耳机未确认应用成功，请核对当前配置。")
        }
    }
}
