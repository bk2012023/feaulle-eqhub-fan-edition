import AppKit
import SwiftUI

enum ConsoleTab: Int, CaseIterable {
    case library, drafts, guide
}

struct ConsoleTopBar: View {
    static let height: CGFloat = 64
    let selected: ConsoleTab
    @ObservedObject var library: LibraryStore
    let onSelect: (ConsoleTab) -> Void
    let onTools: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var focused: Item?
    @State private var dragPosition: CGFloat?
    @GestureState private var tracking = false

    private enum Item: Hashable { case tab(ConsoleTab), tools }
    private let segmentWidth: CGFloat = 120
    private let segmentHeight: CGFloat = 34
    private let inset: CGFloat = 3
    private var colors: ConsolePalette { ConsolePalette(scheme: scheme) }
    private var restingPosition: CGFloat { CGFloat(selected.rawValue) * segmentWidth }
    private var lastPosition: CGFloat { CGFloat(ConsoleTab.allCases.count - 1) * segmentWidth }
    private var highlightedTab: ConsoleTab { nearestTab(to: dragPosition ?? restingPosition) }
    private var settle: Animation? { reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.16) }

    var body: some View {
        ZStack(alignment: .trailing) {
            selector.frame(maxWidth: .infinity, maxHeight: .infinity)
            ConsoleGlassGroup {
                HStack(spacing: 8) {
                    modelMenu
                    tool("设置", symbol: "gearshape", item: .tools, action: onTools)
                        .keyboardShortcut(",", modifiers: .command)
                        .help("设置（⌘,）")
                }
            }
            .padding(.trailing, 24)
        }
        .frame(height: Self.height)
        .background { TitlebarDragArea().accessibilityHidden(true) }
    }

    private var modelMenu: some View {
        let current = library.activeProduct?.displayName ?? "选择型号"
        return Menu {
            Picker("浏览设备型号", selection: Binding<Int?>(
                get: { library.followsConnectedProduct ? nil : library.activeProductID },
                set: { id in
                    if let id { library.selectProduct(id) }
                    else { library.followConnectedProduct() }
                }
            )) {
                Text("跟随连接的耳机").tag(Optional<Int>.none)
                Divider()
                ForEach(library.browsableProducts) { product in
                    Text(verbatim: product.isHeadphone ? product.displayName : product.displayName + " · 解码器")
                        .tag(Optional(product.id))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Image(systemName: "headphones")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(colors.text)
                .frame(width: 36, height: 36)
                .contentShape(Circle())
                .consoleGlass(in: Circle())
                .accessibilityLabel("设备型号")
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("设备型号")
        .accessibilityValue((library.followsConnectedProduct ? "跟随连接，" : "") + current)
        .help("设备型号 · " + current)
    }

    private var selector: some View {
        ZStack(alignment: .leading) {
            sliderLens
                .frame(width: segmentWidth, height: segmentHeight)
                .scaleEffect(x: dragPosition != nil && !reduceMotion ? 1.025 : 1, y: 1)
                .offset(x: dragPosition ?? restingPosition)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            HStack(spacing: 0) {
                tab(.library, title: "预设库", symbol: "square.grid.2x2")
                    .keyboardShortcut("1", modifiers: .command)
                tab(.drafts, title: "我的调音", symbol: "slider.horizontal.3")
                    .keyboardShortcut("2", modifiers: .command)
                tab(.guide, title: "软件说明", symbol: "book")
                    .keyboardShortcut("3", modifiers: .command)
            }
        }
        .padding(inset)
        .background {
            if reduceTransparency {
                Capsule().fill(colors.control)
            } else {
                Capsule().fill(.thinMaterial)
            }
        }
        .overlay { Capsule().strokeBorder(colors.line, lineWidth: 0.7).allowsHitTesting(false) }
        .overlay {
            // Pointer input can start anywhere on the track. The buttons remain the
            // native targets for VoiceOver, keyboard shortcuts and keyboard focus.
            Capsule().fill(.clear).contentShape(Capsule())
                .gesture(slide)
                .accessibilityHidden(true)
        }
        .animation(settle, value: selected)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("主导航")
        .onChange(of: tracking) { _, active in
            if !active, dragPosition != nil { withAnimation(settle) { dragPosition = nil } }
        }
        .onDisappear { dragPosition = nil }
    }

    @ViewBuilder private var sliderLens: some View {
        if #available(macOS 26.0, *), !reduceTransparency {
            let tint = scheme == .dark ? Color.white.opacity(0.20) : Color.white.opacity(0.50)
            let glass = reduceMotion ? Glass.regular.tint(tint) : Glass.regular.tint(tint).interactive()
            Capsule().fill(.clear).glassEffect(glass, in: Capsule())
        } else {
            Capsule().fill(scheme == .dark ? Color(white: 0.29) : .white)
                .overlay { Capsule().strokeBorder(colors.line, lineWidth: 0.7) }
                .shadow(color: .black.opacity(0.13), radius: 2, y: 1)
        }
    }

    private func nearestTab(to position: CGFloat) -> ConsoleTab {
        let bounded = min(lastPosition, max(0, position))
        let index = Int((bounded / segmentWidth).rounded())
        return ConsoleTab.allCases[index]
    }

    private func tabAtPointer(_ x: CGFloat) -> ConsoleTab {
        nearestTab(to: x - inset - segmentWidth / 2)
    }

    private func trackedPosition(for event: DragGesture.Value) -> CGFloat {
        let start = CGFloat(tabAtPointer(event.startLocation.x).rawValue) * segmentWidth
        return min(lastPosition, max(0, start + event.translation.width))
    }

    private var slide: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($tracking) { _, active, _ in active = true }
            .onChanged { event in
                guard abs(event.translation.width) >= 3 else { return }
                dragPosition = trackedPosition(for: event)
            }
            .onEnded { event in
                let cancelled = event.location.y < -18 || event.location.y > segmentHeight + 2 * inset + 18
                let isTap = abs(event.translation.width) < 3
                let remaining = (event.predictedEndTranslation.width - event.translation.width) * 0.35
                let momentum = min(segmentWidth * 0.2, max(-segmentWidth * 0.2, remaining))
                let destination = isTap ? tabAtPointer(event.location.x)
                    : nearestTab(to: trackedPosition(for: event) + momentum)
                withAnimation(settle) {
                    dragPosition = nil
                    if !cancelled, destination != selected {
                        onSelect(destination)
                    }
                }
            }
    }

    private func tab(_ tab: ConsoleTab, title: String, symbol: String) -> some View {
        let highlighted = tab == highlightedTab
        return Button { onSelect(tab) } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).accessibilityHidden(true)
                Text(title).lineLimit(1).fixedSize()
            }
            .font(.system(size: 13, weight: highlighted ? .semibold : .medium))
            .foregroundStyle(highlighted ? colors.text : colors.subtle)
            .frame(width: segmentWidth, height: segmentHeight)
            .contentShape(Capsule())
        }
        .buttonStyle(ConsoleButtonFeedback(shape: Capsule()))
        .focused($focused, equals: .tab(tab))
        .focusEffectDisabled()
        .overlay {
            if focused == .tab(tab) {
                Capsule().inset(by: 2).strokeBorder(colors.accent, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityAddTraits(selected == tab ? .isSelected : [])
        .onMoveCommand { direction in
            let adjacent: ConsoleTab?
            switch direction {
            case .left: adjacent = ConsoleTab(rawValue: tab.rawValue - 1)
            case .right: adjacent = ConsoleTab(rawValue: tab.rawValue + 1)
            default: return
            }
            guard let adjacent else { return }
            focused = .tab(adjacent)
            onSelect(adjacent)
        }
    }

    private func tool(_ title: String, symbol: String, item: Item, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(colors.text)
                .frame(width: 36, height: 36)
                .contentShape(Circle())
                .consoleGlass(in: Circle())
        }
        .buttonStyle(ConsoleButtonFeedback(shape: Circle()))
        .focused($focused, equals: item)
        .focusEffectDisabled()
        .overlay {
            if focused == item {
                Circle().inset(by: -3).strokeBorder(colors.accent, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel(title)
    }
}

private struct TitlebarDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { false }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2 {
                switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick")?.lowercased() {
                case "minimize": window.miniaturize(nil)
                case "none", "do nothing", "nothing": break
                default: window.zoom(nil)
                }
            } else {
                window.performDrag(with: event)
            }
        }
    }

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}
}
