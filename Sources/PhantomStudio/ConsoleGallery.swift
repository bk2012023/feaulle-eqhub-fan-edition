import AppKit
import SwiftUI

struct ConsoleGallery: View {
    @ObservedObject var model: LibraryStore
    let layout: LibraryLayout
    let eqStatus: AppliedEQStatus
    let searchRequest: Int
    let onNew: () -> Void
    let onLogin: () -> Void
    let signedIn: Bool
    var appliedSelection: SoundSelection? = nil
    let isCurrentWrite: Bool
    let onDeleteDraft: (SoundDraft) -> Void
    let onDeletePersonal: (PersonalConfiguration, String) -> Void
    let websiteDeletionFeedback: String?

    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    @FocusState private var searchFocused: Bool
    @FocusState private var focusedCard: SoundSelection?
    @State private var columnCount = 1
    @StateObject private var favorites = FavoritesStore()
    @State private var onlyFavorites = false
    private var shortWindow: Bool { layout.size.height <= 620 }
    private let columnSpacing: CGFloat = 16
    private var palette: ConsolePalette { ConsolePalette(scheme: scheme) }
    private var isDrafts: Bool { model.section == .drafts }
    private var filteringFavorites: Bool { onlyFavorites && !isDrafts }
    private var activeModelName: String {
        ProductCatalog.product(model.activeProductID)?.displayName ?? "型号 \(model.activeProductID)"
    }
    private var items: [GalleryItem] {
        switch model.section {
        case .official, .community: return model.visiblePresets.map(GalleryItem.preset)
        case .drafts: return model.visibleDrafts.map(GalleryItem.draft) + model.visiblePersonal.map(GalleryItem.personal)
        }
    }

    private var sourceDescription: String {
        switch model.section {
        case .official:
            if model.activeProduct?.decoderEditorURL != nil { return "绯乐发布的解码器 EQ，可查看每套预设的曲线和滤波器参数。" }
            return "绯乐署名发布的独立 EQ 作品，可查看每套预设的曲线和调音说明，也可复制后微调。"
        case .community: return "绯乐用户分享的 EQ，可按设备型号查找作品，查看作者的调音说明。"
        case .drafts:
            if let id = model.deletingPersonalID, let config = model.personalConfigurations.first(where: { $0.id == id }) {
                return "正在从官网删除「\(config.title)」…"
            }
            if let websiteDeletionFeedback { return websiteDeletionFeedback }
            if model.activeProduct?.decoderEditorURL != nil { return "解码器的个人调音在官方解码器编辑器中管理。" }
            return signedIn ? "本机调音与绯乐账号中为此型号保存的配置。" : "本机保存的调音。登录后可同步官网的个人配置。"
        }
    }

    var body: some View {
        let all = items
        let current = filteringFavorites ? all.filter { favorites.contains($0.id, productID: model.activeProductID) } : all
        VStack(alignment: .leading, spacing: 0) {
            header(count: current.count)
                .padding(.horizontal, layout.sideInset)
                .padding(.top, shortWindow ? 7 : 16)
                .padding(.bottom, shortWindow ? 5 : 10)

            ScrollView {
                results(current, hasUnfilteredItems: !all.isEmpty)
                    .librarySourceDissolve(model.section)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(.horizontal, layout.sideInset)
                    .padding(.top, 4)
                    .padding(.bottom, 26)
            }
        }
    }

