import Foundation
import Resonator
import XCTest

@testable import Instrument

final class ResonanceTests: XCTestCase {
    @discardableResult
    private func play(_ ptr: OpaquePointer, frames: Int) -> Double {
        var left = Array(repeating: Float.zero, count: frames)
        var right = left
        rsRender(ptr, &left, &right, Int32(frames))
        // The signal is panned hard right. The left channel contains only
        // the return of the string held silently at MIDI 57 (220 Hz).
        return sqrt(left.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(frames))
    }

    private func pair(
        midi: Float, rate: Double = 48000, second: Int32 = 8, group: Int32 = 0, amount: Float = 1
    ) throws -> (ring: Double, decay: Double) {
        let s = try XCTUnwrap(rsCreate(rate))
        defer { rsDestroy(s) }
        var controls = rsDefaults()
        controls.drive = 0
        controls.delay = 0
        controls.reverb = 0
        controls.vibrato = 0
        controls.compression = 0
        rsSet(s, controls)
        play(s, frames: Int(rate / 4))
        rsFinger(s, 4, true, 1, 57, 0.55, 0.5, 0.5, 0.9, -1, 0, RSColor(), 0, amount)
        rsFinger(s, second, true, 1, midi, 0.5, 0.5, 0.5, 0.45, 1, 0.78, RSColor(), group, amount)
        play(s, frames: Int(rate * 0.35))
        let ring = play(s, frames: Int(rate / 10))
        rsOff(s, second)
        play(s, frames: Int(rate / 30))
        let decay = play(s, frames: Int(rate / 10))
        if amount == 0 || second == 5 || group != 0 {
            XCTAssertEqual(rsResonance(s), 0)
        } else {
            XCTAssertGreaterThan(rsResonance(s), 0)
        }
        rsPanic(s)
        XCTAssertEqual(play(s, frames: 127), 0)
        XCTAssertEqual(rsResonance(s), 0)
        return (ring, decay)
    }

    func testResonanceSelectsMatchingPartialsAndRingsAcrossLift() throws {
        for rate in [44_100.0, 48_000, 96_000] {
            let octave = try pair(midi: 69, rate: rate)
            let unrelated = try pair(midi: 70, rate: rate)
            let thirdHarmonic = try pair(midi: 76, rate: rate)
            print("Tuned return at \(rate) Hz, octave \(octave), semitone above \(unrelated)")
            XCTAssertGreaterThan(octave.ring, 0.001)
            XCTAssertGreaterThan(octave.ring, 6 * unrelated.ring)
            XCTAssertGreaterThan(thirdHarmonic.ring, 4 * unrelated.ring)
            XCTAssertGreaterThan(octave.decay, 0.18 * octave.ring)
            XCTAssertLessThan(octave.decay, octave.ring)
        }
    }

    func testNoSelfCouplingNoOverdubLeakAndBypassIsDry() throws {
        for result in [try pair(midi: 69, second: 5), try pair(midi: 69, group: 1), try pair(midi: 69, amount: 0)] {
            XCTAssertLessThan(result.ring, 1e-6)
            XCTAssertLessThan(result.decay, 1e-6)
        }
        let full = try pair(midi: 69)
        let half = try pair(midi: 69, amount: 0.5)
        XCTAssertEqual(half.ring / full.ring, 0.5, accuracy: 0.04)
    }

    func testResolvedTimelineKeepsTheTwoHandsOfSeparateTakesApart() throws {
        let ptr = try XCTUnwrap(rsCreate(48000))
        defer { rsDestroy(ptr) }
        let loop = Looper(ptr: ptr)
        var hand = HandEngine()
        let fingers = [
            PadFinger(id: 1, x: 0.05, y: 0.35, pressure: 0.24),
            PadFinger(id: 2, x: 0.5, y: 0.65, pressure: 0.85),
        ]
        let a = hand.frame(fingers, at: 0)
        _ = hand.frame([], at: 0.3)
        let b = hand.frame(fingers, at: 0.4)
        loop.load([a, b], persist: false)
        XCTAssertEqual(loop.score.compactMap { $0.hit.phrase?.hand }, [1, 1, 2, 2])
        XCTAssertTrue(loop.score.allSatisfy { ($0.hit.phrase?.link ?? 0) > 0 })
        XCTAssertEqual(a.first?.hit.phrase?.hand, 0)
    }
}
