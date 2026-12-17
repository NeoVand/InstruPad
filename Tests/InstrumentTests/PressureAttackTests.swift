import XCTest

@testable import Instrument

final class PressureAttackTests: XCTestCase {
    private func finger(_ weight: Double, x: Double = 0.5, y: Double = 0.5) -> PadFinger {
        PadFinger(id: 2, x: x, y: y, pressure: weight)
    }

    private func play(
        rate: Int = 120, curve: PressureCurve = .gentle,
        blocked: (Double) -> Bool = { _ in false }, _ contact: (Double) -> PadFinger
    ) -> [(time: Double, velocity: Double)] {
        var tracker = PressureAttack(contact(0), curve: curve, at: 0)
        return (1...(2 * rate)).compactMap { i in
            let t = Double(i) / Double(rate)
            guard let velocity = tracker.update(contact(t), curve: curve, at: t, blocked: blocked(t)) else {
                return nil
            }
            return (t, velocity)
        }
    }

    func testEachReboundStrikesOnceAcrossRatesAndCalibrations() {
        let narrow = PressureCurve(light: 0.27, full: 0.39, sensitivity: 0.13)
        for curve in [PressureCurve.gentle, .balanced, .linear, narrow] {
            for fps in [60, 120, 180, 240] {
                for hz in 4...6 {
                    let hits = play(rate: fps, curve: curve) { t in
                        let travel = 0.47 + 0.39 * cos(2 * .pi * Double(hz) * t)
                        return finger(curve.softPoint + travel * (curve.fullPoint - curve.softPoint))
                    }
                    let info = "\(curve.name), \(fps) fps, \(hz) Hz"
                    XCTAssertEqual(hits.count, hz * 2, info)
                    for (i, hit) in hits.enumerated() {
                        let phase = hit.time * Double(hz) - Double(i)
                        XCTAssertTrue((0.66...0.95).contains(phase), info)
                        XCTAssertTrue(hit.velocity > 0 && hit.velocity <= 1, info)
                    }
                }
            }
        }
    }

    func testAttackReflectsSpeedAndWeightAfterAQuietRest() throws {
        func velocity(riseTime: Double, peak: Double) throws -> Double {
            let hits = play { t in
                if t < 0.15 { return finger(0.80) }
                return finger(0.42 + (peak - 0.42) * unit((t - 1.2) / riseTime))
            }
            XCTAssertEqual(hits.count, 1)
            return try XCTUnwrap(hits.first).velocity
        }
        let fast = try velocity(riseTime: 0.032, peak: 0.94)
        XCTAssertGreaterThan(fast, try velocity(riseTime: 0.110, peak: 0.94) + 0.12)
        XCTAssertGreaterThan(fast, try velocity(riseTime: 0.032, peak: 0.68) + 0.08)
    }

    func testInitialLandingSwellAndShallowTremoloKeepTheOriginalAttack() {
        XCTAssertTrue(play { t in finger(t < 0.4 ? 0.2 : 0.95) }.isEmpty)
        XCTAssertTrue(play { t in finger(0.54 + 0.33 * cos(t * 2 * .pi)) }.isEmpty)
        XCTAssertTrue(play { t in finger(0.56 + 0.11 * sin(t * 14 * .pi)) }.isEmpty)
        XCTAssertTrue(play { t in finger(0.77 + 0.20 * cos(t * 10 * .pi)) }.isEmpty)
        let narrow = PressureCurve(light: 0.27, full: 0.39, sensitivity: 1)
        XCTAssertTrue(play(curve: narrow) { t in finger(0.32 + 0.02 * cos(t * 20 * .pi)) }.isEmpty)
    }

    func testMovementAndSharedClicksCannotReattack() {
        func level(_ t: Double) -> Double { 0.53 + 0.31 * cos(t * 12 * .pi) }
        XCTAssertFalse(play { t in finger(level(t)) }.isEmpty)
        XCTAssertTrue(play { t in finger(level(t), x: 0.25 + t * 0.25) }.isEmpty)
        XCTAssertTrue(play { t in finger(level(t), x: 0.5 + 0.012 * sin(t * 12 * .pi)) }.isEmpty)
        XCTAssertTrue(play { t in finger(level(t), y: 0.5 + 0.020 * cos(t * 12 * .pi)) }.isEmpty)
        XCTAssertTrue(play(blocked: { $0 < 0.125 }) { t in finger(t < 0.05 || t > 0.14 ? 0.9 : 0.2) }.isEmpty)
        XCTAssertTrue(
            play { t in
                var f = finger(level(t))
                f.unexpandedLoad = 0.42
                return f
            }.isEmpty)
        XCTAssertTrue(
            play { t in
                var f = finger(level(t))
                if f.pressure > 0.57 { f.pressureStage = 1 }
                return f
            }.isEmpty)
    }

    func testDropoutsGlitchesAndFastBounceDoNotFireTwice() {
        XCTAssertTrue(play { t in finger(abs(t - 0.25) < 0.001 ? 0.27 : 0.85) }.isEmpty)
        XCTAssertTrue(play { t in finger(t < 0.25 || abs(t - 0.5) < 0.001 ? 0.85 : 0.27) }.isEmpty)
        let hits = play { t in
            let valley = (0.20...0.24).contains(t) || (0.27...0.31).contains(t)
            return finger(valley ? 0.24 : 0.86)
        }
        XCTAssertEqual(hits.count, 1)
        for discontinuity in [0.0, -0.01, 0.20] {
            var tracker = PressureAttack(finger(0.80), curve: .gentle, at: 0)
            for i in 1...20 {
                let f = finger(i < 15 ? 0.80 : 0.35)
                XCTAssertNil(tracker.update(f, curve: .gentle, at: Double(i) / 100, blocked: false))
            }
            for i in 0...6 {
                let t = 0.20 + discontinuity + (discontinuity == 0 ? 0 : Double(i) * 0.01)
                XCTAssertNil(tracker.update(finger(0.80), curve: .gentle, at: t, blocked: false))
            }
        }
    }
}