    private func header(count: Int) -> some View {
        VStack(alignment: .leading, spacing: shortWindow ? 6 : 14) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(isDrafts ? "我的调音" : "EQ list")
                    .font(.system(size: 23, weight: .bold))
                    .foregroundStyle(palette.text)
                    .accessibilityAddTraits(.isHeader)
                    .fixedSize()
                eqStatus
                Spacer(minLength: 4)
                if isDrafts && model.hasMyTunings && model.activeProduct?.flatSettings != nil {
                    Button(action: onNew) {
                        Label("新建调音", systemImage: "plus")
                    }
                    .buttonStyle(GalleryToolStyle(palette: palette))
                    .fixedSize()
                } else if !isDrafts {
                    Picker("预设来源", selection: Binding(get: { model.section }, set: switchSource)) {
                        ForEach([LibrarySection.official, .community]) { source in
                            Text(source.rawValue).tag(source)
                        }
                    }
                    .labelsHidden().pickerStyle(.segmented).fixedSize()
                }
            }
            HStack(spacing: 10) {
                Text(sourceDescription).font(.callout).foregroundStyle(palette.subtle)
                    .lineLimit(isDrafts ? 1 : 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .librarySourceDissolve(model.section)
                Spacer(minLength: 4)
                if isDrafts && !signedIn && model.activeProduct?.decoderEditorURL == nil {
                    Button("登录绯乐", action: onLogin).buttonStyle(GalleryToolStyle(palette: palette))
                }
                miniSearch
                if !isDrafts {
                    Button {
                        onlyFavorites.toggle()
                    } label: {
                        Label("只看收藏", systemImage: filteringFavorites ? "star.fill" : "star")
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 9).frame(height: 25)
                            .foregroundStyle(filteringFavorites ? palette.onAccent : palette.subtle)
                            .background(filteringFavorites ? palette.accent : palette.control, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .accessibilityLabel("只看收藏")
                    .accessibilityValue(filteringFavorites ? "已开启" : "已关闭")
                    .help("只显示当前型号和分类中的收藏")
                }
                Text("\(count) 项")
                    .font(.caption.monospacedDigit()).foregroundStyle(palette.subtle)
                    .frame(minWidth: 34, alignment: .trailing)
                    .fixedSize()
            }
        }
    }

