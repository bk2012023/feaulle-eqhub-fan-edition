import AppKit
import SwiftUI

private struct ApplySubject: Equatable {
    let productID: Int
    let selection: SoundSelection
    let settings: EQSettings

    var key: String {
        switch selection {
        case .online(let id): "online:" + id
        case .local(let id): "local:" + id.uuidString
        case .personal(let id): "personal:" + id
        }
    }
}

private struct ApplyChoice: Identifiable {
    let id = UUID()
    let title: String
    let subject: ApplySubject
    let connectionID: UInt64
    let offline: OfflinePreset?
    var presetID: String? {
        if case .online(let id) = subject.selection { return id }
        return nil
    }
}

private enum DeletionChoice {
    case draft(SoundDraft)
    case website(PersonalConfiguration, account: String)

    var title: String {
        switch self {
        case .draft: "删除本机调音？"
        case .website: "永久删除官网配置？"
        }
    }

    var message: String {
        switch self {
        case .draft(let draft):
            "将从「我的调音」移除「\(draft.title)」及其作者说明。"
        case .website(let config, _):
            "「\(config.title)」将从当前绯乐账号永久删除。其他设备同步后也会移除该配置，已保存的本机副本会保留。"
        }
    }
}

struct StudioView: View {
    @ObservedObject var library: LibraryStore
    @ObservedObject var hardware: HardwareController
    @ObservedObject var websiteSync: WebsiteSyncSchedule
    @State private var editing: EditSession?
    @State private var confirm: ApplyChoice?
    @State private var afterLogin: ApplyChoice?
    @State private var parameters: EQSettings?
    @State private var loadedFor: SoundSelection?
    @State private var parameterError: String?
    @State private var reloadID = 0
    @State private var notice: String?
    @State private var loadedSyncDate: Date?
    @State private var loadedProduct: Int?
    @State private var feedbackSubject: ApplySubject?
    @State private var writeFeedback: ApplyButtonFeedback = .idle
    @State private var panelSize = CGSize(width: 880, height: 590)
    @State private var deletionChoice: DeletionChoice?
    @State private var websiteDeletionFeedback: String?
    @AppStorage("consoleAppearance") private var appearance: ConsoleAppearance = .dark
    @Environment(\.colorScheme) private var scheme
    @State private var showingGuide = false
    @State private var searchRequest = 0
    @State private var showTools = false
    @State private var showInspector = false
    @State private var accountAfterTools = false
    @State private var lastLibrarySection: LibrarySection = .official

    private var colors: ConsolePalette { ConsolePalette(scheme: scheme) }

    private var currentSettings: EQSettings? {
        if let settings = library.selectedDraft?.settings ?? library.selectedPersonal?.settings { return settings }
        if loadedFor == library.selection, loadedProduct == library.activeProductID, loadedSyncDate == library.syncedAt, let parameters { return parameters }
        return library.cachedPresetSettings
    }
    private var selectedTitle: String {
        library.selectedPreset?.displayTitle ?? library.selectedDraft?.title ?? library.selectedPersonal?.title ?? ""
    }

    private var layout: some View {
        GeometryReader { window in
            VStack(spacing: 0) {
                ConsoleTopBar(selected: currentTab, library: library, onSelect: selectTab,
                              onTools: { showTools = true })
                    .zIndex(1)
                ZStack {
                    workspace(in: window.size)
                        .opacity(showingGuide ? 0 : 1)
                        .disabled(showingGuide)
                        .accessibilityHidden(showingGuide)
                        .allowsHitTesting(!showingGuide)
                    if showingGuide {
                        HubGuideView()
                    }
                }
            }
            .background(colors.page)
        }
        .ignoresSafeArea(.container, edges: .top)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { panelSize = $0 }
    }

