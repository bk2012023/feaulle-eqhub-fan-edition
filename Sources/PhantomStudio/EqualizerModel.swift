import Foundation

enum EQFilterType: String, CaseIterable, Codable, Equatable, Sendable {
    case peak
    case lowShelf = "lowshelf"
    case highShelf = "highshelf"
    case lowPass = "lowpass"
    case highPass = "highpass"

    var title: String {
        switch self {
        case .peak: return "峰值"
        case .lowShelf: return "低架"
        case .highShelf: return "高架"
        case .lowPass: return "低通"
        case .highPass: return "高通"
        }
    }

    var usesGain: Bool { self != .lowPass && self != .highPass }
}

struct EQBand: Codable, Equatable, Sendable {
    var type: EQFilterType = .peak
    var frequency: Double
    var gain: Double = 0
    var q: Double = 1

    var filterGain: Double { type.usesGain ? gain : 0 }
}

struct EQSettings: Codable, Equatable, Sendable {
    var preamp: Double
    var bands: [EQBand]

    static var flat: Self {
        .init(preamp: 0, bands: [30, 63, 125, 250, 500, 1000].map { EQBand(frequency: $0) })
    }
}

/// Digital EQ response relative to the unfiltered signal, sampled at 48 kHz.
/// Matches the W3C Web Audio BiquadFilterNode parameter conventions used by the official editor.
/// This is an electrical transfer-function estimate, not acoustic or device readback.
struct EQResponse {
    static let sampleRate = 48_000.0
    private var filters: [Biquad]
    private let preamp: Double

    init(_ settings: EQSettings) {
        filters = settings.bands.compactMap(Biquad.init)
        preamp = settings.preamp.isFinite ? settings.preamp : 0
    }

    func decibels(at frequency: Double) -> Double {
        let w = 2 * Double.pi * frequency / Self.sampleRate
        let cosine = cos(w), sine = sin(w)
        let doubleCosine = cos(2 * w), doubleSine = sin(2 * w)
        return filters.reduce(preamp) { sum, filter in
            sum + filter.decibels(cosine, sine, doubleCosine, doubleSine)
        }
    }

    private struct Biquad {
        let b0, b1, b2, a0, a1, a2: Double

        init?(_ band: EQBand) {
            guard band.frequency.isFinite, band.frequency > 0, band.frequency < sampleRate / 2,
                  band.q.isFinite, band.q > 0, band.gain.isFinite else { return nil }
            if band.type.usesGain && band.gain == 0 { return nil }
            let omega = 2 * Double.pi * band.frequency / sampleRate
            let c = cos(omega)
            // Web Audio treats low/high-pass resonance as dB, and shelf slope as fixed at 1.
            let q: Double
            switch band.type {
            case .lowPass, .highPass: q = pow(10, min(band.q, 770.63678) / 20)
            case .lowShelf, .highShelf: q = 1 / sqrt(2)
            case .peak: q = band.q
            }
            let alpha = sin(omega) / (2 * q)
            let amplitude = pow(10.0, band.gain / 40)
            let shelf = 2 * sqrt(amplitude) * alpha
            let plus = amplitude + 1, minus = amplitude - 1

            switch band.type {
            case .peak:
                (b0, b1, b2) = (1 + alpha * amplitude, -2 * c, 1 - alpha * amplitude)
                (a0, a1, a2) = (1 + alpha / amplitude, -2 * c, 1 - alpha / amplitude)
            case .lowPass:
                (b0, b1, b2) = ((1 - c) / 2, 1 - c, (1 - c) / 2)
                (a0, a1, a2) = (1 + alpha, -2 * c, 1 - alpha)
            case .highPass:
                (b0, b1, b2) = ((1 + c) / 2, -(1 + c), (1 + c) / 2)
                (a0, a1, a2) = (1 + alpha, -2 * c, 1 - alpha)
            case .lowShelf:
                (b0, b1, b2) = (amplitude * (plus - minus * c + shelf), 2 * amplitude * (minus - plus * c),
                                amplitude * (plus - minus * c - shelf))
                (a0, a1, a2) = (plus + minus * c + shelf, -2 * (minus + plus * c), plus + minus * c - shelf)
            case .highShelf:
                (b0, b1, b2) = (amplitude * (plus + minus * c + shelf), -2 * amplitude * (minus + plus * c),
                                amplitude * (plus + minus * c - shelf))
                (a0, a1, a2) = (plus - minus * c + shelf, 2 * (minus - plus * c), plus - minus * c - shelf)
            }
        }

        func decibels(_ c: Double, _ s: Double, _ c2: Double, _ s2: Double) -> Double {
            let numerator = hypot(b0 + b1 * c + b2 * c2, b1 * s + b2 * s2)
            let denominator = hypot(a0 + a1 * c + a2 * c2, a1 * s + a2 * s2)
            return 20 * log10(max(numerator, 1e-24) / max(denominator, 1e-24))
        }
    }
}