    private var miniSearch: some View {
        HStack(spacing: 5) {
            Button { searchFocused = true } label: {
                Image(systemName: "magnifyingglass")
                    .frame(width: 16, height: 23)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)

            TextField("搜索 EQ", text: $model.query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .accessibilityLabel("搜索" + model.section.rawValue)
                .accessibilityIdentifier("miniEQSearch")
                .onSubmit { searchFocused = false }
                .onExitCommand { searchFocused = false }
            if !model.query.isEmpty {
                Button { model.query = ""; searchFocused = true } label: {
                    Image(systemName: "xmark.circle.fill")
                        .frame(width: 16, height: 23)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(palette.subtle)
        .padding(.horizontal, 8)
        .frame(width: 138, height: 25)
        .background(palette.control, in: Capsule())
        .overlay {
            Capsule().strokeBorder(searchFocused ? palette.accent : palette.line, lineWidth: searchFocused ? 1.25 : 0.7)
                .allowsHitTesting(false)
        }
        .background {
            if searchFocused {
                SearchClickBoundary { searchFocused = false }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .help("搜索" + model.section.rawValue + "（⌘F）")
        .onChange(of: searchRequest) { searchFocused = true }
    }

    private func switchSource(_ next: LibrarySection) {
        guard next != model.section else { return }
        withTransaction(\.isSwitchingLibrarySource, true) {
            model.switchSection(next)
        }
    }

    @ViewBuilder private func results(_ current: [GalleryItem], hasUnfilteredItems: Bool) -> some View {
        if current.isEmpty && filteringFavorites && hasUnfilteredItems {
            notice(model.query.isEmpty ? "当前分类还没有收藏" : "没有匹配的收藏", symbol: "star",
                   detail: "点击预设卡片右上角的星标即可收藏。", actionTitle: "显示全部预设") {
                onlyFavorites = false
            }
        } else if current.isEmpty {
            emptyState
        } else {
            let minimumCardWidth = layout.minimumCardWidth
            LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumCardWidth), spacing: columnSpacing, alignment: .topLeading)],
                      alignment: .leading, spacing: 22) {
                ForEach(current) { item in card(item, in: current) }
            }
            .onGeometryChange(for: Int.self) { geometry in
                max(1, Int((geometry.size.width + columnSpacing) / (minimumCardWidth + columnSpacing)))
            } action: { columnCount = $0 }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if !model.query.isEmpty {
            notice("没有匹配的调音", symbol: "magnifyingglass", detail: "试试其他名称或关键词。", actionTitle: "清除搜索") { model.query = "" }
        } else if model.section == .drafts {
            if let url = model.activeProduct?.decoderEditorURL {
                notice("解码器调音", symbol: "slider.horizontal.3", detail: "在官网连接「\(activeModelName)」即可调节 EQ。",
                       actionTitle: "前往官网调音") { openURL(url) }
            } else if model.activeProduct?.flatSettings != nil {
                notice("此型号还没有调音", symbol: "slider.horizontal.3", detail: "新建平直 EQ，或从喜欢的预设创建副本。", actionTitle: "新建调音", action: onNew)
            } else {
                notice("这款耳机暂无调音", symbol: "slider.horizontal.3", detail: "官网尚未公开「\(activeModelName)」的 EQ 频段参数，目前无法新建调音。")
            }
        } else if model.syncing {
            HStack(spacing: 12) {
                ProgressView().controlSize(.small)
                Text("正在读取「\(activeModelName)」的预设…")
            }.foregroundStyle(palette.subtle).padding(.vertical, 20)
        } else {
            let kind = model.section == .official ? "官方预设" : "社区作品"
            notice("官网暂未发布「\(activeModelName)」的\(kind)", symbol: "music.note.list", detail: "可切换设备型号，浏览其他调音。")
        }
    }

    private func notice(_ title: String, symbol: String, detail: String, actionTitle: String? = nil, action: (() -> Void)? = nil) -> some View {
        HStack(spacing: 16) {
            Image(systemName: symbol).font(.system(size: 23)).foregroundStyle(palette.subtle)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline).foregroundStyle(palette.text)
                Text(detail).font(.callout).foregroundStyle(palette.subtle).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(GalleryToolStyle(palette: palette))
            }
        }.padding(20).background(palette.surface, in: RoundedRectangle(cornerRadius: 12))
    }

    private func card(_ item: GalleryItem, in items: [GalleryItem]) -> some View {
        let account = model.personalAccount
        return GalleryCard(item: item, selected: model.selection == item.id, hasWriteRecord: appliedSelection == item.id,
                    isCurrentWrite: isCurrentWrite, focusedCard: $focusedCard,
                    syncDate: isDrafts ? model.personalUpdated : model.syncedAt, palette: palette,
                    favorite: isDrafts ? nil : favorites.contains(item.id, productID: model.activeProductID),
                    toggleFavorite: { favorites.toggle(item.id, productID: model.activeProductID) }) {
            searchFocused = false
            model.selection = item.id
        }
        .contextMenu {
            if case let .draft(draft) = item {
                Button("删除调音…", systemImage: "trash", role: .destructive) { onDeleteDraft(draft) }
            } else if case let .personal(config) = item, let account {
                Button("删除官网配置…", systemImage: "trash", role: .destructive) { onDeletePersonal(config, account) }
                    .disabled(!signedIn || model.deletingPersonalID != nil)
            }
        }
        .onKeyPress(.leftArrow) { move(from: item, by: -1, in: items) }
        .onKeyPress(.rightArrow) { move(from: item, by: 1, in: items) }
        .onKeyPress(.upArrow) { move(from: item, by: -columnCount, in: items) }
        .onKeyPress(.downArrow) { move(from: item, by: columnCount, in: items) }
        .id(item.id)
    }

    private func move(from item: GalleryItem, by delta: Int, in items: [GalleryItem]) -> KeyPress.Result {
        guard let index = items.firstIndex(where: { $0.id == item.id }), items.indices.contains(index + delta) else { return .ignored }
        let next = items[index + delta].id
        model.selection = next
        focusedCard = next
        return .handled
    }
}

// Native buttons and unused panel space need not take first responder on mouse-down.
private struct SearchClickBoundary: NSViewRepresentable {
    let endEditing: () -> Void

    final class Coordinator {
        var monitor: Any?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let boundary = NSView()
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak boundary] event in
            if let boundary, let window = boundary.window, event.window === window,
               !boundary.bounds.contains(boundary.convert(event.locationInWindow, from: nil)) {
                endEditing()
            }
            return event
        }
        return boundary
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
    }
}