    private func workspace(in size: CGSize) -> some View {
        let metrics = LibraryLayout(size: size)
        let eqStatus = AppliedEQStatus(title: deviceEQTitle,
                                       detail: deviceEQStatus + " · " + deviceEQTitle + "，" + deviceEQDetail,
                                       confirmed: hardware.isAppliedInThisSession && hardware.appliedEQ != nil)
        return VStack(spacing: 0) {
            if library.section != .drafts || library.hasMyTunings {
                hero(in: metrics)
            }
            ConsoleGallery(model: library, layout: metrics, eqStatus: eqStatus, searchRequest: searchRequest, onNew: startNew,
                           onLogin: { afterLogin = nil; hardware.signIn() },
                           signedIn: hardware.signedIn, appliedSelection: appliedSelection,
                           isCurrentWrite: hardware.isAppliedInThisSession, onDeleteDraft: { deletionChoice = .draft($0) },
                           onDeletePersonal: requestWebsiteDeletion, websiteDeletionFeedback: websiteDeletionFeedback)
        }
        .frame(maxWidth: .infinity)
    }

    private var libraryContent: some View {
        layout
        .onAppear { websiteSync.start(library: library, hardware: hardware) }
        .task(id: "\(library.activeProductID)|\(String(describing: library.selection))|\(library.syncedAt?.timeIntervalSince1970 ?? 0)|\(reloadID)") {
            await loadParameters()
        }
        .onChange(of: library.selection) { _, _ in library.remember() }
        .onChange(of: hardware.accountSubject) { _, _ in
            if case .website = deletionChoice { deletionChoice = nil }
            websiteDeletionFeedback = nil
        }
        .task(id: websiteDeletionFeedback) {
            guard websiteDeletionFeedback != nil else { return }
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            websiteDeletionFeedback = nil
        }
        .onAppear { if library.section != .drafts { lastLibrarySection = library.section } }
        .onChange(of: library.section) { _, next in
            if next != .drafts { lastLibrarySection = next }
            library.remember()
        }
        .onReceive(NotificationCenter.default.publisher(for: .newSound)) { _ in startNew() }
        .onReceive(NotificationCenter.default.publisher(for: .findSound)) { _ in
            if showingGuide { selectTab(.library) }
            searchRequest += 1
        }
    }

    private var panels: some View {
        libraryContent
        .task(id: writeFeedback) {
            guard case .succeeded = writeFeedback else { return }
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            writeFeedback = .idle
        }
        .sheet(isPresented: $showTools, onDismiss: {
            if accountAfterTools {
                accountAfterTools = false
                hardware.signIn()
            }
        }) {
            ConsoleSettings(appearance: $appearance, deviceName: connectedTitle, connectionDescription: hardware.connectionDescription, signedIn: hardware.signedIn,
                            syncing: websiteSync.isSyncing || library.syncing || library.syncingPersonal || library.checkingModels,
                            status: syncStatus, personalStatus: [personalStatus, library.customOfflineStatus].filter { !$0.isEmpty }.joined(separator: " · "),
                            syncInterval: Binding(get: { websiteSync.interval }, set: websiteSync.setInterval),
                            nextSyncAt: websiteSync.nextAutomaticSync,
                            account: { afterLogin = nil; accountAfterTools = true; showTools = false },
                            refresh: { websiteSync.refresh(.manual) }, detect: hardware.redetect)
                .preferredColorScheme(appearance.scheme)
        }
        .sheet(isPresented: $showInspector) {
            SoundInspector(title: selectedTitle, author: author,
                           summary: library.selectedDraft?.summary ?? library.selectedPersonal?.summary ?? library.selectedPreset?.summary.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                           settings: currentSettings, error: parameterError,
                           webURL: library.selectedPreset?.detailURL, parentSize: panelSize, retry: { reloadID += 1 })
                .preferredColorScheme(appearance.scheme)
        }
        .sheet(item: $editing) { session in
            DraftEditorSheet(session: session, parentSize: panelSize, loadProductCurve: hardware.signedIn ? {
                try await hardware.productResponseCurve(productID: session.productID)
            } : nil) { title, summary, settings in
                try library.saveDraft(id: session.draftID, title: title, settings: settings, productID: session.productID, summary: summary)
                Task { await library.prepareCustomFiles(hardware: hardware) }
                showingGuide = false
            }
            .preferredColorScheme(appearance.scheme)
        }
        .sheet(isPresented: $hardware.showAccount, onDismiss: {
            if let choice = afterLogin {
                if hardware.signedIn { confirm = choice }
                else {
                    feedbackSubject = choice.subject
                    writeFeedback = .failed("请登录绯乐账户后重试。")
                }
            }
            afterLogin = nil
        }) { HardwareAccountView(controller: hardware) }
    }

