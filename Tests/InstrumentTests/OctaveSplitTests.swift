import Foundation
import XCTest

@testable import Instrument

final class OctaveSplitTests: XCTestCase {
    private func finger(_ y: Double, id: Int = 1, x: Double = 0.5, pressure: Double = 0.68) -> PadFinger {
        PadFinger(id: id, x: x, y: y, pressure: pressure)
    }

    func testSameLanePlaysIndependentOctavesWithBothSensorPaths() throws {
        for enhanced in [false, true] {
            var pad = PadExpression(enhanced: enhanced)
            var engine = HandEngine()
            engine.config.splitOctaves = true
            let base = Double(engine.config.map.pitch(5))
            let frame = try XCTUnwrap(pad.update([finger(0.50, id: 2), finger(0.499)]))
            _ = engine.frame(frame, at: 0)
            let low = try XCTUnwrap(engine.active[1])
            let high = try XCTUnwrap(engine.active[2])
            XCTAssertEqual(low.pitch, base)
            XCTAssertEqual(high.pitch, base + 12)
            XCTAssertNotEqual(low.id, high.id)

            let moved = try XCTUnwrap(pad.update([finger(0.54), finger(0.46, id: 2)]))
            _ = engine.frame(moved, at: 0.02)
            let stillLow = try XCTUnwrap(engine.active[1])
            let stillHigh = try XCTUnwrap(engine.active[2])
            XCTAssertEqual(stillLow.upperRow, false)
            XCTAssertEqual(stillHigh.upperRow, true)
            XCTAssertEqual(stillLow.mpeExpression(route: .slide).timbre, 0.54)
            XCTAssertEqual(stillHigh.mpeExpression(route: .slide).timbre, 0.46)

            let lifted = try XCTUnwrap(pad.update([finger(0.53)]))
            let events = engine.frame(lifted, at: 0.04)
            XCTAssertEqual(events.filter { $0.kind == .off }.map { $0.hit.id }, [high.id])
            XCTAssertEqual(engine.active[1]?.id, low.id)
            XCTAssertEqual(engine.active[1]?.pitch, low.pitch)
        }
    }

    func testCrossingRearticulatesPlucksOnceAndLeavesTheCenterStable() throws {
        for mode in PitchMode.allCases {
            for shift in [false, true] {
                var hand = HandEngine()
                hand.config.map.mode = mode
                hand.config.free = shift
                hand.config.splitOctaves = true
                hand.config.layers = [Layer(18, 0.7), Layer(4, 0.4)]
                let start = try XCTUnwrap(hand.frame([finger(0.30)], at: 0).first)
                let path = [0.51, 0.55, 0.56, 0.49, 0.53, 0.45, 0.44, 0.51]
                for (i, y) in path.enumerated() {
                    let event = try XCTUnwrap(hand.frame([finger(y)], at: Double(i + 1) / 60).first)
                    let above = (2...5).contains(i)
                    XCTAssertEqual(event.kind, .move)
                    XCTAssertEqual(event.hit.id, start.hit.id)
                    XCTAssertEqual(event.hit.upperRow, above)
                    XCTAssertEqual(event.hit.pitch, start.hit.pitch + (above ? 12 : 0), accuracy: 1e-8)
                    XCTAssertEqual((event.hit.strikes ?? 0) & 1, (i == 2 || i == 6) ? 1 : 0, mode.rawValue)
                }
            }
        }
    }

    func testUpperRowTracksHorizontalExpressionExactlyAnOctaveAboveSingleRow() throws {
        for mode in PitchMode.allCases {
            var single = HandEngine()
            single.config.map = Keymap(root: 11, octave: 1, scale: .harmonic, mode: mode)
            var split = single
            split.config.splitOctaves = true
            for (i, x) in [0.04, 0.17, 0.23, 0.49, 0.77, 0.93, 0.74].enumerated() {
                let input = [finger(0.80, x: x)]
                let lower = try XCTUnwrap(single.frame(input, at: Double(i) * 0.08).first?.hit)
                let upper = try XCTUnwrap(split.frame(input, at: Double(i) * 0.08).first?.hit)
                XCTAssertNil(lower.upperRow)
                XCTAssertEqual(upper.upperRow, true)
                XCTAssertEqual(upper.pitch - lower.pitch, 12, accuracy: 1e-8)
                XCTAssertEqual(upper.slide, lower.slide)
            }
        }
    }

