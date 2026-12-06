import SwiftUI

struct SoundInspector: View {
    let title: String
    let author: String
    let summary: String
    let settings: EQSettings?
    let error: String?
    let webURL: URL?
    let parentSize: CGSize
    let retry: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var headerHeight: CGFloat = 68
    @State private var bodyHeight: CGFloat?
    private var colors: ConsolePalette { ConsolePalette(scheme: scheme) }
    private var width: CGFloat { max(1, min(784, parentSize.width - 48)) }
    private var maximumBodyHeight: CGFloat { max(1, parentSize.height - 60 - headerHeight) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("曲线与参数").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: title).font(.callout.weight(.semibold)).lineLimit(2)
                        if !author.isEmpty {
                            Text(verbatim: author).font(.caption).foregroundStyle(colors.subtle).lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 4)
                if let webURL { Link("在官网查看", destination: webURL).font(.callout) }
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { headerHeight = $0 }

            Group {
                if let bodyHeight, bodyHeight > maximumBodyHeight {
                    ScrollView(.vertical) { inspectorContent }
                        .scrollBounceBehavior(.basedOnSize)
                } else {
                    inspectorContent
                }
            }
            .frame(height: min(bodyHeight ?? 250, maximumBodyHeight), alignment: .top)
            .clipped()
        }
        .frame(width: width)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(colors.text).background(colors.page)
    }

    private var inspectorContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let settings {
                let curveHeight = CGFloat(max(176, 87 + 19 * settings.bands.count))
                if width >= 680 {
                    HStack(alignment: .top, spacing: 12) {
                        EqualizerCurve(settings: settings).frame(height: curveHeight)
                        SettingsSummary(settings: settings).frame(width: (width - 52) * 0.46)
                    }
                } else {
                    EqualizerCurve(settings: settings).frame(height: 156)
                    SettingsSummary(settings: settings)
                }
            }
            if let error {
                HStack { Text(error).font(.callout); Spacer(); Button("重试", action: retry) }
            } else if settings == nil {
                ProgressView("读取 EQ 参数…").controlSize(.small)
            }
            if !summary.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("作者说明").font(.headline)
                    Text(verbatim: summary).font(.body).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { bodyHeight = $0 }
    }
}

struct ConsoleSettings: View {
    @StateObject private var loginItem = LoginItemSetting()
    @Binding var appearance: ConsoleAppearance
    let deviceName: String
    let connectionDescription: String
    let signedIn: Bool
    let syncing: Bool
    let status: String
    let personalStatus: String
    @Binding var syncInterval: WebsiteSyncInterval
    let nextSyncAt: Date?
    let account: () -> Void
    let refresh: () -> Void
    let detect: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    private var colors: ConsolePalette { ConsolePalette(scheme: scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(PhantomApp.displayName) 设置").font(.title2.bold())
                    ClientVersionLabel()
                }
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("外观").font(.headline)
                Picker("外观", selection: $appearance) {
                    Text("跟随系统").tag(ConsoleAppearance.system)
                    Text("白色").tag(ConsoleAppearance.light)
                    Text("黑色").tag(ConsoleAppearance.dark)
                }.pickerStyle(.segmented).labelsHidden().accessibilityLabel("应用外观")
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Toggle("登录时自动启动", isOn: Binding(get: { loginItem.status == .enabled }, set: loginItem.setEnabled))
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("launchAtLogin")
                    .help("登录这台 Mac 时打开 \(PhantomApp.displayName)")
                if loginItem.status == .requiresApproval {
                    HStack(spacing: 8) {
                        Text("请在系统设置中允许 \(PhantomApp.displayName) 登录时启动。")
                        Button("打开登录项设置", action: loginItem.openSystemSettings)
                            .buttonStyle(.link)
                    }
                    .font(.caption).padding(.leading, 19)
                }
                if let message = loginItem.errorMessage {
                    Text("更新登录项失败：\(message)")
                        .font(.caption).foregroundStyle(colors.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 19)
                }
            }
            Divider()
            settingRow("headphones", title: deviceName, detail: connectionDescription,
                       button: "重新检测", action: detect)
            settingRow("person.crop.circle", title: "绯乐账户", detail: signedIn ? "已登录" : "尚未登录",
                       button: signedIn ? "查看账户" : "登录", action: account)
            VStack(alignment: .leading, spacing: 12) {
                settingRow("square.stack", title: "官网同步", detail: status + "\n" + personalStatus,
                           button: syncing ? "正在同步…" : "立即同步", action: refresh, disabled: syncing)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 14) {
                        Text("自动同步").font(.callout)
                        Picker("自动同步间隔", selection: $syncInterval) {
                            ForEach(WebsiteSyncInterval.allCases) { interval in
                                Text(interval.title).tag(interval)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .accessibilityLabel("自动同步间隔")
                    }
                    Text(scheduleDescription)
                        .font(.caption).foregroundStyle(colors.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 34)
            }
        }.padding(24).frame(width: 476).foregroundStyle(colors.text).background(colors.page)
            .onAppear { loginItem.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                loginItem.refresh()
            }
    }

    private var scheduleDescription: String {
        if syncInterval == .off { return "启用后，应用会在运行期间定期同步。" }
        guard let nextSyncAt, nextSyncAt > .now else { return "应用运行期间会自动同步。" }
        let next = nextSyncAt.formatted(.dateTime.month().day().hour().minute())
        return "应用运行期间，下次同步预计在 \(next)。"
    }

    private func settingRow(_ symbol: String, title: String, detail: String, button: String, action: @escaping () -> Void, disabled: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 17)).frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(colors.subtle).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(button, action: action).disabled(disabled)
        }
    }
}
