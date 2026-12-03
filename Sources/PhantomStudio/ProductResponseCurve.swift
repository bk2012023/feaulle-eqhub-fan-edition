import Foundation

/// Factory response supplied for one headphone by the official professional editor.
struct ProductResponseCurve: Sendable {
    struct Point: Sendable {
        let frequency: Double
        let decibels: Double
    }

    let points: [Point]
    var frequencyRange: ClosedRange<Double> { points[0].frequency...points[points.count - 1].frequency }

    init?(configuration: Data) {
        // The API's configuration contains [Hz, dB] pairs, independent of the EQ bands.
        struct Configuration: Decodable { var data: [[Double]] }
        guard let config = try? JSONDecoder().decode(Configuration.self, from: configuration) else { return nil }
        var levels = [Double: Double]()
        for pair in config.data {
            guard pair.count == 2, pair[0].isFinite, pair[0] > 0, pair[1].isFinite else { continue }
            levels[pair[0]] = pair[1]
        }
        guard levels.count >= 2 else { return nil }
        points = levels.map { Point(frequency: $0.key, decibels: $0.value) }.sorted { $0.frequency < $1.frequency }
    }

    /// Interpolate in dB on the chart's logarithmic frequency axis, within measured samples.
    func decibels(at frequency: Double) -> Double? {
        guard frequencyRange.contains(frequency) else { return nil }
        var lower = 0
        var upper = points.count - 1
        while upper - lower > 1 {
            let middle = lower + (upper - lower) / 2
            if points[middle].frequency <= frequency { lower = middle } else { upper = middle }
        }
        let left = points[lower], right = points[upper]
        if frequency == left.frequency { return left.decibels }
        if frequency == right.frequency { return right.decibels }
        let fraction = log(frequency / left.frequency) / log(right.frequency / left.frequency)
        return left.decibels + fraction * (right.decibels - left.decibels)
    }
}

extension HardwareController {
    func productResponseCurve(productID: Int) async throws -> ProductResponseCurve {
        guard let product = ProductCatalog.product(productID), product.isHeadphone, product.isPublished else {
            throw HardwareIssue("该型号暂无公开的原始曲线。")
        }
        guard let account = session.subject else {
            throw HardwareIssue("登录绯乐账号后可查看型号原始曲线。")
        }
        let path = "/eq/tuning/config/\(productID)?type=product&device_id=\(productID)"
        let envelope = try await session.request(path, account: account)
        guard let configuration = envelope["data"] as? [String: Any],
              let curve = ProductResponseCurve(configuration: try JSONSerialization.data(withJSONObject: configuration)) else {
            throw HardwareIssue("官网未提供该型号的原始曲线。")
        }
        return curve
    }
}