private struct GalleryToolStyle: ButtonStyle {
    let palette: ConsolePalette
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(palette.text)
            .padding(.horizontal, 13)
            .frame(minHeight: 30)
            .background(palette.control, in: Capsule())
            .overlay { Capsule().strokeBorder(palette.line) }
            .opacity(enabled ? (configuration.isPressed ? 0.65 : 1) : 0.38)
            .contentShape(Capsule())
    }
}

private enum GalleryItem: Identifiable {
    case preset(CatalogPreset)
    case draft(SoundDraft)
    case personal(PersonalConfiguration)

    var id: SoundSelection {
        switch self {
        case .preset(let value): return .online(value.id)
        case .draft(let value): return .local(value.id)
        case .personal(let value): return .personal(value.id)
        }
    }
    var title: String {
        switch self {
        case .preset(let value): return value.displayTitle
        case .draft(let value): return value.title
        case .personal(let value): return value.title
        }
    }
    var subtitle: String? {
        switch self {
        case .preset(let value):
            let author = value.author.trimmingCharacters(in: .whitespacesAndNewlines)
            return author.isEmpty ? nil : author
        case .draft(let value):
            return productName(value.productID) + " · " + value.updated.formatted(date: .abbreviated, time: .shortened)
        case .personal(let value):
            return productName(value.productID) + " · 官网个人配置"
        }
    }
    var communityPreset: CatalogPreset? {
        guard case .preset(let work) = self, !work.isOfficial else { return nil }
        return work
    }
    private func productName(_ productID: Int) -> String {
        ProductCatalog.product(productID)?.displayName ?? "型号 \(productID)"
    }
    var symbol: String {
        switch self {
        case .preset(let value): return value.gameTags.isEmpty ? value.rowSymbol : "gamecontroller"
        case .draft: return "slider.horizontal.3"
        case .personal: return "icloud"
        }
    }
    var gameTags: [CatalogGameTag] {
        if case let .preset(value) = self { return value.gameTags }
        return []
    }
    var category: String? {
        switch self {
        case .draft: return "本机调音"
        case .personal: return "官网配置"
        case .preset(let value):
            let games = Set(value.gameTags.map(\.name))
            return value.tags.first(where: {
                !games.contains($0) && !$0.contains("Music") && !$0.contains("音乐") && !$0.contains("Hi-Res") && !$0.contains("视频")
            }) ?? (games.isEmpty ? (value.isOfficial ? "官方精调" : "社区作品") : nil)
        }
    }

    var hue: Double {
        if symbol == "gamecontroller" { return 0.70 }
        if title.contains("默认") { return 0.58 }
        if title.contains("民谣") || title.contains("古典") { return 0.45 }
        if title.contains("摇滚") || title.contains("低频") { return 0.075 }
        if title.contains("女声") { return 0.95 }
        if title.contains("男声") { return 0.56 }
        return 0.61
    }

    var motionVariation: Double {
        let seed = title.utf8.reduce(UInt32(5381)) { ($0 &* 33) ^ UInt32($1) }
        return Double(seed % 256) / 255
    }

    func cachedSettings() -> EQSettings? {
        switch self {
        case .preset(let value): return PhantomCatalog.cachedSettings(for: value)
        case .draft(let value): return value.settings
        case .personal(let value): return value.settings
        }
    }
    var curveRevision: String {
        switch self {
        case .preset(let work):
            return "preset/\(work.productID)/\(work.id)/\(work.updatedAt ?? "")/\(work.isPaid)"
        case .draft(let draft):
            return "draft/\(draft.productID)/\(draft.id)/\(draft.updated.timeIntervalSinceReferenceDate)"
        case .personal(let configuration):
            return "personal/\(configuration.productID)/\(configuration.id)"
        }
    }

    func responseSamples() -> [Double] {
        guard !Task.isCancelled, let settings = cachedSettings(), !Task.isCancelled else { return [] }
        let response = EQResponse(settings)
        return (0...144).map { response.decibels(at: 20 * pow(1000, Double($0) / 144)) }
    }
}

private final class GalleryCurvePreview {
    static let cache: NSCache<NSString, GalleryCurvePreview> = {
        let cache = NSCache<NSString, GalleryCurvePreview>()
        cache.countLimit = 384
        return cache
    }()

    let key: String
    let samples: [Double]

    init(key: String, samples: [Double]) {
        self.key = key
        self.samples = samples
    }
}

