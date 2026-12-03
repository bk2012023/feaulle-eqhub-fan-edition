import AppKit
import SwiftUI

struct EqualizerEditor: View {
    @Binding var settings: EQSettings
    let original: EQSettings
    let measurement: ProductResponseCurve?
    let chartHeight: CGFloat
    let faderHeight: CGFloat
    @Environment(\.colorScheme) private var scheme
    @State private var issue: String?
    private var palette: ConsolePalette { ConsolePalette(scheme: scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            EqualizerCurve(settings: settings, original: original, measurement: measurement)
                .frame(height: chartHeight)
            VStack(alignment: .leading, spacing: 9) {
                Text("滤波器").font(.headline)
                HStack(alignment: .top, spacing: 6) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("频段").frame(height: 20)
                        Text("类型").frame(height: 22)
                        VStack(alignment: .trailing) {
                            Text("+10")
                            Spacer()
                            Text("0")
                            Spacer()
                            Text("−10")
                        }
                        .font(.caption2.monospacedDigit()).padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .frame(height: faderHeight)
                        Text("增益 dB").frame(height: 22)
                        Text("频率 Hz").frame(height: 22)
                        Text("Q 值").frame(height: 22)
                    }
                    .font(.caption).foregroundStyle(palette.subtle).frame(width: 42, alignment: .leading)
                    .accessibilityHidden(true)

                    ForEach(settings.bands.indices, id: \.self) { index in
                        bandStrip(index)
                    }
                    Rectangle().fill(palette.line).frame(width: 1).padding(.horizontal, 2)
                    masterStrip
                }
                if let issue {
                    Label(issue, systemImage: "exclamationmark.circle").font(.caption)
                        .foregroundStyle(palette.subtle)
                }
            }
            .padding(12)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(palette.line).allowsHitTesting(false) }
        }
        .foregroundStyle(palette.text)
    }

    private func bandStrip(_ index: Int) -> some View {
        let band = $settings.bands[index]
        let name = "频段 \(index + 1)"
        let usesGain = band.wrappedValue.type.usesGain
        return VStack(spacing: 6) {
            Text(verbatim: String(format: "%02d", index + 1))
                .font(.system(.callout, design: .rounded, weight: .semibold).monospacedDigit())
                .frame(height: 20)
            Picker(name + "滤波器类型", selection: band.type) {
                ForEach(EQFilterType.allCases, id: \.self) { type in Text(type.title).tag(type) }
            }
            .labelsHidden().pickerStyle(.menu).controlSize(.small)
            .frame(maxWidth: .infinity).frame(height: 22)
            .accessibilityLabel(name + "滤波器类型")

            if usesGain {
                GainFader(value: band.gain, step: 0.1, label: name + "增益", tint: palette.curve)
                    .frame(width: 24, height: faderHeight)
                numberField(name + "增益", band.gain, -10...10, 0.1, 1)
            } else {
                Image(systemName: "minus").foregroundStyle(palette.subtle)
                    .frame(height: faderHeight).accessibilityHidden(true)
                Text("—").foregroundStyle(palette.subtle).frame(height: 22)
                    .accessibilityLabel(name + "增益不适用")
            }
            numberField(name + "频率", band.frequency, 20...20_000, 1, 0)
            numberField(name + " Q 值", band.q, 0.001...999, 0.001, 3)
        }
        .frame(minWidth: 0, maxWidth: .infinity)
    }

    private var masterStrip: some View {
        VStack(spacing: 6) {
            Text("整体增益").font(.caption.weight(.semibold)).frame(height: 20)
            Text("dB").font(.caption.monospacedDigit()).foregroundStyle(palette.subtle).frame(height: 22)
            GainFader(value: $settings.preamp, step: 1, label: "整体增益", tint: palette.curve)
                .frame(width: 24, height: faderHeight)
            numberField("整体增益", $settings.preamp, -10...10, 1, 0)
        }
        .padding(.horizontal, 3)
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(palette.curve.opacity(0.065), in: RoundedRectangle(cornerRadius: 7))
    }

    private func numberField(_ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                             _ step: Double, _ digits: Int) -> some View {
        EQNumberField(label: label, value: value, range: range, step: step, digits: digits, issue: $issue)
            .frame(height: 22)
    }
}

