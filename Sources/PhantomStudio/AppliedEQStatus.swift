import SwiftUI

struct AppliedEQStatus: View {
    let title: String
    let detail: String
    let confirmed: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let palette = ConsolePalette(scheme: scheme)
        let green = scheme == .dark ? Color(red: 0.33, green: 0.84, blue: 0.52)
                                    : Color(red: 0.12, green: 0.57, blue: 0.30)
        let glow = confirmed && !reduceTransparency ? green : .clear
        HStack(spacing: 6) {
            Circle()
                .fill(confirmed ? green : palette.subtle)
                .frame(width: 6, height: 6)
                .shadow(color: glow.opacity(0.63), radius: 3)
                .shadow(color: glow.opacity(0.24), radius: 6)
            Text(verbatim: title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.subtle)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .help(detail)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(detail)
        .accessibilityIdentifier("appliedEQStatus")
    }
}