private struct GalleryCard: View {
    let item: GalleryItem
    let selected: Bool
    let hasWriteRecord: Bool
    let isCurrentWrite: Bool
    let focusedCard: FocusState<SoundSelection?>.Binding
    let syncDate: Date?
    let palette: ConsolePalette
    let favorite: Bool?
    let toggleFavorite: () -> Void
    let action: () -> Void
    @State private var preview: GalleryCurvePreview?
    @State private var hovered = false
    @Environment(\.colorScheme) private var scheme
    private var cover: RoundedRectangle { RoundedRectangle(cornerRadius: 10, style: .continuous) }
    private var writeDescription: String? {
        guard hasWriteRecord else { return nil }
        return isCurrentWrite ? "已应用到设备" : "此设备上次写入，当前设置待确认"
    }
    private var gameDescription: String? {
        let names = item.gameTags.map(\.name)
        return names.isEmpty ? nil : "适配游戏：" + names.joined(separator: "、")
    }
    private var statsDescription: String? {
        guard let work = item.communityPreset else { return nil }
        let parts = [work.downloads.map { "下载 \($0) 次" }, work.updatedAt.map { "官网更新时间 " + $0 }]
            .compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "，")
    }

    private var byline: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: item.subtitle ?? "")
                .font(.system(size: 11))
                .lineLimit(1, reservesSpace: true)
            if let work = item.communityPreset, work.downloads != nil || work.updatedAt != nil {
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    if let downloads = work.downloads {
                        stat("arrow.down.to.line", downloads.formatted(.number
                            .notation(.compactName).locale(Locale(identifier: "zh_CN"))))
                    }
                    if let timestamp = work.updatedAt,
                       let day = timestamp.split(whereSeparator: { $0 == " " || $0 == "T" }).first {
                        stat("clock", day.replacingOccurrences(of: "-", with: "."))
                    }
                }
                .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(palette.subtle)
    }

    private func stat(_ symbol: String, _ value: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
            Text(verbatim: value).monospacedDigit()
        }
        .font(.system(size: 10))
    }

    var body: some View {
        let key = "\(item.curveRevision)|\(syncDate?.timeIntervalSinceReferenceDate ?? 0)"
        let cached = preview?.key == key ? preview : GalleryCurvePreview.cache.object(forKey: key as NSString)
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                ZStack(alignment: .bottomTrailing) {
                    MiniatureResponse(values: cached?.samples, hue: item.hue, symbol: item.symbol,
                                      dark: scheme == .dark, motionVariation: item.motionVariation)
                    if hasWriteRecord {
                        Label(isCurrentWrite ? "已应用" : "上次写入",
                              systemImage: isCurrentWrite ? "checkmark.circle.fill" : "clock")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(isCurrentWrite ? palette.onAccent : palette.subtle)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(isCurrentWrite ? palette.accent : palette.surface, in: Capsule())
                            .padding(8)
                    }
                }
                .aspectRatio(1.9, contentMode: .fit)
                .clipShape(cover)
                .overlay { cover.fill(.white.opacity(hovered ? 0.055 : 0)).allowsHitTesting(false) }
                .overlay { cover.strokeBorder(selected ? palette.accent : palette.line, lineWidth: selected ? 2 : 1) }
                .overlay {
                    if focusedCard.wrappedValue == item.id { cover.inset(by: -2.5).strokeBorder(palette.accent, lineWidth: 1.5) }
                }
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if selected {
                        Image(systemName: "eye.fill").font(.caption)
                            .foregroundStyle(palette.subtle).accessibilityHidden(true)
                    }
                    Text(verbatim: item.title)
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(palette.text)
                        .lineLimit(2, reservesSpace: true).truncationMode(.tail)
                }.frame(maxWidth: .infinity, alignment: .leading)
                byline
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused(focusedCard, equals: item.id)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .task(id: key) {
            if let cached {
                preview = cached
                return
            }
            let source = item
            async let samples = source.responseSamples()
            let data = await samples
            guard !Task.isCancelled else { return }
            let result = GalleryCurvePreview(key: key, samples: data)
            // A missing detail can arrive on disk after the card was first shown.
            if !data.isEmpty { GalleryCurvePreview.cache.setObject(result, forKey: key as NSString) }
            preview = result
        }
        .accessibilityLabel(item.title)
        .accessibilityValue([item.subtitle, statsDescription, gameDescription, selected ? "已选中" : nil, writeDescription]
            .compactMap { $0 }.joined(separator: "，"))
        .accessibilityHint("选择这套 EQ")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help([item.title, item.subtitle, statsDescription, gameDescription].compactMap { $0 }.joined(separator: " · "))
        .overlay(alignment: .topLeading) {
            GalleryTags(category: item.category, symbol: item.symbol, games: item.gameTags, palette: palette)
                .padding(.leading, 8).padding(.trailing, favorite == nil ? 8 : 36).padding(.top, 7)
        }
        .overlay(alignment: .topTrailing) {
            if let favorite {
                Button(action: toggleFavorite) {
                    Image(systemName: favorite ? "star.fill" : "star")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(favorite ? palette.accent : palette.text)
                        .frame(width: 23, height: 23)
                        .background(scheme == .dark ? Color.black.opacity(0.43) : Color.white.opacity(0.73), in: Circle())
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel((favorite ? "取消收藏 " : "收藏 ") + item.title)
                .accessibilityValue(favorite ? "已收藏" : "未收藏")
                .help(favorite ? "取消收藏" : "收藏预设")
                .padding(3)
            }
        }
    }
}

