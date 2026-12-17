import Resonator
import XCTest

@testable import Instrument

final class ArticulationTests: XCTestCase {
    typealias Signal = (Double) -> PadFinger
    private func trace(
        _ seconds: Double, rate: Int = 120, settings: NeuralSettings = NeuralSettings(),
        mode: MotionMode = .vibrato, _ signal: Signal
    ) -> [NeuralTone] {
        var model = GestureModel()
        return (0...Int(seconds * Double(rate))).map { i in
            let time = Double(i) / Double(rate)
            let f = signal(time)
            return model.predict([f], at: time, settings: settings, mode: mode)[f.id]!
        }
    }

    func testLatePressDoesNotInheritTimeSpentResting() throws {
        var model = GestureModel()
        var f = PadFinger(id: 1, x: 0.5, y: 0.5, pressure: 0.18)
        let settings = NeuralSettings()
        _ = model.predict([f], at: 0, settings: settings)
        f.pressure = 0.96
        let onset = try XCTUnwrap(model.predict([f], at: 10, settings: settings)[1])
        XCTAssertLessThan(onset.color.bloom, 0.01)
        let firm = try XCTUnwrap(model.predict([f], at: 12, settings: settings)[1])
        XCTAssertGreaterThan(firm.color.bloom, 0.98)
    }

    func testPressureNeedsTimeAndReleases() {
        let steady = trace(2.8) { t in
            PadFinger(id: 1, x: 0.5, y: 0.48, pressure: t < 1.8 ? 0.93 : 0.20, area: 0.4)
        }
        XCTAssertEqual(steady.first!.color.bloom, 0)
        XCTAssertLessThan(steady[18].color.bloom, 0.06)
        XCTAssertGreaterThan(steady[84].color.bloom, 0.53)
        XCTAssertGreaterThan(steady[174].color.bloom, 0.98)
        XCTAssertLessThan(steady.last!.color.bloom, 0.06)
        XCTAssertTrue(steady.allSatisfy { $0.color.tremolo == 0 && $0.color.speed == 0 })
        var slow = NeuralSettings()
        slow.riseSeconds = 2.5
        let slower = trace(2.6, settings: slow) { _ in PadFinger(id: 1, x: 0.5, y: 0.48, pressure: 0.93, area: 0.4) }
        let a = steady[174].color
        let b = slower[174].color
        XCTAssertLessThan(b.bloom, 0.7)
        XCTAssertGreaterThan(a.h2 + a.h3 + a.h4, b.h2 + b.h3 + b.h4 + 0.14)
        XCTAssertGreaterThan(slower.last!.color.bloom, 0.99)
    }

    func testSpeedOpensHighPartialsButDoesNotEarnPressure() {
        let still = trace(0.33) { _ in PadFinger(id: 1, x: 0.5, y: 0.5, pressure: 0.25) }.last!.color
        let sweep = trace(0.33) { t in PadFinger(id: 1, x: 0.5, y: 0.012 + t * 1.5, pressure: 0.25) }.last!.color
        XCTAssertEqual(sweep.bloom, 0)
        XCTAssertEqual(sweep.tremolo, 0)
        XCTAssertGreaterThan(sweep.speed, 0.8)
        XCTAssertGreaterThan(
            sweep.h5 + sweep.h6 + sweep.h7 + sweep.h8, still.h5 + still.h6 + still.h7 + still.h8 + 0.19)
    }

    func testFollowsActualBackAndForthAtThreeRatesAndSettles() {
        for sampleRate in [60, 120, 180] {
            for hz in [3.0, 6.0, 10.0] {
                for axis in 0..<3 {
                    let frames = trace(1.35, rate: sampleRate, mode: .tremolo) { t in
                        let osc = t < 1.05 ? sin(2 * Double.pi * hz * t) : 0
                        return PadFinger(
                            id: 1, x: 0.5 + (axis == 0 ? 0.014 * osc : 0),
                            y: 0.5 + (axis == 1 ? 0.036 * osc : 0), pressure: 0.56 + (axis == 2 ? 0.11 * osc : 0))
                    }
                    let mid = frames[(sampleRate / 2)..<sampleRate]
                    let context = "Axis \(axis), \(sampleRate) Hz input, \(hz) Hz tremolo"
                    XCTAssertGreaterThan(mid.map { $0.color.tremolo }.max()!, 0.8, context)
                    XCTAssertGreaterThan(mid.map { $0.color.pulse }.max()!, 0.90, context)
                    XCTAssertLessThan(mid.map { $0.color.pulse }.min()!, 0.10, context)
                    let estimate = mid.compactMap { $0.articulation?.hz }.sorted()
                    XCTAssertEqual(Double(estimate[estimate.count / 2]), hz, accuracy: hz * 0.12, context)
                    XCTAssertEqual(frames.last!.color.tremolo, 0, context)
                }
            }
        }
    }