private struct GainFader: NSViewRepresentable {
    @Binding var value: Double
    let step: Double
    let label: String
    let tint: Color

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSlider {
        let slider = NSSlider(value: value, minValue: -10, maxValue: 10,
                              target: context.coordinator, action: #selector(Coordinator.adjust(_:)))
        slider.isVertical = true
        slider.isContinuous = true
        slider.controlSize = .regular
        slider.altIncrementValue = step
        slider.setAccessibilityLabel(label)
        return slider
    }

    func updateNSView(_ slider: NSSlider, context: Context) {
        context.coordinator.control = self
        if slider.doubleValue != value { slider.doubleValue = value }
        slider.trackFillColor = NSColor(tint)
    }

    final class Coordinator: NSObject {
        var control: GainFader
        init(_ control: GainFader) { self.control = control }

        @objc func adjust(_ slider: NSSlider) {
            let stepped = (slider.doubleValue / control.step).rounded() * control.step
            control.value = min(10, max(-10, stepped))
        }
    }
}

private struct EQNumberField: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let digits: Int
    @Binding var issue: String?
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: Bool
    @State private var input = ""
    private var palette: ConsolePalette { ConsolePalette(scheme: scheme) }

    var body: some View {
        HStack(spacing: 0) {
            adjustButton(-1)
            TextField(label, text: $input)
                .textFieldStyle(.plain).multilineTextAlignment(.center)
                .font(.system(size: 11).monospacedDigit())
                .focused($focused)
                .onChange(of: input) { _, text in
                    if focused, let number = valid(text) {
                        value = rounded(number)
                        issue = nil
                    }
                }
                .onChange(of: focused) { _, active in if !active { commit() } }
                .onSubmit { commit() }
                .accessibilityLabel(label + "精确数值")
            adjustButton(1)
        }
        .background(palette.page, in: RoundedRectangle(cornerRadius: 5))
        .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(focused ? palette.curve : palette.line).allowsHitTesting(false) }
        .onAppear { input = formatted(value) }
        .onChange(of: value) { _, newValue in
            if !focused || valid(input).map(rounded) != newValue { input = formatted(newValue) }
        }
        .help("\(label) · \(formatted(range.lowerBound)) 至 \(formatted(range.upperBound))")
    }

    private func adjustButton(_ direction: Double) -> some View {
        Button {
            value = rounded(value + direction * step)
            input = formatted(value)
            issue = nil
        } label: {
            Image(systemName: direction > 0 ? "plus" : "minus")
                .font(.system(size: 8, weight: .semibold)).foregroundStyle(palette.subtle)
                .frame(minWidth: 15, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel((direction > 0 ? "增加" : "减少") + label)
        .disabled(direction > 0 ? value >= range.upperBound : value <= range.lowerBound)
    }

    private func valid(_ text: String) -> Double? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "−", with: "-")
            .replacingOccurrences(of: Locale.current.decimalSeparator ?? ".", with: ".")
        guard let n = Double(clean), n.isFinite, range.contains(n) else { return nil }
        return n
    }

    private func rounded(_ n: Double) -> Double {
        let scale = pow(10, Double(digits))
        return min(range.upperBound, max(range.lowerBound, (n * scale).rounded() / scale))
    }

    private func formatted(_ n: Double) -> String {
        n.formatted(.number.grouping(.never).precision(.fractionLength(0...digits)))
    }

    private func commit() {
        if let number = valid(input) {
            value = rounded(number)
        } else {
            issue = "\(label)的范围为 \(formatted(range.lowerBound)) 至 \(formatted(range.upperBound))，已恢复为 \(formatted(value))。"
        }
        input = formatted(value)
    }
}