private struct GalleryTags: View {
    let category: String?
    let symbol: String
    let games: [CatalogGameTag]
    let palette: ConsolePalette
    @State private var showingGames = false
    @Environment(\.colorScheme) private var scheme
    private var backing: Color { scheme == .dark ? .black.opacity(0.44) : .white.opacity(0.76) }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(visibleCount: games.count, compact: false)
            if !games.isEmpty {
                row(visibleCount: games.count, compact: true)
                ForEach((0..<games.count).reversed(), id: \.self) { count in
                    row(visibleCount: count, compact: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(palette.text)
        .popover(isPresented: $showingGames, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text("适配游戏").font(.headline)
                ForEach(games, id: \.name) { game in
                    HStack(spacing: 7) {
                        gameIcon(game, size: 16)
                        Text(verbatim: game.name)
                    }
                }
            }.padding(14)
        }
    }

    private func row(visibleCount: Int, compact: Bool) -> some View {
        HStack(spacing: compact ? 2 : 4) {
            if let category {
                HStack(spacing: 3) {
                    if !compact { Image(systemName: symbol) }
                    Text(verbatim: category).lineLimit(1).frame(maxWidth: 88)
                }
                .padding(.horizontal, compact ? 3 : 6)
                .frame(height: 18).background(backing, in: Capsule())
                .accessibilityHidden(true).allowsHitTesting(false)
            }
            ForEach(games.prefix(visibleCount), id: \.name) { game in
                HStack(spacing: 3) {
                    if !compact { gameIcon(game, size: 12) }
                    Text(verbatim: game.name)
                }
                .padding(.horizontal, compact ? 3 : 5)
                .frame(height: 18).background(backing, in: Capsule())
                .accessibilityHidden(true).allowsHitTesting(false)
            }
            if visibleCount < games.count {
                Button { showingGames = true } label: {
                    Text("+\(games.count - visibleCount)")
                        .padding(.horizontal, 5).frame(height: 18)
                        .background(backing, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("查看全部 \(games.count) 个适配游戏")
                .help(games.map(\.name).joined(separator: "、"))
            }
        }
        .font(.system(size: 10, weight: .semibold))
        .lineLimit(1).fixedSize()
    }

    @ViewBuilder private func gameIcon(_ game: CatalogGameTag, size: CGFloat) -> some View {
        if let url = game.localIconURL {
            Image(nsImage: NSImage(byReferencing: url)).resizable().scaledToFill()
                .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: 3))
        } else {
            Image(systemName: "gamecontroller").frame(width: size, height: size)
        }
    }
}

/// Each cover uses the same logarithmic frequency axis as the editor. The dashed centre is 0 dB.
private struct MiniatureResponse: View {
    let values: [Double]?
    let hue: Double
    let symbol: String
    let dark: Bool
    let motionVariation: Double

