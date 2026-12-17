import XCTest

@testable import Instrument

final class MotionDisplayTests: XCTestCase {
    func testLandingAndReleaseOpenAndCloseFoldsWithoutAStep() {
        let spectrum = SIMD8<Float>(0, 1, 0, 1, 0, 1, 0, 1)
        var filter = MotionDisplayFilter()
        var frame = MotionDisplay()
        let dt = 1.0 / 60
        let idle = frame.radii
        frame = filter.sample(spectrum, wave: nil, elapsed: dt)
        XCTAssertLessThan(idle[0] - frame.radii[0], 0.04)
        XCTAssertGreaterThan(idle[0], frame.radii[0])
        for _ in 1...36 {
            let before = frame.radii[0]
            frame = filter.sample(spectrum, wave: nil, elapsed: dt)
            XCTAssertLessThanOrEqual(frame.radii[0], before)
            XCTAssertLessThan(before - frame.radii[0], 0.095)
            XCTAssertEqual(frame.light, .zero)
            XCTAssertEqual(frame.reading, 0)
        }
        XCTAssertEqual(frame.radii[0], 0)
        XCTAssertEqual(frame.radii[1], 1)
        frame = filter.sample(nil, wave: nil, elapsed: dt)
        XCTAssertLessThan(frame.radii[0], 0.025)
        for _ in 1...60 {
            frame = filter.sample(nil, wave: nil, elapsed: dt)
        }
        XCTAssertEqual(frame, MotionDisplay())
    }

    func testPhaseAndRateFollowAtDifferentDisplayCadences() {
        for fps in [30, 60, 120] {
            var filter = MotionDisplayFilter()
            var last = SIMD2<Double>.zero
            var turns = 0.0
            for i in 0...fps {
                let phase = 2 * Double.pi * 6 * Double(i) / Double(fps)
                let wave = MotionWave(
                    route: .flow, hz: 6, depth: 1, wave: Float(sin(phase)), quadrature: Float(cos(phase)))
                let frame = filter.sample(nil, wave: wave, elapsed: 1.0 / Double(fps))
                if i > fps / 2 {
                    XCTAssertEqual(frame.hz, 6)
                    XCTAssertEqual(frame.reading, 1)
                    let light = frame.light
                    turns +=
                        atan2(last.x * light.y - last.y * light.x, last.x * light.x + last.y * light.y)
                        / (2 * .pi)
                }
                last = frame.light
            }
            XCTAssertEqual(turns, 3, accuracy: 0.001)
            let lift = filter.sample(nil, wave: nil, elapsed: 1.0 / Double(fps))
            XCTAssertGreaterThan(lift.reading, 0.75)
            XCTAssertGreaterThan(hypot(lift.light.x, lift.light.y), 0.3)
        }
    }

    @MainActor func testSmallDepthDifferencesDoNotFlickerBetweenFingers() {
        let s = Studio()
        func note(_ id: Int, hz: Float, depth: Float) -> Hit {
            let wave = MotionWave(route: .flow, hz: hz, depth: depth, wave: depth, quadrature: 0)
            let art = Articulation(bloom: 0, stroke: 0, tremolo: 0, pulse: 0, hz: 0, lfo: wave)
            let tone = NeuralTone(values: .init(repeating: 0.5), speed: 0, area: 0.1, deep: 0, articulation: art)
            return Hit(id: id, pitch: 60, velocity: 0.5, pressure: 0.6, slide: 0.5, x: 0.43, layers: [], neural: tone)
        }
        s.hits[.finger(1)] = note(1, hz: 4, depth: 0.5)
        s.lights.sample(s, at: 1)
        s.hits[.finger(2)] = note(2, hz: 8, depth: 0.52)
        for i in 1...30 {
            s.lights.sample(s, at: 1 + Double(i) / 60)
            XCTAssertEqual(s.lights.motion.hz, 4)
        }
        s.hits[.finger(2)] = note(2, hz: 8, depth: 0.75)
        s.lights.sample(s, at: 1 + 31.0 / 60)
        XCTAssertGreaterThan(s.lights.motion.hz, 4)
        XCTAssertLessThan(s.lights.motion.hz, 5)
        for i in 32...60 { s.lights.sample(s, at: 1 + Double(i) / 60) }
        XCTAssertEqual(s.lights.motion.hz, 8)
    }

    func testModulationStartsGentlyAndReachesItsOriginalDepthOnTime() throws {
        var settings = NeuralSettings()
        settings.lfoAmount = 1
        settings.motion = 1
        for fps in [60, 120, 180] {
            func contact(_ t: Double) -> PadFinger {
                PadFinger(id: 1, x: 0.5 + 0.02 * sin(10 * .pi * t), y: 0.5, pressure: 0.8)
            }
            var lfo = MotionLFO(contact(0), at: 0)
            let waves = (1...fps).compactMap { i in
                let t = Double(i) / Double(fps)
                return lfo.advance(contact(t), at: t, settings: settings)
            }
            let first = try XCTUnwrap(waves.first)
            XCTAssertGreaterThan(first.depth, 0)
            XCTAssertLessThan(first.depth, 0.15)
            XCTAssertGreaterThan(try XCTUnwrap(waves.dropFirst(fps / 10).first).depth, 0.90)
            XCTAssertEqual(try XCTUnwrap(waves.last).depth, 1, accuracy: 0.001)
        }
    }
}
