import SwiftUI
import AppKit

final class PhantomDelegate: NSObject, NSApplicationDelegate {
    var openWindow: OpenWindowAction?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !flag else { return true }
        if let minimized = sender.windows.first(where: { $0.canBecomeMain && $0.isMiniaturized }) {
            minimized.deminiaturize(nil)
            minimized.makeKeyAndOrderFront(nil)
            return false
        }
        guard let openWindow else { return true }
        openWindow(id: "studio")
        return false
    }
}

private struct StudioReopenAction: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    let delegate: PhantomDelegate

    func body(content: Content) -> some View {
        content.onAppear { delegate.openWindow = openWindow }
    }
}

@main struct PhantomApp: App {
    static let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Feaulle EQHub (Fan Edition)"

    @NSApplicationDelegateAdaptor(PhantomDelegate.self) private var delegate
    @StateObject private var library = LibraryStore()
    @StateObject private var hardware = HardwareController()
    @StateObject private var websiteSync = WebsiteSyncSchedule()

    var body: some Scene {
        WindowGroup(Self.displayName, id: "studio") {
            StudioView(library: library, hardware: hardware, websiteSync: websiteSync)
                .frame(minWidth: 880, minHeight: 590)
                .environment(\.locale, Locale(identifier: "zh_Hans"))
                .modifier(StudioReopenAction(delegate: delegate))
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1140, height: 730)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建调音…") { NotificationCenter.default.post(name: .newSound, object: nil) }
                    .keyboardShortcut("n")
                    .disabled(library.activeProduct?.decoderEditorURL != nil)
            }
            CommandMenu("资料库") {
                Button("同步预设与个人配置") { NotificationCenter.default.post(name: .syncSounds, object: nil) }.keyboardShortcut("r")
                Button("搜索当前资料库") { NotificationCenter.default.post(name: .findSound, object: nil) }
                    .keyboardShortcut("f")
            }
        }
    }
}

struct ClientVersionLabel: View {
    var body: some View {
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            Text(verbatim: "版本 " + version)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

extension Notification.Name {
    static let syncSounds = Notification.Name("phantom.sync-sounds")
    static let newSound = Notification.Name("phantom.new-sound")
    static let findSound = Notification.Name("phantom.find-sound")
}

enum StudioResource {
    static func url(_ filename: String, _ ext: String) -> URL? {
        Bundle.main.url(forResource: filename, withExtension: ext) ?? Bundle.module.url(forResource: filename, withExtension: ext)
    }
}