    var body: some View {
        let wash = Color(hue: hue, saturation: dark ? 0.37 : 0.15, brightness: dark ? 0.28 : 0.98)
        let depth = Color(hue: hue, saturation: dark ? 0.37 : 0.22, brightness: dark ? 0.17 : 0.87)
        let ink = Color(hue: hue, saturation: dark ? 0.28 : 0.60, brightness: dark ? 0.99 : 0.43)
        ZStack {
            LinearGradient(colors: [wash, depth], startPoint: .topLeading, endPoint: .bottomTrailing)
            CurveGlow(hue: hue, dark: dark, variation: motionVariation)
            if values?.isEmpty == true {
                Image(systemName: symbol).font(.system(size: 28, weight: .light))
                    .foregroundStyle(ink).accessibilityHidden(true)
            } else {
                Canvas { ctx, size in
                    let width = size.width, top = size.height * 0.27, height = max(1, size.height * 0.65)
                    let centre = top + height / 2
                    var grid = Path()
                    for hz in [50.0, 100, 250, 500, 1000, 2500, 5000, 10000] {
                        let x = log10(hz / 20) / 3 * width
                        grid.move(to: .init(x: x, y: top))
                        grid.addLine(to: .init(x: x, y: top + height))
                    }
                    ctx.stroke(grid, with: .color(ink.opacity(0.12)), lineWidth: 0.7)
                    var zero = Path()
                    zero.move(to: .init(x: 0, y: centre)); zero.addLine(to: .init(x: width, y: centre))
                    ctx.stroke(zero, with: .color(ink.opacity(0.36)), style: StrokeStyle(lineWidth: 0.8, dash: [2, 3]))
                    guard let values, !values.isEmpty else { return }
                    let amplitude = max(6, values.filter(\.isFinite).map(abs).max() ?? 6)
                    var trace = Path()
                    for (i, value) in values.enumerated() {
                        let x = Double(i) / Double(values.count - 1) * width
                        let y = centre - (value.isFinite ? value : 0) / amplitude * height * 0.44
                        if i == 0 { trace.move(to: .init(x: x, y: y)) } else { trace.addLine(to: .init(x: x, y: y)) }
                    }
                    var fill = trace
                    fill.addLine(to: .init(x: width, y: size.height))
                    fill.addLine(to: .init(x: 0, y: size.height))
                    fill.closeSubpath()
                    ctx.fill(fill, with: .linearGradient(Gradient(colors: [ink.opacity(0.26), ink.opacity(0.025)]),
                                                         startPoint: .init(x: 0, y: top),
                                                         endPoint: .init(x: 0, y: size.height)))
                    ctx.stroke(trace, with: .color(ink), style: .init(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A soft wash drifts behind the graph. The EQ response stays fixed and never needs to redraw for the motion.
private struct CurveGlow: View {
    let hue: Double
    let dark: Bool
    let variation: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var visible = false

    var body: some View {
        Group {
            if #available(macOS 15.0, *) {
                wash.onScrollVisibilityChange(threshold: 0.05) { visible = $0 }
            } else {
                wash.onAppear { visible = true }.onDisappear { visible = false }
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var wash: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let color = Color(hue: hue + 0.025, saturation: dark ? 0.44 : 0.17, brightness: dark ? 0.73 : 1.0)
            let glow = RadialGradient(colors: [color.opacity(dark ? 0.20 : 0.32), color.opacity(0)],
                                      center: .center, startRadius: 0, endRadius: size.width * 0.55)
                .frame(width: size.width * 1.3, height: size.height * 1.8)
            if visible && scenePhase == .active && !reduceMotion {
                glow.phaseAnimator([false, true]) { layer, otherSide in
                    layer.offset(x: size.width * (otherSide == (variation < 0.5) ? 0.09 : -0.37),
                                 y: size.height * (otherSide ? -0.29 : -0.67))
                } animation: { _ in .easeInOut(duration: 10 + variation * 6) }
            } else {
                glow.offset(x: -size.width * 0.14, y: -size.height * 0.48)
            }
        }
    }
}