    func testRejectsMicroJitterSlowRocksAndSingleReversal() {
        for (amplitude, hz) in [(0.001, 7.0), (0.02, 1.0), (0.0, 0.0)] {
            let tones = trace(1.6) { t in
                PadFinger(id: 1, x: 0.5 + amplitude * sin(2 * Double.pi * hz * t), y: 0.5, pressure: 0.42)
            }
            XCTAssertTrue(tones.allSatisfy { $0.color.tremolo == 0 })
            XCTAssertTrue(tones.allSatisfy { ($0.articulation?.vibratoCents ?? 0) == 0 })
        }
        let swipe = trace(0.30) { t in PadFinger(id: 1, x: 0.27 + abs(t - 0.15) * 3, y: 0.5, pressure: 0.56) }
        XCTAssertTrue(swipe.allSatisfy { $0.color.tremolo == 0 })
        XCTAssertTrue(swipe.allSatisfy { ($0.articulation?.vibratoCents ?? 0) == 0 })
    }

    func testIndependentFingerAndLoopCompatibility() throws {
        var hand = HandEngine()
        hand.config.settings.vibratoCents = 36
        let stationary = PadFinger(id: 1, x: 0.3, y: 0.6, pressure: 0.98)
        for i in 0...200 {
            let time = Double(i) / 120
            let stroke = PadFinger(id: 2, x: 0.5 + 0.016 * sin(time * 12 * Double.pi), y: 0.49, pressure: 0.22)
            _ = hand.frame([stationary, stroke], at: time)
        }
        let a = try XCTUnwrap(hand.active[1]?.neural)
        let b = try XCTUnwrap(hand.active[2]?.neural)
        XCTAssertEqual(a.color.bloom, 1)
        XCTAssertEqual(a.color.tremolo, 0)
        XCTAssertEqual(a.articulation?.vibratoMix ?? 0, 0)
        XCTAssertEqual(b.color.tremolo, 0)
        XCTAssertGreaterThan(b.articulation?.vibratoMix ?? 0, 0.8)
        XCTAssertEqual(b.color.bloom, 0)
        let data = try JSONEncoder().encode(b)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "articulation")
        let legacy = try JSONDecoder().decode(NeuralTone.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(legacy.color.speed, 0)
        XCTAssertEqual(legacy.color.tremolo, 0)
        XCTAssertEqual(legacy.color.bloom, 0)
        let settings = try JSONDecoder().decode(
            NeuralSettings.self,
            from: Data(#"{"profile":"Tide","enabled":true,"motion":0.58,"depth":0.9,"coupling":0.86}"#.utf8))
        XCTAssertEqual(settings.riseSeconds, 1.3)
        XCTAssertEqual(settings.vibratoCents, NeuralSettings().vibratoCents)
        _ = hand.frame([], at: 2.0)
        _ = hand.frame([stationary], at: 2.02)
        XCTAssertEqual(hand.active[1]?.neural?.color.bloom, 0)
    }
}

extension ArticulationTests {
    func testHoldAllowsWideStrokesWithoutLosingTempoAndReturnsToPitchMap() throws {
        var engine = HandEngine()
        engine.config.pitchHeld = true
        let map = engine.config.map
        for i in 0...120 {
            let t = Double(i) / 120.0
            let stroke = PadFinger(id: 2, x: 0.5 + 0.15 * sin(t * 10 * Double.pi), y: 0.54, pressure: 0.46)
            let event = try XCTUnwrap(engine.frame([stroke], at: t).first)
            XCTAssertEqual(event.hit.pitch, Double(map.pitch(5)))
            XCTAssertNil(event.hit.strikes)
        }
        let tone = try XCTUnwrap(engine.active[2]?.neural)
        XCTAssertGreaterThan(tone.color.tremolo, 0.8)
        XCTAssertEqual(Double(tone.articulation?.hz ?? 0), 5, accuracy: 0.25)
        engine.config.pitchHeld = false
        let next = try XCTUnwrap(
            engine.frame([PadFinger(id: 2, x: map.center(8), y: 0.54, pressure: 0.46)], at: 1.02).first)
        XCTAssertEqual(next.hit.pitch, Double(map.pitch(8)))
    }

    func testTremoloDepthZeroWithConstantPressureKeepsSpeed() {
        var settings = NeuralSettings()
        settings.tremoloAmount = 0
        let steady = trace(1.5, settings: settings, mode: .tremolo) { t in
            PadFinger(id: 1, x: 0.5, y: 0.5 + 0.08 * sin(t * 12 * Double.pi), pressure: 0.32)
        }
        XCTAssertTrue(steady.allSatisfy { $0.color.tremolo == 0 })
        XCTAssertGreaterThan(steady.last!.color.speed, 0.8)
    }
}
