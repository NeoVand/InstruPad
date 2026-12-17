import XCTest

@testable import Instrument

final class ExpressionSignalsTests: XCTestCase {
    private let tip = PadFinger(id: 1, x: 0.18, y: 0.42, pressure: 0.68, area: 0.10)
    private let broad = PadFinger(id: 2, x: 0.83, y: 0.65, pressure: 0.77, area: 0.96)

    @MainActor private func settle(_ studio: Studio, from start: Double, frames: Int = 45) {
        for frame in 1...frames {
            studio.lights.sample(studio, at: start + Double(frame) / 60)
        }
    }

    @MainActor private func assertDark(_ studio: Studio, line: UInt = #line) {
        let signal = studio.lights.expression
        for amount in [signal.depth, signal.motion, signal.link, signal.blend] {
            XCTAssertEqual(amount, 0, accuracy: 0.001, line: line)
        }
    }

    @MainActor func testKeyboardChordAndClickPreviewDoNotTriggerNeuralDials() {
        let s = Studio()
        let chord = PlayingKeys.chords[0]
        s.playKey(chord, down: true)
        defer { s.playKey(chord, down: false) }
        s.clicks.preview(2, at: 10)
        settle(s, from: 10, frames: 8)
        XCTAssertGreaterThan(s.lights[.air], 0)
        XCTAssertGreaterThan(s.hits.count, 1)
        assertDark(s)
    }

    @MainActor func testStillFingerShowsDepthAndItsOwnBlendWithoutMotionOrLink() {
        let s = Studio()
        s.touches([tip])
        settle(s, from: 1)
        XCTAssertGreaterThan(s.lights.expression.depth, 0.1)
        XCTAssertEqual(s.lights.expression.blend, 0)
        s.touches([broad])
        settle(s, from: 2)
        XCTAssertGreaterThan(s.lights.expression.blend, 0.2)
        XCTAssertEqual(s.lights.expression.motion, 0)
        XCTAssertEqual(s.lights.expression.link, 0)
        s.neural.areaMix = 0
        settle(s, from: 3, frames: 90)
        XCTAssertEqual(s.lights.expression.blend, 0, accuracy: 0.001)
        XCTAssertGreaterThan(s.lights.expression.depth, 0.1)
        s.touches([])
        settle(s, from: 5, frames: 90)
        assertDark(s)
    }

    @MainActor func testSpreadAndTravelRespondToCouplingAndNeuralBypass() {
        let s = Studio()
        var hand = HandEngine()
        func play(from start: Double) {
            hand.config.settings = s.neural
            for i in 1...90 {
                let t = start + Double(i) / 60
                let moving = PadFinger(id: 1, x: tip.x + 0.025 * sin(8 * .pi * t), y: tip.y, pressure: tip.pressure)
                _ = hand.frame([moving, broad], at: t)
                for (id, hit) in hand.active { s.hits[.finger(id)] = hit }
                s.lights.sample(s, at: t)
            }
        }
        play(from: 0)
        XCTAssertGreaterThan(s.lights.expression.link, 0.1)
        s.neural.coupling = 0
        play(from: 1.5)
        XCTAssertEqual(s.lights.expression.link, 0, accuracy: 0.001)
        XCTAssertGreaterThan(s.lights.expression.motion, 0.05)
        XCTAssertGreaterThan(s.lights.expression.blend, 0.2)
        s.neural.coupling = 1
        s.neural.enabled = false
        play(from: 3)
        assertDark(s)
        s.neural.enabled = true
        s.neural.depth = 0
        play(from: 4.5)
        assertDark(s)
    }

    @MainActor func testSingleRecordedAndSingleLiveFingerDoNotFormASharedHand() {
        let s = Studio()
        var hand = HandEngine()
        s.loop.load([hand.frame([broad], at: 0)], persist: false)
        s.loop.play()
        defer { s.loop.stop() }
        s.touches([tip])
        settle(s, from: 1)
        XCTAssertEqual(s.loop.sounding.count, 1)
        XCTAssertEqual(s.hits.count, 1)
        XCTAssertGreaterThan(s.lights.expression.blend, 0.2)
        XCTAssertEqual(s.lights.expression.link, 0)
        s.touches([])
    }
}