    var body: some View {
        panels
        .alert(deletionChoice?.title ?? "", isPresented: Binding(get: { deletionChoice != nil }, set: { if !$0 { deletionChoice = nil } }), presenting: deletionChoice) { choice in
            Button("取消", role: .cancel) {}
            switch choice {
            case .draft(let draft):
                Button("删除调音", role: .destructive) {
                    do { try library.deleteDraft(id: draft.id, productID: draft.productID) }
                    catch { notice = error.localizedDescription }
                }
            case .website(let config, let account):
                Button("从官网删除", role: .destructive) {
                    Task { await deleteWebsiteConfiguration(config, account: account) }
                }
            }
        } message: { choice in Text(choice.message) }
        .alert("应用到「\(confirm.flatMap { ProductCatalog.product($0.subject.productID)?.displayName } ?? connectedTitle)」？", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), presenting: confirm) { choice in
            Button("取消", role: .cancel) {}
            Button("确认应用") { Task { await write(choice) } }
        } message: { choice in
            Text("「\(choice.title)」将替换耳机中的当前 EQ。" + (choice.presetID == nil ? "设备启用自动增益时，整体增益将按绯乐的规则调整。" : ""))
        }
        .alert(PhantomApp.displayName, isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(notice ?? "") }
        .preferredColorScheme(appearance.scheme)
    }

    private var author: String {
        if let preset = library.selectedPreset { return preset.author }
        if let draft = library.selectedDraft {
            return "本机保存 · " + draft.updated.formatted(date: .abbreviated, time: .shortened)
        }
        return library.selectedPersonal == nil ? "" : "官网个人配置"
    }

    private var connectedTitle: String {
        hardware.connectedProductID.flatMap { ProductCatalog.product($0)?.displayName } ?? "绯乐耳机"
    }

    private var appliedSelection: SoundSelection? {
        guard let record = hardware.appliedEQ,
              record.productID == library.activeProductID else { return nil }
        let components = record.selectionKey.split(separator: ":", maxSplits: 1)
        guard components.count == 2 else { return nil }
        let value = String(components[1])
        switch components[0] {
        case "online":
            guard let preset = library.presets.first(where: { $0.id == value }),
                  let current = PhantomCatalog.cachedSettings(for: preset),
                  current == record.settings else { return nil }
            return .online(value)
        case "personal":
            guard let item = library.personalConfigurations.first(where: { $0.id == value && $0.productID == record.productID }),
                  item.settings == record.settings else { return nil }
            return .personal(value)
        case "local":
            guard let id = UUID(uuidString: value),
                  let draft = library.drafts.first(where: { $0.id == id }),
                  draft.settings == record.settings else { return nil }
            return .local(id)
        default: return nil
        }
    }

    private func hero(in layout: LibraryLayout) -> some View {
        let hasSelection = !selectedTitle.isEmpty
        let product = library.activeProduct
        let personal = library.selectedPersonal
        let account = library.personalAccount
        let otherDevice = hardware.connectedProductID.map { $0 != library.activeProductID } ?? false
        let noInterface = hardware.connectedProductID != nil && !hardware.canWrite
        let productName = product?.displayName ?? "此型号"
        let subtitle = library.selectedDraft?.summary ?? library.selectedPersonal?.summary ?? library.selectedPreset?.heroCaption ?? ""
        return ConsoleHero(product: product,
                           title: hasSelection ? selectedTitle : productName,
                           author: library.selectedPreset?.isOfficial == true ? "" : author,
                           kind: library.section,
                           caption: subtitle, layout: layout,
                           hasSelection: hasSelection, settings: currentSettings,
                           applyLabel: otherDevice ? "型号不匹配" : (noInterface ? "仅可预览" : "应用到耳机"),
                           applyHint: otherDevice ? "此预设适配" + productName + "，当前连接的是" + connectedTitle : (noInterface ? hardware.connectionDescription : "确认后写入连接的耳机"),
                           applyEnabled: !otherDevice && !noInterface, applyFeedback: buttonFeedback, busy: hardware.busy, editingDraft: library.selectedDraft != nil,
                           websiteDeleteTitle: personal.map { library.deletingPersonalID == $0.id ? "正在删除…" : "删除官网配置…" },
                           websiteDeleteEnabled: library.deletingPersonalID == nil && account != nil && account == hardware.accountSubject,
                           start: requestApply, edit: editSelected, details: { showInspector = true },
                           delete: {
                               if let personal, let account { requestWebsiteDeletion(personal, account: account) }
                               else if let draft = library.selectedDraft { deletionChoice = .draft(draft) }
                           })
            .frame(height: layout.heroHeight)
    }

    private func requestWebsiteDeletion(_ config: PersonalConfiguration, account: String) {
        guard library.deletingPersonalID == nil, library.personalAccount == account,
              hardware.accountSubject == account else { return }
        deletionChoice = .website(config, account: account)
    }

    @MainActor private func deleteWebsiteConfiguration(_ config: PersonalConfiguration, account: String) async {
        websiteDeletionFeedback = nil
        guard hardware.accountSubject == account else { return }
        do {
            try await library.deletePersonalConfiguration(config, account: account) {
                try await hardware.deletePersonalConfiguration(config, account: account)
            }
            if hardware.accountSubject == account { websiteDeletionFeedback = "已从官网删除「\(config.title)」" }
        } catch {
            if hardware.accountSubject == account {
                notice = error.localizedDescription
            } else if hardware.accountSubject == nil {
                notice = "登录已失效，请重新登录并同步，查看官网配置的最新状态。"
            }
        }
    }

    private var syncStatus: String {
        if !library.offlineStatus.isEmpty {
            let last = library.syncedAt.map { " · 上次更新 " + $0.formatted(date: .abbreviated, time: .shortened) } ?? ""
            return library.offlineStatus + last
        }
        if library.syncing { return "正在同步官网预设…" }
        if library.checkingModels { return "正在核对官网型号清单…" }
        if let date = library.syncedAt {
            let prefix = library.libraryError == nil ? "上次同步 " : "同步未完成 · 使用本机资料 "
            return prefix + date.formatted(date: .abbreviated, time: .shortened)
        }
        return library.libraryError == nil ? "已载入内置预设" : "同步未完成 · 已载入内置预设"
    }

    private var personalStatus: String {
        if !hardware.signedIn { return "登录绯乐账号可同步个人配置" }
        if library.syncingPersonal { return "正在读取账号中的配置…" }
        if let error = library.personalError { return "个人配置 · " + error }
        guard let date = library.personalUpdated else { return "个人配置等待读取" }
        let count = library.personalConfigurations.count
        let skipped = library.personalSkipped == 0 ? "" : "，另有 " + String(library.personalSkipped) + " 套暂不支持"
        return "官网个人配置 " + String(count) + " 套" + skipped + " · " + date.formatted(date: .omitted, time: .shortened)
    }

    private var deviceEQTitle: String {
        if hardware.connectedProductID == nil { return "等待耳机连接" }
        return hardware.appliedEQ?.title ?? "待确认"
    }

    private var deviceEQStatus: String {
        hardware.appliedEQ != nil && !hardware.isAppliedInThisSession ? "上次确认的 EQ" : "当前 EQ"
    }

    private var deviceEQDetail: String {
        if let model = hardware.connectedProductID.flatMap(ProductCatalog.product) {
            if hardware.isAppliedInThisSession { return model.displayName + " · 耳机已确认" }
            if hardware.appliedEQ != nil { return model.displayName + " · 上次写入记录" }
            if let previous = hardware.lastLocalWrite { return model.displayName + " · 本机上次写入「" + previous.title + "」" }
            return model.displayName + " · 尚无本机写入记录"
        }
        return hardware.connectionDescription
    }

    private var currentTab: ConsoleTab {
        showingGuide ? .guide : (library.section == .drafts ? .drafts : .library)
    }

    private func selectTab(_ tab: ConsoleTab) {
        if tab == .guide {
            showingGuide = true
            return
        }
        showingGuide = false
        let section: LibrarySection = tab == .drafts ? .drafts : lastLibrarySection
        guard library.section != section else { return }
        library.query = ""
        library.switchSection(section)
    }

    @MainActor private func loadParameters() async {
        let selected = library.selection
        let model = library.activeProductID
        let syncDate = library.syncedAt
        parameters = library.cachedPresetSettings
        loadedFor = selected; loadedProduct = model; loadedSyncDate = syncDate; parameterError = nil
        do {
            if let preset = library.selectedPreset {
                let result = try await PhantomCatalog.settings(for: preset)
                guard !Task.isCancelled, selected == library.selection, model == library.activeProductID, syncDate == library.syncedAt else { return }
                parameters = result
            }
        } catch {
            guard !Task.isCancelled, selected == library.selection, model == library.activeProductID, syncDate == library.syncedAt else { return }
            parameterError = parameters == nil ? error.localizedDescription : "正在显示本机缓存的参数。"
        }
    }
    private func startNew() {
        guard let settings = library.activeProduct?.flatSettings else {
            notice = "官网尚未公开这款耳机的滤波器配置，暂时无法建立平直 EQ。"
            return
        }
        editing = EditSession(productID: library.activeProductID, title: "我的调音", settings: settings)
    }

    private func editSelected() {
        guard let settings = currentSettings else { return }
        let draft = library.selectedDraft
        editing = EditSession(draftID: draft?.id, productID: library.activeProductID,
                              title: draft?.title ?? selectedTitle + " · 副本", settings: settings,
                              summary: draft?.summary ?? library.selectedPersonal?.summary ?? library.selectedPreset?.summary ?? "")
    }

    private var previewSubject: ApplySubject? {
        guard let selection = library.selection, let settings = currentSettings else { return nil }
        return ApplySubject(productID: library.activeProductID, selection: selection, settings: settings)
    }

    private var buttonFeedback: ApplyButtonFeedback {
        guard let feedbackSubject, feedbackSubject == previewSubject else { return .idle }
        switch writeFeedback {
        case .progress:
            return .progress(hardware.writeStage ?? .connection)
        default:
            return writeFeedback
        }
    }

    private func requestApply() {
        guard library.activeProduct?.isHeadphone == true, !hardware.busy, let subject = previewSubject else { return }
        hardware.refreshDevice()
        writeFeedback = .idle
        feedbackSubject = subject
        guard hardware.canWrite, let device = hardware.connectedProductID, let connection = hardware.connectionID else {
            writeFeedback = .failed(hardware.connectionDescription + "。请连接可调音的 USB 耳机后重试。")
            return
        }
        guard device == subject.productID else {
            writeFeedback = .failed("预设与当前连接的耳机型号不同。请先切换耳机型号。")
            return
        }
        let offline = library.currentOffline(settings: subject.settings)
        let target = ApplyChoice(title: selectedTitle, subject: subject, connectionID: connection, offline: offline)
        if offline == nil && !hardware.signedIn { afterLogin = target; hardware.signIn() }
        else { confirm = target }
    }

    @MainActor private func write(_ choice: ApplyChoice) async {
        let subject = choice.subject
        guard !hardware.busy else { return }
        guard previewSubject == subject else {
            notice = "预设参数已更新，请重新确认应用。"
            return
        }
        feedbackSubject = subject
        writeFeedback = .progress(.connection)
        do {
            if let id = choice.presetID {
                if let packet = choice.offline {
                    guard let row = library.selectedPreset, let current = OfflinePreset.read(row, settings: subject.settings),
                          current.frame == packet.frame, current.reportID == packet.reportID else { throw HardwareIssue("预设已更新，请重新确认。") }
                }
                try await hardware.apply(presetID: id, title: choice.title, productID: subject.productID,
                                         connectionID: choice.connectionID, selectionKey: subject.key, snapshot: subject.settings, offline: choice.offline)
            } else {
                if let expected = choice.offline {
                    guard let live = library.currentOffline(settings: subject.settings), live.id == expected.id, live.frame == expected.frame, live.reportID == expected.reportID else { throw HardwareIssue("调音文件已更新，请重新确认。") }
                }
                try await hardware.apply(custom: subject.settings, title: choice.title, productID: subject.productID,
                                         connectionID: choice.connectionID, selectionKey: subject.key, offline: choice.offline)
            }
            writeFeedback = .succeeded(hardware.message)
        } catch { writeFeedback = .failure(error) }
    }
}
