import ServiceManagement
import XCTest
@testable import PhantomStudio

private final class FakeLoginItemService: LoginItemService {
    enum Operation: Equatable { case register, unregister }
    enum Failure: Error { case unavailable }

    var status: SMAppService.Status = .notRegistered
    var statusAfterRegistration: SMAppService.Status = .enabled
    var failure: Failure?
    private(set) var operations: [Operation] = []

    func register() throws {
        operations.append(.register)
        if let failure { throw failure }
        status = statusAfterRegistration
    }

    func unregister() throws {
        operations.append(.unregister)
        if let failure { throw failure }
        status = .notRegistered
    }
}

final class LoginItemSettingTests: XCTestCase {
    @MainActor func testOpeningAndRefreshingReadsExternalChangesWithoutWriting() {
        let service = FakeLoginItemService()
        let setting = LoginItemSetting(service: service, openSystemSettings: { XCTFail("Unexpected settings request") })
        XCTAssertEqual(setting.status, .notRegistered)
        XCTAssertNil(setting.errorMessage)

        for status: SMAppService.Status in [.enabled, .requiresApproval, .notRegistered] {
            service.status = status
            setting.refresh()
            XCTAssertEqual(setting.status, status)
        }
        XCTAssertTrue(service.operations.isEmpty)
    }

    @MainActor func testRepeatedRequestsOnlyChangeRegistrationOnce() {
        let service = FakeLoginItemService()
        let setting = LoginItemSetting(service: service, openSystemSettings: { XCTFail("Unexpected settings request") })
        setting.setEnabled(false)
        setting.setEnabled(true)
        setting.setEnabled(true)
        XCTAssertEqual(setting.status, .enabled)
        XCTAssertEqual(service.operations, [.register])

        setting.setEnabled(false)
        setting.setEnabled(false)
        XCTAssertEqual(setting.status, .notRegistered)
        XCTAssertEqual(service.operations, [.register, .unregister])
    }

    @MainActor func testPendingApprovalUsesSystemSettingsWithoutRegisteringAgain() {
        let service = FakeLoginItemService()
        service.statusAfterRegistration = .requiresApproval
        var settingsRequests = 0
        let setting = LoginItemSetting(service: service, openSystemSettings: { settingsRequests += 1 })
        setting.setEnabled(true)
        XCTAssertEqual(setting.status, .requiresApproval)
        let requestsBeforeRetry = settingsRequests
        setting.setEnabled(true)
        XCTAssertEqual(settingsRequests, requestsBeforeRetry + 1)
        XCTAssertEqual(service.operations, [.register])

        service.status = .enabled
        setting.refresh()
        XCTAssertEqual(setting.status, .enabled)
        XCTAssertEqual(service.operations, [.register])
    }

    @MainActor func testFailuresKeepActualRegistrationAndCanBeRetried() {
        let service = FakeLoginItemService()
        let setting = LoginItemSetting(service: service, openSystemSettings: { XCTFail("Unexpected settings request") })
        service.failure = .unavailable
        setting.setEnabled(true)
        XCTAssertEqual(setting.status, .notRegistered)
        XCTAssertNotNil(setting.errorMessage)

        service.failure = nil
        setting.setEnabled(true)
        XCTAssertEqual(setting.status, .enabled)
        XCTAssertNil(setting.errorMessage)

        service.failure = .unavailable
        setting.setEnabled(false)
        XCTAssertEqual(setting.status, .enabled)
        XCTAssertNotNil(setting.errorMessage)
        XCTAssertEqual(service.operations, [.register, .register, .unregister])
    }
}
