import Foundation
import XCTest

@testable import Instrument

final class MotionLFOTests: XCTestCase {
    private func finger(_ offset: Double, vertical: Bool = false, pressure: Double = 0.66) -> PadFinger {
        PadFinger(id: 1, x: vertical ? 0.5 : 0.5 + offset, y: vertical ? 0.5 + offset / 0.63 : 0.5,
                  pressure: pressure)
    }

    private func waves(
        _ settings: NeuralSettings = NeuralSettings(), fps: Int = 120, _ position: (Double) -> PadFinger
    ) -> [MotionWave?] {
        var osc = MotionLFO(position(0), at: 0)
        return (0...3 * fps).map { i in
            let t = Double(i) / Double(fps)
            return osc.advance(position(t), at: t, settings: settings)
        }
    }

    func testFollowsHandRateAndRhythmRatiosWithContinuousPhase() throws {
        for rate in [60, 120, 180] {
            for (hz, vertical) in [(1.25, true), (4.0, false), (7.0, true), (10.0, false)] {
                for ratio in MotionRate.allCases {
                    var s = NeuralSettings()
                    s.lfoRate = ratio
                    let frames = waves(s, fps: rate) { t in
                        self.finger(0.016 * sin(2 * Double.pi * hz * t), vertical: vertical)
                    }.suffix(rate)
                    let steady = frames.compactMap { $0 }
                    XCTAssertEqual(steady.count, rate)
                    let speed = steady.map { $0.hz }.sorted()
                    let target = min(14, hz * ratio.factor)
                    XCTAssertEqual(Double(try XCTUnwrap(speed.dropFirst(rate / 2).first)), target,
                                   accuracy: target * 0.065, "\(hz) Hz at \(rate) fps, ×\(ratio.factor)")
                    var turns = 0.0
                    for (a, b) in zip(steady, steady.dropFirst()) {
                        let dot = a.wave * b.wave + a.quadrature * b.quadrature
                        let cross = a.quadrature * b.wave - a.wave * b.quadrature
                        let delta = Double(atan2(cross, dot)) / (2 * .pi)
                        XCTAssertGreaterThan(delta, 0)
                        XCTAssertLessThanOrEqual(delta, 14.01 / Double(rate))
                        turns += delta
                    }
                    XCTAssertEqual(turns, target * Double(rate - 1) / Double(rate), accuracy: target * 0.08)
                }
            }
        }
    }

    func testControlsWidthAndReleaseWhileHoldingStill() throws {
        var s = NeuralSettings()
        s.lfoRelease = 0.6
        func sample(_ radius: Double) -> [MotionWave?] {
            waves(s) { t in self.finger(radius * sin(8 * Double.pi * min(t, 2))) }
        }
        let trace = sample(0.020)
        let narrow = sample(0.004)
        XCTAssertGreaterThan(try XCTUnwrap(trace[230]).depth, try XCTUnwrap(narrow[230]).depth + 0.29)
        let tail = try trace[254...296].map { try XCTUnwrap($0) }
        XCTAssertTrue(zip(tail, tail.dropFirst()).allSatisfy { $0.depth >= $1.depth })
        XCTAssertGreaterThan(tail.map(\.wave).max()!, 0.15)
        XCTAssertLessThan(tail.map(\.wave).min()!, -0.15)
        XCTAssertNil(trace[330])
        XCTAssertNil(trace.last!)
    }

    func testIrregularUpdatesAndInterleavedPressureReportsPreserveTempo() throws {
        let s = NeuralSettings()
        var osc = MotionLFO(finger(0), at: 0)
        var turns = 0.0
        var previous: MotionWave?
        var time = 0.0
        for i in 0...360 {
            time += (1 + 0.21 * sin(2.54 * Double(i))) / 120
            if i % 16 == 6 { continue }
            let f = finger(0.014 * sin(2 * Double.pi * time * 6))
            let wave = osc.advance(f, at: time, settings: s)
            if i % 3 == 0 { _ = osc.advance(f, at: time + 0.002, settings: s) }
            guard time >= 1 else { continue }
            let b = try XCTUnwrap(wave)
            if let a = previous {
                let angle = atan2(a.quadrature * b.wave - a.wave * b.quadrature,
                                  a.wave * b.wave + a.quadrature * b.quadrature)
                turns += Double(angle) / (2 * Double.pi)
            }
            previous = b
        }
        XCTAssertEqual(turns, 12, accuracy: 0.2)
    }

