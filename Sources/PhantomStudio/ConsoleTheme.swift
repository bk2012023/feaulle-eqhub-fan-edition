import SwiftUI

enum ConsoleAppearance: String, CaseIterable {
    case system, light, dark

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var title: String {
        switch self {
        case .system: "跟随系统"
        case .light: "浅色"
        case .dark: "深色"
        }
    }
}

struct ConsolePalette {
    let page: Color
    let surface: Color
    let control: Color
    let text: Color
    let subtle: Color
    let line: Color
    let accent: Color
    let onAccent: Color
    let curve: Color

    init(scheme: ColorScheme) {
        if scheme == .dark {
            page = Self.rgb(0x0E0E0F)
            surface = Self.rgb(0x1A1A1C)
            control = Self.rgb(0x202023)
            text = .white.opacity(0.92)
            subtle = .white.opacity(0.64)
            line = .white.opacity(0.10)
            accent = Self.rgb(0xFFF0D6)
            onAccent = Self.rgb(0x171512)
            curve = Self.rgb(0xF3D5A2)
        } else {
            page = Self.rgb(0xF7F6F3)
            surface = .white
            control = Self.rgb(0xECEAE6)
            text = Self.rgb(0x201F1D)
            subtle = Self.rgb(0x66625D)
            line = .black.opacity(0.12)
            accent = Self.rgb(0x292723)
            onAccent = Self.rgb(0xFFF6E8)
            curve = Self.rgb(0x805C2B)
        }
    }

    private static func rgb(_ value: UInt32) -> Color {
        Color(.sRGB, red: Double((value >> 16) & 255) / 255,
              green: Double((value >> 8) & 255) / 255,
              blue: Double(value & 255) / 255, opacity: 1)
    }
}

private struct ConsoleGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    let primary: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder func body(content: Content) -> some View {
        let colors = ConsolePalette(scheme: scheme)
        if primary {
            // The primary action stays legible over both product photographs.
            content.background(colors.accent, in: shape)
                .overlay { shape.strokeBorder(colors.line, lineWidth: 1).allowsHitTesting(false) }
        } else if #available(macOS 26.0, *), !reduceTransparency {
            let glass = reduceMotion ? Glass.regular : Glass.regular.interactive()
            content.glassEffect(glass, in: shape)
        } else {
            content.background(colors.control, in: shape)
                .overlay { shape.strokeBorder(colors.line, lineWidth: 1).allowsHitTesting(false) }
        }
    }
}

private struct LibrarySourceDissolve<Content: View>: View {
    let content: Content
    let section: LibrarySection
    let alignment: Alignment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: alignment) {
            content
                // Only the two source layers dissolve. Their controls and rows lay out immediately.
                .transaction { if $0.isSwitchingLibrarySource { $0.animation = nil } }
                .id(section)
                .transition(.opacity)
        }
        .transaction {
            if $0.isSwitchingLibrarySource {
                $0.animation = reduceMotion ? nil : .easeInOut(duration: 0.22)
            }
        }
    }
}

private enum LibrarySourceChange: TransactionKey {
    static let defaultValue = false
}

extension Transaction {
    var isSwitchingLibrarySource: Bool {
        get { self[LibrarySourceChange.self] }
        set { self[LibrarySourceChange.self] = newValue }
    }
}

extension View {
    func librarySourceDissolve(_ section: LibrarySection, alignment: Alignment = .topLeading) -> some View {
        LibrarySourceDissolve(content: self, section: section, alignment: alignment)
    }

    func consoleGlass<S: InsettableShape>(in shape: S, primary: Bool = false) -> some View {
        modifier(ConsoleGlass(shape: shape, primary: primary))
    }
}

struct ConsoleGlassGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder var body: some View {
        if #available(macOS 26.0, *), !reduceTransparency {
            GlassEffectContainer(spacing: 8, content: content)
        } else {
            content()
        }
    }
}

struct ConsoleButtonFeedback<S: InsettableShape>: ButtonStyle {
    let shape: S

    func makeBody(configuration: Configuration) -> some View {
        FeedbackLabel(configuration: configuration, shape: shape)
    }

    private struct FeedbackLabel: View {
        let configuration: ButtonStyleConfiguration
        let shape: S
        @Environment(\.colorScheme) private var scheme
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hovered = false

        var body: some View {
            configuration.label
                .overlay {
                    shape.fill(ConsolePalette(scheme: scheme).text.opacity(enabled && hovered ? 0.07 : 0))
                        .allowsHitTesting(false)
                }
                .opacity(enabled ? (configuration.isPressed ? 0.77 : 1) : 0.5)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
                .onHover { hovered = $0 }
        }
    }
}

struct ConsoleActionButton: View {
    let title: String
    let symbol: String
    let primary: Bool
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var enabled
    @FocusState private var focused: Bool

    var body: some View {
        let colors = ConsolePalette(scheme: scheme)
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol).accessibilityHidden(true)
                Text(title).lineLimit(1)
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(primary && enabled ? colors.onAccent : colors.text)
            .padding(.horizontal, 16)
            .frame(height: 36)
            .contentShape(Capsule())
            .consoleGlass(in: Capsule(), primary: primary && enabled)
        }
        .buttonStyle(ConsoleButtonFeedback(shape: Capsule()))
        .focused($focused)
        .focusEffectDisabled()
        .overlay {
            if focused {
                Capsule().inset(by: -3).strokeBorder(colors.accent, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
    }
}
