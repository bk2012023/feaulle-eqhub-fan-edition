import AppKit
import SwiftUI

/// A plain NSTextView directly in the sheet's scroll content. TextKit measures
/// the same wrapped line fragments that the user edits, including the trailing
/// empty paragraph after Return.
struct GrowingNotesField: NSViewRepresentable {
    @Binding var text: String
    @Environment(\.colorScheme) private var scheme

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSTextView {
        let view = NSTextView(frame: .zero)
        view.isRichText = false
        view.importsGraphics = false
        view.isEditable = true
        view.isSelectable = true
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = .systemFont(ofSize: NSFont.systemFontSize)
        view.textContainerInset = NSSize(width: 10, height: 8)
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = false
        view.string = text
        view.delegate = context.coordinator
        view.setAccessibilityLabel("作者说明")
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        context.coordinator.text = $text
        view.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        view.textColor = .labelColor
        if view.string != text, !view.hasMarkedText() { view.string = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0,
              let container = nsView.textContainer, let layout = nsView.layoutManager else { return nil }
        let inset = nsView.textContainerInset
        container.containerSize = NSSize(width: max(1, width - 2 * inset.width),
                                         height: CGFloat.greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        let usedHeight = max(layout.usedRect(for: container).maxY, layout.extraLineFragmentRect.maxY)
        return CGSize(width: width, height: max(48, ceil(usedHeight) + 2 * inset.height))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
            view.invalidateIntrinsicContentSize()
        }
    }
}
