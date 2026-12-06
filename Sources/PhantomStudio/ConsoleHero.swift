import SwiftUI
import AppKit

/// The manufacturer banner is wider than the window. Only its product photograph
/// is used here; all interface titles and controls remain live, accessible text.
private enum ProductPhotography {
    static let noir: NSImage? = {
        guard let source = StudioResource.url("Phantom-Noir", "jpg"),
              let image = NSImage(contentsOf: source),
              let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let left = (Double(bitmap.width) * 0.384).rounded(.down)
        let crop = CGRect(x: left, y: 0, width: CGFloat(bitmap.width) - left, height: CGFloat(bitmap.height))
        return bitmap.cropping(to: crop).map { NSImage(cgImage: $0, size: .zero) }
    }()
    static let pearl = StudioResource.url("Phantom-Pearl", "jpg").flatMap { NSImage(contentsOf: $0) }

    private static let photos = NSCache<NSURL, NSImage>()

    static func image(at url: URL?) -> NSImage? {
        guard let url else { return nil }
        let key = url as NSURL
        if let cached = photos.object(forKey: key) { return cached }
        guard let image = NSImage(contentsOf: url) else { return nil }
        photos.setObject(image, forKey: key)
        return image
    }
}

struct ConsoleHero: View {
    private static let brandMark = StudioResource.url("Feaulle-mark", "svg").flatMap { NSImage(contentsOf: $0) }
    let product: FeaulleProduct?
    let title: String
    let author: String
    let kind: LibrarySection
    let caption: String
    let layout: LibraryLayout
    let hasSelection: Bool
    let settings: EQSettings?
    let applyLabel: String
    let applyHint: String
    let applyEnabled: Bool
    var applyFeedback: ApplyButtonFeedback = .idle
    let busy: Bool
    let editingDraft: Bool
    let websiteDeleteTitle: String?
    let websiteDeleteEnabled: Bool
    let start: () -> Void
    let edit: () -> Void
    let details: () -> Void
    let delete: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceTransparency) private var reducedTransparency
    private var colors: ConsolePalette { ConsolePalette(scheme: scheme) }
    private var dark: Bool { scheme == .dark }
    private var compactHeading: Bool { layout.heroHeight < 268 }

    private func fitted(_ regular: CGFloat, compact: CGFloat) -> CGFloat {
        let fraction = min(1, max(0, (layout.heroHeight - 194) / (294 - 194)))
        return compact + (regular - compact) * fraction
    }

    var body: some View {
        preview(width: layout.size.width)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                GeometryReader { geo in backdrop(width: geo.size.width, height: geo.size.height) }
                    .clipped()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }

    private func preview(width w: CGFloat) -> some View {
        let inset = layout.heroInset
        let minimumWidth: CGFloat = websiteDeleteTitle != nil ? 550 : (editingDraft ? 460 : 428)
        let columnWidth = max(minimumWidth, min(545, w * 0.53 - inset))
        return VStack(alignment: .leading, spacing: 0) {
            if let product {
                brandRow(product)
                if hasSelection {
                    Spacer(minLength: fitted(24, compact: 7))
                }
            }
            if hasSelection || product == nil {
                ViewThatFits(in: .vertical) {
                    heading(titleSize: fitted(min(43, w * 0.039), compact: 25))
                    heading(titleSize: fitted(30, compact: 22))
                    heading(titleSize: fitted(30, compact: 22), titleLines: 1)
                }
            }
            if hasSelection {
                Spacer(minLength: fitted(8, compact: 2))
                    .frame(maxHeight: fitted(16, compact: 5))
                ZStack {
                    if let settings {
                        HeroResponse(settings: settings, ink: colors.accent)
                    }
                }
                .frame(width: min(404, w * 0.38), height: fitted(30, compact: 20))
                .librarySourceDissolve(kind)
                buttonRow.padding(.top, fitted(4, compact: 3))
            }
        }
        .frame(width: columnWidth, alignment: .leading)
        .padding(.vertical, fitted(22, compact: 8))
        .padding(.leading, inset)
        .frame(height: layout.heroHeight, alignment: .leading)
    }

    private func brandRow(_ model: FeaulleProduct) -> some View {
        let markHeight = fitted(36, compact: 23)
        return HStack(alignment: .center, spacing: fitted(14, compact: 10)) {
            if let mark = Self.brandMark {
                Image(nsImage: mark)
                    .renderingMode(.template)
                    .resizable().scaledToFit()
                    .frame(width: markHeight * 198 / 153, height: markHeight)
                    .accessibilityLabel("绯乐")
            }
            Text(verbatim: model.displayName)
                .font(.custom("PingFangSC-Semibold", fixedSize: fitted(26, compact: 18)))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .accessibilityIdentifier("productSignature")
        }
        .foregroundStyle(colors.text)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func heading(titleSize: CGFloat, titleLines: Int = 2) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasSelection {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: kind.rawValue).fixedSize()
                    if compactHeading && !author.isEmpty {
                        Text(verbatim: author).lineLimit(1)
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(colors.subtle)
            }
            Text(verbatim: title)
                .font(.system(size: titleSize, weight: .bold))
                .tracking(-1).foregroundStyle(colors.text)
                .lineLimit(titleLines).truncationMode(.tail).help(title)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 5)
            if !compactHeading && !author.isEmpty {
                Text(verbatim: author)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(colors.subtle)
                    .lineLimit(1).padding(.top, 4)
            }
            if !caption.isEmpty {
                Text(verbatim: caption).font(.system(size: fitted(14, compact: 12))).foregroundStyle(colors.text)
                    .lineLimit(compactHeading ? 1 : 2).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, fitted(6, compact: 3))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .librarySourceDissolve(kind, alignment: .bottomLeading)
    }

    private var actions: some View {
        HStack(spacing: 9) {
            if let url = product?.decoderEditorURL {
                ConsoleActionButton(title: "前往官网调音", symbol: "arrow.up.right.square", primary: true) {
                    openURL(url)
                }
                .help("在浏览器打开官方解码器编辑器")
            } else {
                ApplyPresetButton(feedback: applyFeedback, idleTitle: applyLabel, idleHint: applyHint,
                                  enabled: settings != nil && applyEnabled, busy: busy, action: start)
                ConsoleActionButton(title: editingDraft ? "编辑调音" : "微调副本", symbol: "slider.horizontal.3",
                                    primary: false, action: edit).disabled(settings == nil || busy)
            }
            ConsoleActionButton(title: "曲线与参数", symbol: "waveform.path.ecg",
                                primary: false, action: details)
            if let websiteDeleteTitle {
                ConsoleActionButton(title: websiteDeleteTitle, symbol: "trash", primary: false, action: delete)
                    .disabled(!websiteDeleteEnabled)
                    .help("从绯乐账号删除这套官网配置")
            } else if editingDraft {
                Button(action: delete) {
                    Image(systemName: "trash").frame(width: 36, height: 36).contentShape(Circle()).consoleGlass(in: Circle())
                }.buttonStyle(ConsoleButtonFeedback(shape: Circle()))
                    .accessibilityLabel("删除调音").help("删除这套本机调音")
            }
        }
    }

    @ViewBuilder private var buttonRow: some View {
        if #available(macOS 26, *), !reducedTransparency {
            GlassEffectContainer(spacing: 9) { actions }
        } else { actions }
    }

    @ViewBuilder private func backdrop(width: CGFloat, height: CGFloat) -> some View {
        let phantom = product?.id == 6
        let image = dark
            ? (phantom ? ProductPhotography.noir : ProductPhotography.image(at: product?.darkHeroURL))
            : (phantom ? ProductPhotography.pearl : ProductPhotography.image(at: product?.imageURL))
        let photoHeight = height
        ZStack(alignment: .trailing) {
            colors.page
            if let image {
                if dark {
                    Image(nsImage: image).resizable().scaledToFill()
                        .frame(width: layout.isUltrawide ? min(width * 0.68, height * 3.8) : width * 0.68,
                               height: photoHeight).clipped()
                        .mask(productPhotoMask)
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0),
                                                     .init(color: .black, location: 0.17),
                                                     .init(color: .black, location: 0.76),
                                                     .init(color: .clear, location: 1)],
                                              startPoint: .top, endPoint: .bottom))
                        .padding(.trailing, layout.isUltrawide ? layout.sideInset : 0)
                } else {
                    Image(nsImage: image).resizable().scaledToFit()
                        .frame(width: width * 0.43, height: photoHeight * (phantom ? 1.05 : 0.91))
                        .rotationEffect(.degrees(phantom ? -8 : 0))
                        .frame(width: width * 0.43, height: photoHeight).clipped()
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0),
                                                     .init(color: .black, location: 0.12),
                                                     .init(color: .black, location: 0.83),
                                                     .init(color: .clear, location: 1)],
                                              startPoint: .top, endPoint: .bottom))
                        .padding(.trailing, width * 0.05)
                        .compositingGroup()
                        .blendMode(.multiply)
                }
            }
        }
        .frame(width: width, height: height)
        .compositingGroup()
        .accessibilityHidden(true)
    }

    private var productPhotoMask: LinearGradient {
        var stops: [Gradient.Stop] = [.init(color: .clear, location: 0.16),
                                      .init(color: .black.opacity(0.20), location: 0.34),
                                      .init(color: .black, location: 0.60)]
        if layout.isUltrawide {
            stops += [.init(color: .black, location: 0.84), .init(color: .clear, location: 1)]
        }
        return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
    }
}

