import Foundation
import XCTest

@testable import Instrument

final class FingerVibratoTests: XCTestCase {
    // Direct finger vibrato is a deliberate opt-in alongside the motion LFO.
    private static var vibrato: HandConfig {
        var config = HandConfig()
        config.settings.vibratoCents = 36
        return config
    }
    /// Keep the sensor cadence independent of the frame rate of the display.
    private func play(
        _ config: HandConfig = FingerVibratoTests.vibrato, rate: Int = 120, _ finger: (Double) -> PadFinger
    ) throws -> [Hit] {
        var hand = HandEngine()
        hand.config = config
        return try (0...2 * rate).map { i in
            let t = Double(i) / Double(rate)
            let events = hand.frame([finger(t)], at: t)
            XCTAssertEqual(events.count, 1)
            let event = try XCTUnwrap(events.first)
            XCTAssertEqual(event.kind, i == 0 ? .on : .move)
            return event.hit
        }
    }

    func testPitchTracksTheFingerAndReturnsToTuneWhenMotionStops() throws {
        for (rate, hz) in [(60, 3.0), (120, 6.0), (180, 10.0)] {
            for vertical in [false, true] {
                let hits = try play(rate: rate) { t in
                    // Freeze at the crest to distinguish release from merely crossing zero.
                    let wave = sin(2 * Double.pi * hz * max(0, min(t - 0.25, 1 + 0.25 / hz)))
                    return PadFinger(
                        id: 1, x: 0.5 + (vertical ? 0 : 0.009 * wave),
                        y: 0.5 + (vertical ? 0.014 * wave : 0), pressure: 0.6)
                }
                let context = "\(hz) Hz, vertical = \(vertical)"
                let middle = hits[(rate * 3 / 4)..<(rate * 5 / 4)]
                let cents = middle.map { ($0.soundingPitch - $0.pitch) * 100 }
                let offsets = middle.map { (vertical ? $0.slide : $0.x) - 0.5 }
                XCTAssertGreaterThan(cents.max()!, 2, context)
                XCTAssertLessThan(cents.min()!, -2, context)
                // The actual direction of the stroke must set pitch.
                let aligned = zip(offsets, cents).filter { $0 * $1 > 0 }
                XCTAssertGreaterThan(aligned.count, cents.count * 3 / 4, context)
                XCTAssertTrue(hits.allSatisfy { $0.neural?.color.tremolo == 0 }, context)
                XCTAssertTrue(hits.suffix(rate / 3).allSatisfy { abs($0.soundingPitch - $0.pitch) < 0.005 }, context)
            }
        }
    }

    func testStoppingAtLowExtremeNeverKicksSharpAsTheCenterExpires() throws {
        // At the final trough the disappearing center must not fall back to x = 0.
        let hits = try play { t in
            let wave = sin(12 * Double.pi * min(t, 1.125))
            return PadFinger(id: 1, x: 0.5 + 0.014 * wave, y: 0.5, pressure: 0.6)
        }
        let resting = hits[135...]
        XCTAssertLessThan(hits[135].soundingPitch, hits[135].pitch - 0.05)
        XCTAssertTrue(resting.allSatisfy { $0.soundingPitch <= $0.pitch + 0.001 })
        XCTAssertEqual(hits.last!.soundingPitch, hits.last!.pitch, accuracy: 0.001)
    }

    func testLandingAtLaneEdgeKeepsOneNoteThenLetsGoForSlide() throws {
        for mode in [PitchMode.guided, .snap] {
            for neural in [true, false] {
                var config = Self.vibrato
                config.map.mode = mode
                config.settings.enabled = neural
                let start = 5 / Double(config.map.count) - 0.0001
                let hits = try play(config) { t in
                    let x = t <= 1 ? start + 0.016 * sin(12 * .pi * t) : start + min(t - 1, 0.2)
                    return PadFinger(id: 1, x: x, y: 0.5, pressure: 0.58)
                }
                let root = Double(config.map.pitch(4))
                let rock = hits.prefix(121)
                XCTAssertTrue(rock.allSatisfy { $0.pitch == root && $0.strikes == nil && $0.id == hits[0].id })
                XCTAssertTrue(rock.contains { abs($0.soundingPitch - root) > 0.02 })
                XCTAssertGreaterThan(hits[132].pitch, root)
                XCTAssertEqual(hits.last!.pitch, Double(config.map.pitch(7)))
                XCTAssertEqual(hits.last!.soundingPitch, hits.last!.pitch, accuracy: 0.001)
            }
        }
    }

    func testRockFiltersCyclicLoadChangesButAllowsCrescendo() throws {
        let hits = try play { t in
            let wave = sin(12 * Double.pi * t)
            let load = 0.5 + 0.04 * wave + 0.3 * max(0, t - 1)
            return PadFinger(id: 1, x: 0.5 + 0.012 * wave, y: 0.5, pressure: load)
        }
        let stable = hits[60..<120]
        let levels = try stable.map { try XCTUnwrap($0.touch?.level) }
        let curve = PressureCurve.gentle
        let rawSwing = curve.level(0.54) - curve.level(0.46)
        XCTAssertLessThan(levels.max()! - levels.min()!, rawSwing * 0.55)
        XCTAssertTrue(stable.allSatisfy { ($0.neural?.color.tremolo ?? 1) < 0.05 })
        XCTAssertGreaterThan(try XCTUnwrap(hits.last?.touch?.level), curve.level(0.70))
    }

    func testContinuousModesDoNotBendTwice() throws {
        for (mode, shift) in [(PitchMode.free, false), (.glide, false), (.guided, true)] {
            var config = HandConfig()
            config.map.mode = mode
            config.free = shift
            let hits = try play(config) { t in
                PadFinger(id: 1, x: 0.5 + 0.014 * sin(12 * .pi * t), y: 0.5, pressure: 0.56)
            }
            XCTAssertTrue(
                hits.allSatisfy { hit in
                    let bent = config.map.bend(hit.x, from: 0.5, free: shift)
                    return abs(hit.soundingPitch - bent) < 0.0001 && hit.neural?.color.tremolo == 0
                })
        }
    }

    func testDepthControlAndRecordedPitch() throws {
        for depth in [0.0, 12.0, 36.0] {
            var config = HandConfig()
            config.settings.vibratoCents = depth
            let hits = try play(config) { t in
                PadFinger(id: 1, x: 0.5 + 0.014 * sin(12 * .pi * t), y: 0.5, pressure: 0.56)
            }
            let peak = try XCTUnwrap(hits.max { $0.soundingPitch < $1.soundingPitch })
            let bend = 100 * (peak.soundingPitch - peak.pitch)
            XCTAssertLessThanOrEqual(bend, depth + 0.001)
            XCTAssertGreaterThanOrEqual(bend, 0.2 * depth)
            let data = try JSONEncoder().encode(peak)
            let replay = try JSONDecoder().decode(Hit.self, from: data)
            XCTAssertEqual(replay.soundingPitch, peak.soundingPitch)
            XCTAssertEqual(replay.pitch, hits[0].pitch)
        }
    }
}