    func testPitchHoldAndDeepPullProtectTheRegister() throws {
        var hand = HandEngine()
        hand.config.splitOctaves = true
        let start = try XCTUnwrap(hand.frame([finger(0.74)], at: 0).first?.hit)
        hand.config.pitchHeld = true
        let held = try XCTUnwrap(hand.frame([finger(0.16)], at: 0.04).first?.hit)
        XCTAssertEqual(held.pitch, start.pitch)
        XCTAssertEqual(held.upperRow, true)
        XCTAssertEqual(held.slide, 0.16)
        hand.config.pitchHeld = false
        let lower = try XCTUnwrap(hand.frame([finger(0.16)], at: 0.08).first?.hit)
        XCTAssertEqual(lower.pitch, start.pitch - 12)
        var deep = finger(0.16)
        deep.pressureStage = 2
        deep.deepPress = 1
        _ = hand.frame([deep], at: 0.12)
        let pull = PadFinger(id: 1, x: 0.58, y: 0.84, pressure: 0.80, deepPress: 1, pressureStage: 2)
        let anchored = try XCTUnwrap(hand.frame([pull], at: 0.15).first?.hit)
        XCTAssertNotNil(anchored.neural?.stretchCents)
        XCTAssertEqual(anchored.upperRow, false)
        XCTAssertEqual(anchored.pitch, lower.pitch)
        XCTAssertNil(anchored.strikes)
    }

    func testPressureAccentCoincidingWithCrossingDoesNotDoubleStrike() throws {
        var hand = HandEngine()
        hand.config.map.mode = .glide
        hand.config.layers = [Layer(5, 0.7)]
        hand.config.splitOctaves = true
        hand.config.settings.pressureRepeats.enabled = true
        var control = hand
        var switched = false
        var accents = 0
        for i in 0...120 {
            let t = Double(i) / 120
            let z = 0.65 + 0.25 * cos(8 * .pi * t)
            let pulse = try XCTUnwrap(control.frame([finger(0.30, pressure: z)], at: t).first)
            let crossing = !switched && pulse.repeatAttack
            if crossing { switched = true }
            let event = try XCTUnwrap(hand.frame([finger(switched ? 0.70 : 0.30, pressure: z)], at: t).first)
            if crossing {
                XCTAssertEqual(event.hit.strikes, 1)
                XCTAssertFalse(event.repeatAttack)
                XCTAssertEqual(event.hit.upperRow, true)
            }
            if event.repeatAttack { accents += 1 }
        }
        XCTAssertTrue(switched)
        XCTAssertGreaterThan(accents, 0, "Subsequent pressure repeats should remain playable")
    }

    func testLiveToggleRetunesMouseWithoutMovingMacKeysOrChord() throws {
        let s = Studio()
        defer { s.panic() }
        XCTAssertFalse(s.splitOctaves)
        let key = PlayingKeys.notes[5]
        let chord = PlayingKeys.chords[0]
        s.playKey(key, down: true)
        s.playKey(chord, down: true)
        s.contact(.mouse, x: 0.5, y: 0.76, pressure: 0.63)
        let original = try XCTUnwrap(s.hits[.mouse])
        let keyboard = s.hits.filter { $0.key != .mouse }
        XCTAssertEqual(keyboard.count, s.keymap.chord(0).count + 1)
        XCTAssertNil(original.upperRow)
        s.splitOctaves = true
        let upper = try XCTUnwrap(s.hits[.mouse])
        XCTAssertEqual(upper.id, original.id)
        XCTAssertEqual(upper.pitch, original.pitch + 12)
        for (code, hit) in keyboard {
            XCTAssertEqual(s.hits[code]?.pitch, hit.pitch)
            XCTAssertEqual(s.hits[code]?.id, hit.id)
            XCTAssertNil(s.hits[code]?.upperRow)
        }
        s.splitOctaves = false
        XCTAssertEqual(s.hits[.mouse]?.pitch, original.pitch)
        XCTAssertNil(s.hits[.mouse]?.upperRow)
    }

    func testRecordedRowsSurviveRevoicingAndOldSingleRowHitsStillDecode() throws {
        var hand = HandEngine()
        let input = [finger(0.76)]
        let original = try XCTUnwrap(hand.frame(input, at: 0).first?.hit)
        let old = try JSONEncoder().encode(original)
        XCTAssertNil(try JSONDecoder().decode(Hit.self, from: old).upperRow)
        _ = hand.reset()
        hand.config.splitOctaves = true
        var take = hand.frame(input, at: 1)
        take += hand.frame([finger(0.47)], at: 1.10)
        take += hand.frame([finger(0.20)], at: 1.20)
        take += hand.frame([], at: 1.30)
        for i in take.indices { take[i].beat = Double(i) / 4 }
        let bytes = try PropertyListEncoder().encode(take)
        let decoded = try PropertyListDecoder().decode([BeatEvent].self, from: bytes)
        let s = Studio()
        s.loop.load([decoded], persist: false)
        let expected = [original.pitch + 12, original.pitch + 12, original.pitch, original.pitch]
        XCTAssertEqual(s.loop.score.map { $0.hit.pitch }, expected)
        XCTAssertEqual(s.loop.score.compactMap { $0.hit.upperRow }, [true, true, false, false])
        s.splitOctaves = true
        XCTAssertEqual(s.loop.score.map { $0.hit.pitch }, expected)
        s.loop.revoice(Keymap(root: hand.config.map.root + 2))
        XCTAssertEqual(s.loop.score.map { $0.hit.pitch }, expected.map { $0 + 2 })
    }
}