private struct HeroResponse: View {
    let settings: EQSettings
    let ink: Color
    var body: some View {
        Canvas { context, size in
            let response = EQResponse(settings)
            let count = 201
            let gains = (0..<count).map { response.decibels(at: 20 * pow(1000, Double($0) / Double(count - 1))) }
            let span = max(6, gains.lazy.filter(\.isFinite).map(abs).max() ?? 6)
            let middle = size.height * 0.52
            var curve = Path()
            for (i, db) in gains.enumerated() {
                let point = CGPoint(x: CGFloat(i) * size.width / CGFloat(count - 1),
                                    y: middle - (db.isFinite ? db : 0) / span * size.height * 0.44)
                if i == 0 { curve.move(to: point) } else { curve.addLine(to: point) }
            }
            var wash = curve
            wash.addLine(to: CGPoint(x: size.width, y: size.height))
            wash.addLine(to: CGPoint(x: 0, y: size.height))
            wash.closeSubpath()
            let gradient = Gradient(colors: [ink.opacity(0.22), ink.opacity(0)])
            context.fill(wash, with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            var zero = Path()
            zero.move(to: CGPoint(x: 0, y: middle))
            zero.addLine(to: CGPoint(x: size.width, y: middle))
            context.stroke(zero, with: .color(ink.opacity(0.20)), style: StrokeStyle(lineWidth: 0.7, dash: [2, 4]))
            context.stroke(curve, with: .color(ink.opacity(0.68)), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
        }
        .mask(LinearGradient(stops: [.init(color: .black.opacity(0.6), location: 0),
                                     .init(color: .black, location: 0.07), .init(color: .black, location: 0.88),
                                     .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
        .accessibilityLabel("选中 EQ 的曲线")
        .accessibilityValue("\(settings.bands.count) 个滤波器，20 赫兹至 20 千赫兹")
    }
}
