import Foundation
import XCTest

@testable import Instrument

final class PressureSwellTests: XCTestCase {
    private func gesture(rate: Double = 60, duration: Double = 1.5, base: Double = 0,
                         _ signal: (Double) -> Double) -> Result<PressureCurve, PressureSwell.Failure> {
        var swell = PressureSwell()
        for i in 0...Int(duration * rate) {
            let t = Double(i) / rate
            swell.observe(signal(t), at: base + t)
        }
        return swell.finish(at: base + duration)
    }

    private func load(_ time: Double, from light: Double = 0.24, to firm: Double = 0.68) -> Double {
        let rise = unit((time - 0.24) / 0.74)
        let release = unit((1.5 - time) / 0.18)
        return light + (firm - light) * min(rise, release)
    }

    func testSoftLandingAndFullSwellWithinThePlayersOwnRange() throws {
        let made = try gesture { self.load($0) }.get()
        XCTAssertEqual(made.light, 0.24, accuracy: 0.012)
        XCTAssertGreaterThan(made.full, 0.68)
        XCTAssertLessThan(made.full, 0.72)
        XCTAssertEqual(made.level(0), 0)
        XCTAssertGreaterThan(made.level(0.24), 0.005)
        XCTAssertLessThanOrEqual(made.level(0.24), PressureCurve.gentle.level(0.24) + 0.002)
        XCTAssertLessThan(made.level(0.30), 0.05)
        XCTAssertGreaterThan(made.level(0.46), 0.15)
        XCTAssertLessThan(made.level(0.46), 0.4)
        XCTAssertGreaterThan(made.level(0.68), 0.88)
        XCTAssertLessThan(made.level(0.68), 1)
        XCTAssertEqual(made.level(made.full), 1, accuracy: 1e-12)
        for step in 1...100 {
            let p = made.full * Double(step) / 100
            XCTAssertGreaterThan(made.level(p), made.level(p - made.full / 100))
        }
    }

    func testFrameRateUptimeJitterAndBurstsDoNotSetTheDynamicRange() throws {
        let reference = try gesture { self.load($0) }.get()
        for rate in [15.0, 24, 60, 90, 120, 240] {
            let curve = try gesture(rate: rate, base: 1_260_000) { t in
                self.load(t) + 0.003 * sin(109 * t)
            }.get()
            XCTAssertEqual(curve.light, reference.light, accuracy: 0.01)
            XCTAssertEqual(curve.full, reference.full, accuracy: 0.01)
            XCTAssertEqual(curve.sensitivity, reference.sensitivity, accuracy: 0.04)
        }
        var burst = PressureSwell()
        var time = 0.0
        while time < 1.5 {
            burst.observe(load(time), at: time)
            // Reordered frames or duplicates must not turn one callback
            // into an artificial plateau when the force stream gets busy.
            burst.observe(0.99, at: time)
            burst.observe(0.01, at: time - 0.1)
            time += (0.39...0.69).contains(time) ? 0.001 : 0.047 + 0.012 * sin(71 * time)
        }
        let result = try burst.finish(at: 1.5).get()
        XCTAssertEqual(result.light, reference.light, accuracy: 0.01)
        XCTAssertEqual(result.full, reference.full, accuracy: 0.01)
        XCTAssertEqual(result.level(0.46), reference.level(0.46), accuracy: 0.04)
    }

    func testSparseAppKitLandingThroughBothForceStages() throws {
        var pad = PadExpression(enhanced: false)
        var swell = PressureSwell()
        func send(_ frame: [PadFinger]?, at time: Double) throws {
            let f = try XCTUnwrap(frame?.first).routingClick(to: 1)
            swell.observe(TouchDynamics(f, curve: .linear).input, at: time)
        }
        func finger(_ t: Double) -> PadFinger {
            PadFinger(id: 1, x: 0.4, y: 0.58, pressure: 0.3, timestamp: t)
        }
        for t in [0.0, 0.2, 0.55] { try send(pad.update([finger(t)]), at: t) }
        try send(pad.pressure(stage: 1, value: 0.51, time: 0.68), at: 0.68)
        try send(pad.pressure(stage: 1, value: 0.89, time: 0.86), at: 0.86)
        try send(pad.pressure(stage: 2, value: 0.01, time: 1.04), at: 1.04)
        try send(pad.update([finger(1.24)]), at: 1.24)
        try send(pad.pressure(stage: 0, value: 0, time: 1.36), at: 1.36)
        let curve = try swell.finish(at: 1.4).get()
        XCTAssertEqual(curve.light, 0.3, accuracy: 0.015)
        XCTAssertEqual(curve.full, 1, accuracy: 0.005)
        XCTAssertEqual(curve.sensitivity, PressureCurve.gentle.sensitivity)
        XCTAssertLessThan(curve.level(0.3), 0.025)
        XCTAssertGreaterThan(curve.level(0.95), 0.82)
    }

