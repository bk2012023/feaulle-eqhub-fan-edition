import SwiftUI

extension CatalogPreset {
    var rowSymbol: String {
        if title.contains("默认") { return "waveform" }
        let games = ["三角洲", "CS", "apex", "无畏契约", "绝地求生", "守望先锋", "战地", "游戏", "APEX"]
        let description = ([title] + tags).joined(separator: " ")
        if games.contains(where: { description.localizedCaseInsensitiveContains($0) }) { return "gamecontroller" }
        return tags.isEmpty ? "waveform" : "music.note"
    }
}

struct EditSession: Identifiable {
    let id = UUID()
    var draftID: UUID?
    let productID: Int
    var title: String
    var settings: EQSettings
    var summary: String = ""
}

struct DraftEditorSheet: View {
    let session: EditSession
    let save: (String, String, EQSettings) throws -> Void
    let parentSize: CGSize
    let loadProductCurve: (() async throws -> ProductResponseCurve)?
    @State private var measurement: ProductResponseCurve?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    private var palette: ConsolePalette { ConsolePalette(scheme: scheme) }
    @State private var title: String
    @State private var summary: String
    @State private var settings: EQSettings
    @State private var confirmDiscard = false
    @State private var errorText: String?
    private var changed: Bool { settings != session.settings || title != session.title || summary != session.summary }

    private var width: CGFloat { min(1160, max(1, parentSize.width - 36)) }
    private var height: CGFloat { min(810, max(1, parentSize.height - 44)) }
    private var chartHeight: CGFloat { min(270, max(148, height - 516)) }

    init(session: EditSession, parentSize: CGSize, loadProductCurve: (() async throws -> ProductResponseCurve)? = nil,
         save: @escaping (String, String, EQSettings) throws -> Void) {
        self.session = session
        self.parentSize = parentSize
        self.loadProductCurve = loadProductCurve
        self.save = save
        _title = State(initialValue: session.title)
        _summary = State(initialValue: session.summary)
        _settings = State(initialValue: session.settings)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "slider.vertical.3")
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 32, height: 32)
                    .background(palette.control, in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
                Text("自定义 EQ").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if let product = ProductCatalog.product(session.productID) {
                    Label(product.displayName, systemImage: "headphones")
                        .font(.callout.weight(.medium)).foregroundStyle(palette.subtle)
                        .padding(.leading, 8)
                        .accessibilityLabel("设备，" + product.displayName)
                }
                Spacer(minLength: 12)
                Text("配置名称").font(.callout.weight(.medium)).foregroundStyle(palette.subtle)
                TextField("输入名称", text: $title)
                    .textFieldStyle(.roundedBorder).frame(width: min(290, width * 0.27))
                    .accessibilityLabel("配置名称")
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            Rectangle().fill(palette.line).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    EqualizerEditor(settings: $settings, original: session.settings,
                                    measurement: measurement, chartHeight: chartHeight,
                                    faderHeight: min(104, max(62, (height - 520) * 0.45)))
                    VStack(alignment: .leading, spacing: 7) {
                        Text("作者说明").font(.headline)
                        ZStack(alignment: .topLeading) {
                            GrowingNotesField(text: $summary)
                                .frame(maxWidth: .infinity)
                                .fixedSize(horizontal: false, vertical: true)
                            if summary.isEmpty {
                                Text("记录调音思路、适用场景或试听感受（选填）")
                                    .font(.body).foregroundStyle(palette.subtle)
                                    .padding(.leading, 10).padding(.top, 8)
                                    .allowsHitTesting(false).accessibilityHidden(true)
                            }
                        }
                        .background(palette.surface, in: RoundedRectangle(cornerRadius: 8))
                        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(palette.line).allowsHitTesting(false) }
                    }
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            Rectangle().fill(palette.line).frame(height: 1)
            HStack(spacing: 8) {
                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.circle")
                        .font(.callout).foregroundStyle(palette.text)
                } else {
                    Label("保存后，点「应用到耳机」即可听到修改。", systemImage: "internaldrive")
                        .font(.callout).foregroundStyle(palette.subtle)
                }
                Spacer()
                ConsoleGlassGroup {
                    HStack(spacing: 8) {
                        ConsoleActionButton(title: "取消", symbol: "xmark", primary: false) {
                            if changed { confirmDiscard = true } else { dismiss() }
                        }.keyboardShortcut(.cancelAction)
                        ConsoleActionButton(title: "保存调音", symbol: "checkmark", primary: true) {
                            do { try save(title, summary, settings); dismiss() }
                            catch { errorText = "未能保存调音：" + error.localizedDescription }
                        }
                        .keyboardShortcut("s", modifiers: .command)
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
        }
        .foregroundStyle(palette.text)
        .background(palette.page)
        .frame(width: width, height: height)
        .task(id: session.id) {
            guard let loadProductCurve else { return }
            let result = try? await loadProductCurve()
            if !Task.isCancelled { measurement = result }
        }
        .interactiveDismissDisabled(changed)
        .alert("放弃本次修改？", isPresented: $confirmDiscard) {
            Button("继续编辑", role: .cancel) {}
            Button("放弃修改", role: .destructive) { dismiss() }
        }
    }
}

struct SettingsSummary: View {
    let settings: EQSettings
    @Environment(\.colorScheme) private var scheme
    private var palette: ConsolePalette { ConsolePalette(scheme: scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("滤波器参数").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("\(settings.bands.count) 段 · 整体增益 \(settings.preamp.formatted()) dB")
                    .font(.caption.monospacedDigit()).foregroundStyle(palette.subtle)
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                GridRow {
                    Text("频段"); Text("类型"); Text("频率"); Text("增益"); Text("Q 值")
                }
                .font(.caption.weight(.medium)).foregroundStyle(palette.subtle)
                Rectangle().fill(palette.line).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                ForEach(Array(settings.bands.enumerated()), id: \.offset) { index, band in
                    GridRow {
                        Text("\(index + 1)").foregroundStyle(palette.subtle)
                        Text(band.type.title)
                        Text(EqualizerCurve.hertz(band.frequency))
                        Text(band.type.usesGain ? "\(band.gain.formatted()) dB" : "—")
                        Text(band.q.formatted())
                    }
                    .font(.system(size: 12).monospacedDigit())
                    .accessibilityElement(children: .combine)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(palette.line).allowsHitTesting(false) }
        .foregroundStyle(palette.text)
    }
}