    func testPressureShakesJitterAndSimpleOutAndBackDoNotStartMotionOscillator() {
        let pressure = waves { t in self.finger(0, pressure: 0.69 + 0.19 * sin(t * 34)) }
        let jitter = waves { t in self.finger(0.0014 * sin(45 * t)) }
        let pull = waves { t in self.finger(0.16 * max(0, 1 - abs(t - 1.3) * 2)) }
        let turn = waves { t in self.finger(0.020 * max(0, 1 - abs(t - 1.3) * 5)) }
        XCTAssertTrue((pressure + jitter + pull + turn).allSatisfy { $0 == nil })
        for i in 0...3 {
            var s = NeuralSettings()
            if i == 0 { s.motion = 0 }
            if i == 1 { s.lfoAmount = 0 }
            if i == 2 { s.enabled = false }
            if i == 3 { s.depth = 0 }
            XCTAssertTrue(waves(s) { t in self.finger(0.015 * sin(32 * t)) }.allSatisfy { $0 == nil })
        }
    }

    func testRoutingKeepsPitchAndPressureIndependentAndCrossesMidiOnlyWhenSelected() throws {
        for route in MotionRoute.allCases {
            var hand = HandEngine()
            hand.config.settings.lfoRoute = route
            for i in 0...147 {
                let t = Double(i) / 120
                _ = hand.frame([finger(0.017 * sin(10 * .pi * t))], at: t)
            }
            var hit = try XCTUnwrap(hand.active[1])
            XCTAssertEqual(hit.pitch, hit.soundingPitch)
            XCTAssertNil(hit.strikes)
            let c = try XCTUnwrap(hit.neural?.color)
            XCTAssertEqual(c.motionTone != 0, route == .flow || route == .tone)
            XCTAssertEqual(c.motionPan != 0, route == .flow || route == .pan)
            XCTAssertEqual(c.motionPulse != 0, route == .pulse)
            let modulated = hit.mpeExpression(useModel: true)
            let raw = hit.mpeExpression(useModel: false)
            hit.neural?.articulation?.lfo = nil
            let neutral = hit.mpeExpression(useModel: true)
            XCTAssertEqual(raw.pressure, hit.mpeExpression(useModel: false).pressure)
            XCTAssertEqual(raw.timbre, hit.mpeExpression(useModel: false).timbre)
            XCTAssertEqual(modulated.pressure != neutral.pressure, route == .pulse)
            XCTAssertEqual(modulated.timbre != neutral.timbre, route == .flow || route == .tone)
        }
    }

    func testEachFingerHasItsOwnClockAndReusingAnIDClearsIt() throws {
        var hand = HandEngine()
        for i in 0...238 {
            let time = Double(i) / 120
            let a = finger(0.012 * sin(time * 8 * .pi))
            let b = PadFinger(id: 2, x: 0.71, y: 0.5 + 0.04 * sin(time * 12 * .pi), pressure: 0.64)
            let c = PadFinger(id: 3, x: 0.21, y: 0.63, pressure: 0.78)
            _ = hand.frame(i % 2 == 0 ? [a, b, c] : [b, c, a], at: time)
        }
        XCTAssertEqual(try XCTUnwrap(hand.active[1]?.neural?.articulation?.lfo?.hz), 4, accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(hand.active[2]?.neural?.articulation?.lfo?.hz), 6, accuracy: 0.05)
        XCTAssertNil(hand.active[3]?.neural?.articulation?.lfo)
        _ = hand.frame([], at: 2)
        _ = hand.frame([finger(0)], at: 2.01)
        XCTAssertNil(hand.active[1]?.neural?.articulation?.lfo)
    }

    func testSavedSettingsAndLegacyTakes() throws {
        let decoder = JSONDecoder()
        let old = try decoder.decode(
            NeuralSettings.self,
            from: Data(#"{"enabled":true,"depth":0.9,"profile":"Tide","motion":0.58,"coupling":0.86}"#.utf8))
        XCTAssertEqual(old.lfoRoute, .flow)
        XCTAssertEqual(old.vibratoCents, 0)
        var new = old
        new.lfoAmount = 0.5
        new.lfoRate = .half
        new.lfoRoute = .pulse
        new.lfoRelease = 1.2
        XCTAssertEqual(try decoder.decode(NeuralSettings.self, from: JSONEncoder().encode(new)), new)
        let previous = Data(#"{"bloom":0.21,"stroke":0.1,"tremolo":0,"pulse":0.5,"hz":0,"vibratoCents":16}"#.utf8)
        let saved = try decoder.decode(Articulation.self, from: previous)
        XCTAssertEqual(saved.vibratoCents, 16)
        XCTAssertNil(saved.lfo)
    }
}
