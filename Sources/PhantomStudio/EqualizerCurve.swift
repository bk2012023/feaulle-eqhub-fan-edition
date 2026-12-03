import SwiftUI

struct EqualizerCurve: View {
    let settings: EQSettings
    var selectedFrequency: Double?
    var original: EQSettings?
    var measurement: ProductResponseCurve?
    @Environment(\.colorScheme) private var scheme
    @State private var inspection: Double?
    @FocusState private var chartFocused: Bool
    private var palette: ConsolePalette { ConsolePalette(scheme: scheme) }
    private var showsComparison: Bool { original != nil || measurement != nil }
    private var referenceLabel: String { measurement == nil ? "编辑前" : "原始曲线" }

    var body: some View {
        let response = EQResponse(settings)
        let previous = original.map(EQResponse.init)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(measurement == nil ? "均衡曲线" : "频响曲线")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(palette.text)
                Text(measurement == nil ? "相对增益 · dB" : "声压级 · dB")
                Spacer(minLength: 4)
                if let frequency = inspection ?? selectedFrequency {
                    if let sample = sample(at: frequency, response: response, previous: previous) {
                        Text(Self.hertz(frequency)).foregroundStyle(palette.text)
                        if let reference = sample.reference {
                            Text(reference.formatted(.number.precision(.fractionLength(1))) + " →")
                        }
                        Text(sample.tuned.formatted(.number.precision(.fractionLength(1))) + " dB")
                            .foregroundStyle(palette.curve)
                    }
                }
                if showsComparison {
                    legend(referenceLabel, color: palette.subtle, dashed: true)
                    legend("我的曲线", color: palette.curve)
                }
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(palette.subtle)
            .lineLimit(1)
            GeometryReader { proxy in
                let frame = CGRect(x: 34, y: 8, width: max(1, proxy.size.width - 52),
                                   height: max(1, proxy.size.height - 30))
                let points = frequencies(width: frame.width).compactMap {
                    sample(at: $0, response: response, previous: previous)
                }
                let axis = axisRange(points)
                Canvas { context, size in
                    let x = { (f: Double) in frame.minX + log10(f / 20) / 3 * frame.width }
                    let y = { (db: Double) in frame.maxY - (db - axis.low) / (axis.high - axis.low) * frame.height }
                    func line(_ start: CGPoint, _ end: CGPoint, color: Color, dashed: Bool = false) {
                        var path = Path()
                        path.move(to: start)
                        path.addLine(to: end)
                        context.stroke(path, with: .color(color), style: .init(lineWidth: 0.8, dash: dashed ? [3, 3] : []))
                    }
                    for gain in stride(from: axis.low, through: axis.high + 0.001, by: axis.step) {
                        let offset = y(gain)
                        line(.init(x: frame.minX, y: offset), .init(x: frame.maxX, y: offset),
                             color: gain == 0 ? palette.subtle.opacity(0.66) : palette.line, dashed: gain == 0)
                        let label = gain > 0 ? "+\(Int(gain))" : "\(Int(gain))"
                        context.draw(Text(label).font(.caption2.monospacedDigit()).foregroundStyle(palette.subtle),
                                     at: .init(x: frame.minX - 5, y: offset), anchor: .trailing)
                    }
                    let ticks: [Double] = size.width < 380 ? [20, 100, 1000, 10000, 20000] :
                        [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000]
                    for f in ticks {
                        let offset = x(f)
                        line(.init(x: offset, y: frame.minY), .init(x: offset, y: frame.maxY), color: palette.line)
                        let label = f == 20 ? "20 Hz" : f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))"
                        context.draw(Text(label).font(.caption2.monospacedDigit()).foregroundStyle(palette.subtle),
                                     at: .init(x: offset, y: frame.maxY + 11), anchor: .center)
                    }

                    var trace = Path(), reference = Path()
                    for (index, point) in points.enumerated() {
                        let position = CGPoint(x: x(point.frequency), y: y(point.tuned))
                        if index == 0 { trace.move(to: position) } else { trace.addLine(to: position) }
                        if let baseline = point.reference {
                            let position = CGPoint(x: x(point.frequency), y: y(baseline))
                            if index == 0 { reference.move(to: position) } else { reference.addLine(to: position) }
                        }
                    }
                    if !showsComparison {
                        var area = trace
                        area.addLine(to: .init(x: frame.maxX, y: y(0)))
                        area.addLine(to: .init(x: frame.minX, y: y(0)))
                        area.closeSubpath()
                        context.fill(area, with: .color(palette.curve.opacity(0.09)))
                    }
                    context.stroke(trace, with: .color(palette.curve),
                                   style: .init(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                    // The fine dashed overlay stays visible when the curves coincide.
                    context.stroke(reference, with: .color(palette.subtle),
                                   style: .init(lineWidth: 1.4, lineCap: .round, lineJoin: .round, dash: [5, 4]))

                    if let f = inspection ?? selectedFrequency, (20...20_000).contains(f),
                       let point = sample(at: f, response: response, previous: previous) {
                        let px = x(f)
                        line(.init(x: px, y: frame.minY), .init(x: px, y: frame.maxY),
                             color: palette.subtle, dashed: true)
                        func dot(_ level: Double, color: Color) {
                            let dot = Path(ellipseIn: CGRect(x: px - 3.5, y: y(level) - 3.5, width: 7, height: 7))
                            context.fill(dot, with: .color(color))
                            context.stroke(dot, with: .color(palette.surface), lineWidth: 1)
                        }
                        if let baseline = point.reference { dot(baseline, color: palette.subtle) }
                        dot(point.tuned, color: palette.curve)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case let .active(point) = phase, frame.contains(point) {
                        inspection = 20 * pow(1000, (point.x - frame.minX) / frame.width)
                    } else { inspection = nil }
                }
            }
        }
        .padding(14)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(palette.line).allowsHitTesting(false) }
        .focusable().focused($chartFocused)
        .onKeyPress(.leftArrow) { inspect(higher: false); return .handled }
        .onKeyPress(.rightArrow) { inspect(higher: true); return .handled }
        .onChange(of: chartFocused) { _, focused in if !focused { inspection = nil } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(measurement == nil ? "均衡曲线，相对增益" : "型号原始频响和调音后预计频响")
        .accessibilityValue(inspection.flatMap { f in
            sample(at: f, response: response, previous: previous).map { point in
                "\(Self.hertz(f))，我的曲线 \(point.tuned.formatted(.number.precision(.fractionLength(1)))) 分贝"
            }
        } ?? "\(settings.bands.count) 个滤波器，整体增益 \(settings.preamp.formatted()) 分贝")
        .accessibilityAdjustableAction { direction in inspect(higher: direction == .increment) }
        .help(measurement == nil
              ? "横轴为频率（Hz），纵轴为数字滤波器的相对增益（dB），按 48 kHz 采样率计算。"
              : "原始曲线来自绯乐公开的型号频响，我的曲线为原始频响叠加当前数字滤波器的预计结果。")
    }

