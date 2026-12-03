import Foundation

/// Window dimensions in points, shared by the library header, preview and card grid.
/// The Electron renderer uses the same curves in logical pixels.
struct LibraryLayout {
    let size: CGSize
    private var extraWidth: CGFloat { max(0, size.width - 1840) }
    var isUltrawide: Bool { extraWidth > 0 }

    var sideInset: CGFloat {
        if isUltrawide { return min(80, 42 + extraWidth * 0.031) }
        return min(42, max(23, size.width * 0.028))
    }

    var heroInset: CGFloat {
        if isUltrawide { return sideInset }
        if size.width >= 1720 { return 96 - (size.width - 1720) * 0.45 }
        return min(96, max(34, 34 + (size.width - 880) * 0.19))
    }

    var minimumCardWidth: CGFloat {
        if isUltrawide { return min(360, 238 + extraWidth * 0.094) }
        return min(238, max(166, 108 + size.width * 0.08))
    }

    var heroHeight: CGFloat {
        let regular = min(312, max(294, size.height * 0.35))
        let wide = min(460, 312 + extraWidth * 0.1, size.height * 0.25)
        let preferred = isUltrawide ? max(regular, wide) : regular
        return min(preferred, max(185, size.height - 396))
    }
}
