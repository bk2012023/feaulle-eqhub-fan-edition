import XCTest
@testable import PhantomStudio

final class EqualizerResponseTests: XCTestCase {
    func testFlatWithPreampIsConstantOverTheBand() {
        var settings = EQSettings.flat
        settings.preamp = -3.4
        let response = EQResponse(settings)
        for f: Double in [20, 80, 250, 500, 1250, 4000, 20_000] {
            XCTAssertEqual(response.decibels(at: f), -3.4, accuracy: 1e-10)
        }
    }

    func testPeakIsSpecifiedGainAndReciprocalFiltersCancel() {
        for q: Double in [0.001, 0.7, 1, 10] {
            let boost = EQBand(frequency: 2100, gain: 4.5, q: q)
            let cut = EQBand(frequency: 2100, gain: -4.5, q: q)
            let single = EQResponse(.init(preamp: -2, bands: [boost]))
            XCTAssertEqual(single.decibels(at: boost.frequency), 2.5, accuracy: 1e-8)
            let double = EQResponse(.init(preamp: 0, bands: [boost, cut]))
            for f: Double in [20, 800, 2100, 3500, 20_000] {
                XCTAssertEqual(double.decibels(at: f), 0, accuracy: 1e-8)
            }
        }
    }

    func testShelfMidpointAndPassCutoff() {
        for type: EQFilterType in [.lowShelf, .highShelf] {
            let band = EQBand(type: type, frequency: 1200, gain: 8, q: 1 / sqrt(2))
            let response = EQResponse(.init(preamp: 0, bands: [band]))
            XCTAssertEqual(response.decibels(at: 1200), 4, accuracy: 1e-8)
            var otherQ = band
            otherQ.q = 10
            let second = EQResponse(.init(preamp: 0, bands: [otherQ]))
            XCTAssertEqual(response.decibels(at: 700), second.decibels(at: 700), accuracy: 1e-8)
            let passband = type == .lowShelf ? 20.0 : 20_000.0
            XCTAssertEqual(response.decibels(at: passband), 8, accuracy: 0.01)
        }
        for type: EQFilterType in [.lowPass, .highPass] {
            let band = EQBand(type: type, frequency: 1800, q: 2.5)
            let response = EQResponse(.init(preamp: 0, bands: [band]))
            XCTAssertEqual(response.decibels(at: 1800), 2.5, accuracy: 0.0001)
        }
    }
}
