import SwiftUI

enum ApplyButtonFeedback: Equatable {
    case idle
    case progress(EQWriteStage)
    case succeeded(String)
    case failed(String)
    case unconfirmed(String)

    static func failure(_ error: Error) -> Self {
        error is UnconfirmedEQWrite ? .unconfirmed(error.localizedDescription) : .failed(error.localizedDescription)
    }

    func title(idle: String) -> String {
        switch self {
        case .idle: return idle
        case .progress(let stage): return stage.rawValue
        case .succeeded: return "已应用到耳机"
        case .failed: return "应用失败 · 重试"
        case .unconfirmed: return "结果待确认"
        }
    }

    var reason: String? {
        switch self {
        case .failed(let text), .unconfirmed(let text): return text
        default: return nil
        }
    }

    func help(idle: String) -> String {
        switch self {
        case .idle: return idle
        case .progress(let stage): return stage.rawValue
        case .succeeded(let detail): return detail
        case .failed(let detail): return detail + " 点按重试。"
        case .unconfirmed(let detail): return detail + " 核对音色后可点按重试。"
        }
    }
}

struct ApplyPresetButton: View {
    let feedback: ApplyButtonFeedback
    let idleTitle: String
    let idleHint: String
    let enabled: Bool
    let busy: Bool
    let action: () -> Void
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var scheme
    private var palette: ConsolePalette { ConsolePalette(scheme: scheme) }

    var body: some View {
        let title = feedback.title(idle: idleTitle)
        let help = feedback.help(idle: idleHint)
        Button(action: action) {
            HStack(spacing: 7) {
                indicator.frame(width: 16).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: title).font(.system(size: 13, weight: .semibold))
                    if let reason = feedback.reason {
                        Text(verbatim: reason).font(.system(size: 10))
                    }
                }.lineLimit(1)
            }
            .foregroundStyle(enabled || busy ? palette.onAccent : palette.text)
            .padding(.horizontal, 12).frame(width: 152, height: 36)
            .contentShape(Capsule())
            .consoleGlass(in: Capsule(), primary: enabled || busy)
            .opacity(enabled || busy ? 1 : 0.55)
        }
        .buttonStyle(ApplyPressStyle())
        .disabled(!enabled || busy)
        .focused($focused)
        .focusEffectDisabled()
        .overlay {
            if focused {
                Capsule().inset(by: -3).strokeBorder(palette.accent, lineWidth: 2).allowsHitTesting(false)
            }
        }
        .accessibilityLabel(title)
        .accessibilityHint(help)
        .help(help)
    }

    @ViewBuilder private var indicator: some View {
        switch feedback {
        case .idle: Image(systemName: "headphones")
        case .progress(let stage):
            // The ring advances on real transaction boundaries. The final segment
            // remains open until the result has been verified and the checkmark appears.
            let stages = EQWriteStage.allCases
            let position = stages.firstIndex(of: stage) ?? 0
            ZStack {
                Circle().stroke(palette.onAccent.opacity(0.20), lineWidth: 1.7)
                Circle().trim(from: 0, to: CGFloat(position + 1) / CGFloat(stages.count + 1))
                    .stroke(palette.onAccent, style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }.frame(width: 13, height: 13)
        case .succeeded: Image(systemName: "checkmark.circle.fill")
        case .failed: Image(systemName: "arrow.clockwise")
        case .unconfirmed: Image(systemName: "questionmark.circle")
        }
    }
}

private struct ApplyPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.78 : 1)
    }
}
