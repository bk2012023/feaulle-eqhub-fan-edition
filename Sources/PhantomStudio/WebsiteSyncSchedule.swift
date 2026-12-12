import AppKit
import Combine
import Foundation

enum WebsiteSyncInterval: String, CaseIterable, Identifiable {
    case off, hourly, sixHourly, daily

    var id: Self { self }

    var title: String {
        switch self {
        case .off: return "关闭"
        case .hourly: return "1 小时"
        case .sixHourly: return "6 小时"
        case .daily: return "1 天"
        }
    }

    var duration: TimeInterval? {
        switch self {
        case .off: return nil
        case .hourly: return 3_600
        case .sixHourly: return 21_600
        case .daily: return 86_400
        }
    }
}

@MainActor
final class WebsiteSyncSchedule: ObservableObject {
    enum Trigger { case automatic, manual }

    @Published private(set) var interval: WebsiteSyncInterval
    @Published private(set) var isSyncing = false
    @Published private var anchor: Date
    private let defaults: UserDefaults
    private let now: () -> Date
    private var subscriptions = Set<AnyCancellable>()
    private var catalogTask: Task<Void, Never>?
    private var deadlineTask: Task<Void, Never>?
    private var pendingManual = false
    private var refreshAction: (@MainActor () async -> Void)?
    private static let storageKey = "websiteSyncSchedule.v1"

    var nextAutomaticSync: Date? {
        interval.duration.map { anchor.addingTimeInterval($0) }
    }

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        let saved = defaults.dictionary(forKey: Self.storageKey)
        interval = (saved?["interval"] as? String).flatMap(WebsiteSyncInterval.init(rawValue:)) ?? .off
        let savedAnchor = saved?["anchor"] as? Date
        anchor = savedAnchor ?? now()
        if interval != .off && savedAnchor == nil { save() }
    }

    deinit {
        catalogTask?.cancel()
        deadlineTask?.cancel()
    }

    /// A reopened window reconnects to this existing schedule without triggering a launch refresh.
    func start(library: LibraryStore, hardware: HardwareController) {
        guard refreshAction == nil else { return }
        let refreshPersonal: @MainActor (String) async -> Void = { account in
            guard account == hardware.accountSubject else { return }
            library.useAccount(account)
            await library.refreshPersonal(account: account, read: hardware.fetchPersonalConfigurations)
        }
        refreshAction = {
            async let catalog: Void = library.refreshOffline(hardware: hardware)
            async let availability: Void = library.refreshAvailableProducts()
            if let account = hardware.accountSubject {
                await hardware.verifyPendingReceipts(account: account)
                await refreshPersonal(account)
            }
            await library.prepareCustomFiles(hardware: hardware)
            _ = await (catalog, availability)
        }
        hardware.$connectedProductID.removeDuplicates()
            .sink { id in
                library.connectionChanged(to: id)
                if id != nil { Task { await library.prepareCustomFiles(hardware: hardware) } }
            }
            .store(in: &subscriptions)
        library.$activeProductID.removeDuplicates().dropFirst()
            .sink { [weak self] _ in
                self?.catalogTask?.cancel()
                self?.catalogTask = Task {
                    guard !Task.isCancelled else { return }
                    await library.refresh()
                }
            }
            .store(in: &subscriptions)
        hardware.$accountSubject
            .sink { [weak self] account in
                guard let self else { return }
                if account != nil || hardware.session.resolvedAccount { library.useAccount(account) }
                if account != nil {
                    if self.isSyncing { self.pendingManual = true } else { self.refresh(.manual) }
                }
            }
            .store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh(.automatic) }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: .syncSounds)
            .sink { [weak self] _ in self?.refresh(.manual) }
            .store(in: &subscriptions)
        refresh(.manual)
    }

    func refresh(_ trigger: Trigger) {
        guard let refreshAction else { return }
        Task { await perform(trigger, sync: refreshAction) }
    }

    func setInterval(_ value: WebsiteSyncInterval) {
        guard interval != value else { return }
        anchor = now()
        interval = value
        save()
        scheduleNextRefresh()
    }

    func perform(_ trigger: Trigger, sync: @escaping @MainActor () async -> Void) async {
        guard !Task.isCancelled else { return }
        guard !isSyncing else { return }
        if case .automatic = trigger {
            guard let deadline = nextAutomaticSync, deadline <= now() else { return }
        }
        isSyncing = true
        // A changed deadline or a cancelled caller must not interrupt an in-flight refresh.
        repeat {
            pendingManual = false
            await Task { await sync() }.value
        } while pendingManual
        // A failed attempt also advances the deadline, so waking offline cannot cause an immediate retry loop.
        anchor = now()
        save()
        isSyncing = false
        scheduleNextRefresh()
    }

    private func scheduleNextRefresh() {
        deadlineTask?.cancel()
        guard refreshAction != nil, let deadline = nextAutomaticSync else { return }
        deadlineTask = Task { [weak self] in
            do {
                while deadline > .now {
                    try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
                }
                try Task.checkCancellation()
            } catch { return }
            self?.refresh(.automatic)
        }
    }

    private func save() {
        defaults.set(["interval": interval.rawValue, "anchor": anchor], forKey: Self.storageKey)
    }
}