    func testEnhancedStreamUsesLoadBeforeTimbreExpansionOrOldCalibration() throws {
        var pad = PadExpression(enhanced: true)
        var swell = PressureSwell()
        var peak = 0.0
        for i in 0...180 {
            let t = Double(i) / 120
            let finger = PadFinger(id: 7, x: 0.6, y: 0.2, pressure: load(t), timestamp: t)
            let f = try XCTUnwrap(pad.update([finger])?.first).routingClick(to: 7)
            peak = max(peak, f.pressure)
            swell.observe(TouchDynamics(f, curve: .gentle).input, at: t)
        }
        let curve = try swell.finish(at: 1.5).get()
        XCTAssertLessThan(curve.full, peak)
        XCTAssertEqual(curve.full, 0.69, accuracy: 0.01)
        XCTAssertGreaterThan(curve.level(0.68), PressureCurve.gentle.level(0.68) + 0.5)
    }

    func testMiddleTravelOnlyChangesSensitivityWithEvidence() throws {
        let late = try gesture { t in
            let x = unit((t - 0.24) / 0.74)
            return 0.24 + 0.44 * x * x
        }.get()
        let early = try gesture { t in
            let x = unit((t - 0.24) / 0.74)
            return 0.24 + 0.44 * x * (2 - x)
        }.get()
        XCTAssertEqual(late.light, early.light, accuracy: 0.001)
        XCTAssertEqual(late.full, early.full, accuracy: 0.001)
        XCTAssertGreaterThan(late.sensitivity, early.sensitivity + 0.05)
        XCTAssertGreaterThan(late.level(0.46), early.level(0.46))
        XCTAssertLessThan(late.level(0.24), 0.025)
        XCTAssertGreaterThan(early.level(0.68), 0.88)
    }

    func testSpikesAreNeitherFirmPressureNorEvidenceOfAReversal() throws {
        var flat = PressureSwell()
        for t in [0.0, 0.1, 0.23, 0.36, 0.9, 1.2, 1.3] {
            flat.observe(t == 0.36 ? 1 : 0.3, at: t)
        }
        XCTAssertEqual(flat.finish(at: 1.5), .failure(.tooNarrow))
        let spiky = try gesture(rate: 20) { t in
            if t == 0 || t == 0.5 || t == 1.5 { return 1 }
            if t == 1.1 { return 0 }
            return self.load(t)
        }.get()
        XCTAssertEqual(spiky.light, 0.24, accuracy: 0.01)
        XCTAssertEqual(spiky.full, 0.69, accuracy: 0.01)
    }

    func testTooFastTooNarrowReverseAndMultiplePushesFail() {
        XCTAssertEqual(gesture(duration: 0.4) { 0.28 + $0 }, .failure(.tooFast))
        XCTAssertEqual(gesture { $0 < 0.55 ? 0.22 : 0.82 }, .failure(.tooFast))
        XCTAssertNoThrow(try gesture { $0 < 0.55 ? 0.30 : 0.82 }.get())
        XCTAssertEqual(gesture { self.load($0, from: 0.42, to: 0.51) }, .failure(.tooNarrow))
        XCTAssertEqual(gesture { 0.82 - 0.5 * unit(($0 - 0.2) / 0.9) }, .failure(.unstable))
        XCTAssertEqual(gesture { 0.24 + 0.5 * abs(sin(2 * .pi * $0 / 1.5)) }, .failure(.unstable))
        var suspended = PressureSwell()
        for frame in 0...90 {
            let t = Double(frame) / 60
            suspended.observe(load(t), at: t)
        }
        XCTAssertNoThrow(try suspended.finish(at: 1.5).get())
        XCTAssertEqual(suspended.finish(at: 46), .failure(.unstable))

        var invalid = PressureSwell()
        invalid.observe(.nan, at: 0)
        invalid.observe(0.4, at: .infinity)
        invalid.observe(0.2, at: 0.01)
        invalid.observe(0.72, at: 0.03)
        XCTAssertEqual(invalid.finish(at: 1), .failure(.tooFast))
        XCTAssertEqual(invalid.finish(at: 0), .failure(.unstable))
        invalid.observe(0.8, at: 100_000)
        XCTAssertEqual(invalid.finish(at: 100_001), .failure(.unstable))
    }

    func testNarrowUsableRangeAndSaturatedTopStillReachFortissimo() throws {
        for (soft, firm) in [(0.32, 0.45), (0.87, 1.0)] {
            let curve = try gesture { self.load($0, from: soft, to: firm) }.get()
            XCTAssertGreaterThanOrEqual(curve.fullPoint - curve.softPoint, PressureCurve.span - 1e-9)
            XCTAssertLessThanOrEqual(curve.full, 1)
            XCTAssertLessThan(curve.level(soft), 0.06)
            XCTAssertGreaterThan(curve.level(firm), 0.88)
        }
    }
}
