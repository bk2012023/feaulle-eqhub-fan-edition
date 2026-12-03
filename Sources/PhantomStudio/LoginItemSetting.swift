import Combine
import ServiceManagement

protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

@MainActor
final class LoginItemSetting: ObservableObject {
    @Published private(set) var status: SMAppService.Status
    @Published private(set) var errorMessage: String?
    private let service: any LoginItemService
    let openSystemSettings: () -> Void

    init(service: any LoginItemService = SMAppService.mainApp,
         openSystemSettings: @escaping () -> Void = { SMAppService.openSystemSettingsLoginItems() }) {
        self.service = service
        self.openSystemSettings = openSystemSettings
        status = service.status
    }

    func refresh() {
        let current = service.status
        if status != current { errorMessage = nil }
        status = current
    }

    func setEnabled(_ enabled: Bool) {
        refresh()
        errorMessage = nil
        if enabled && status == .requiresApproval {
            openSystemSettings()
            return
        }
        if enabled && status == .enabled || !enabled && status == .notRegistered { return }
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
            refresh()
        } catch {
            refresh()
            let reachedRequestedState = enabled ? (status == .enabled || status == .requiresApproval) : status == .notRegistered
            if !reachedRequestedState {
                errorMessage = error.localizedDescription
            }
        }
    }
}