    private func legend(_ text: String, color: Color, dashed: Bool = false) -> some View {
        HStack(spacing: 4) {
            Path { path in path.move(to: CGPoint(x: 0, y: 4)); path.addLine(to: CGPoint(x: 15, y: 4)) }
                .stroke(color, style: .init(lineWidth: 2, dash: dashed ? [4, 2] : []))
                .frame(width: 15, height: 8).accessibilityHidden(true)
            Text(text)
        }
    }

    private struct Sample {
        let frequency: Double
        let tuned: Double
        let reference: Double?
    }

    private func sample(at frequency: Double, response: EQResponse, previous: EQResponse?) -> Sample? {
        let eq = response.decibels(at: frequency)
        if let measurement {
            guard let level = measurement.decibels(at: frequency) else { return nil }
            return Sample(frequency: frequency, tuned: level + eq, reference: level)
        }
        return Sample(frequency: frequency, tuned: eq, reference: previous?.decibels(at: frequency))
    }

    private func axisRange(_ samples: [Sample]) -> (low: Double, high: Double, step: Double) {
        var low = measurement == nil ? -6.0 : Double.infinity
        var high = measurement == nil ? 6.0 : -Double.infinity
        for p in samples {
            low = min(low, p.tuned, p.reference ?? p.tuned)
            high = max(high, p.tuned, p.reference ?? p.tuned)
        }
        guard low.isFinite, high.isFinite else { return (-6, 6, 3) }
        let target = max(1, (high - low) / 4)
        let unit = pow(10, floor(log10(target)))
        let step = ([1.0, 2, 3, 5, 10].first { $0 * unit >= target } ?? 10) * unit
        let floorValue = floor(low / step) * step
        return (floorValue, max(floorValue + step, ceil(high / step) * step), step)
    }

    private func inspect(higher: Bool) {
        let start = inspection ?? selectedFrequency ?? 1000
        inspection = min(20_000, max(20, start * pow(2.0, (higher ? 1.0 : -1.0) / 12)))
    }

    private func frequencies(width: CGFloat) -> [Double] {
        let intervals = min(650, max(120, Int(width)))
        let uniform = (0...intervals).map { 20 * pow(1000, Double($0) / Double(intervals)) }
        let bands = settings.bands + (original?.bands ?? [])
        let measured = measurement?.points.map(\.frequency) ?? []
        return (uniform + bands.map(\.frequency) + measured).filter { (20...20_000).contains($0) }.sorted()
    }

    static func hertz(_ frequency: Double) -> String {
        frequency >= 1000
            ? "\((frequency / 1000).formatted(.number.precision(.fractionLength(0...2)))) kHz"
            : "\(Int(frequency.rounded())) Hz"
    }
}
