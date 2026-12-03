import XCTest
@testable import PhantomStudio

final class ProductResponseCurveTests: XCTestCase {
    func testInterpolatesInLogFrequencyWithinTheMeasuredRange() throws {
        let input = Data(#"{"data":[[2000,90],[20,101],[0,45],[20,102]]}"#.utf8)
        let curve = try XCTUnwrap(ProductResponseCurve(configuration: input))
        XCTAssertEqual(curve.frequencyRange, 20...2000)
        XCTAssertEqual(curve.points.count, 2)
        XCTAssertEqual(curve.decibels(at: 20), 102)
        XCTAssertEqual(try XCTUnwrap(curve.decibels(at: 200)), 96, accuracy: 0.000001)
        XCTAssertEqual(curve.decibels(at: 2000), 90)
        XCTAssertNil(curve.decibels(at: 10))
        XCTAssertNil(curve.decibels(at: 20_000))
    }

    func testRequiresTwoDifferentMeasuredFrequencies() {
        for json in [#"{"data":[]}"#, #"{"data":[[40,103],[40,105]]}"#, #"{"curve_url":"chart.png"}"#] {
            XCTAssertNil(ProductResponseCurve(configuration: Data(json.utf8)))
        }
    }
}
