import Resonator
import XCTest

final class PatchFadeTests: XCTestCase {
    @discardableResult
    private func rms(_ synth: OpaquePointer, _ frames: Int) -> Double {
        var left = [Float](repeating: 0, count: frames)
        var right = left
        rsRender(synth, &left, &right, Int32(frames))
        var sum = 0.0
        for i in left.indices {
            sum += Double(left[i] * left[i] + right[i] * right[i])
        }
        return (sum / Double(2 * frames)).squareRoot()
    }

    private func drySynth(attack: Float) throws -> OpaquePointer {
        let synth = try XCTUnwrap(rsCreate(48_000))
        var controls = rsDefaults()
        controls.attack = attack
        controls.release = 0
        controls.reverb = 0
        controls.delay = 0
        controls.compression = 0
        controls.drive = 0
        rsSet(synth, controls)
        rms(synth, 24_000)  // Settle the mixer before measuring.
        return synth
    }

    func testHeldPadSwapsKeepSoundThroughLongAttackAndReleaseTogether() throws {
        let synth = try drySynth(attack: 0.8)
        defer { rsDestroy(synth) }
        rsOn(synth, 1, 0, 60, 0.8, 0.8, 0.4, 0.7, 0)
        rms(synth, 72_000)
        // Switch every 100 ms. A normal swell leaves a hole after the
        // outgoing voice decays, and stale voices build up across changes.
        for patch: Int32 in [4, 11, 0, 4] {
            rsOn(synth, 1, patch, 60, 0.8, 0.8, 0.4, 0.7, 0)
            for _ in 0..<10 {
                let level = rms(synth, 480)
                XCTAssertGreaterThan(level, 0.025)
                XCTAssertLessThan(level, 0.25)
            }
        }
        rsOff(synth, 1)
        rms(synth, 96_000)
        XCTAssertLessThan(rms(synth, 4_800), 1e-6)
    }

    func testTouchPluckSoftensOnlyWhenReplacingAnotherPatch() throws {
        for prior: Int32? in [nil, 3, 0] {
            let synth = try drySynth(attack: 0)
            defer { rsDestroy(synth) }
            if let prior {
                // Mute only the outgoing patch to isolate the new onset.
                rsTouchOn(synth, 1, prior, 60, 0.8, 0.8, 0.4, 0, 0, 0.7)
                rms(synth, 4_800)
            }
            rsTouchOn(synth, 1, 3, 60, 0.8, 0.8, 0.4, 0.7, 0, 0.7)
            rms(synth, Int(rsLatencyFrames(synth)))
            let onset = rms(synth, 96)  // First 2 ms
            if prior == 0 {
                XCTAssertLessThan(onset, 0.02)
            } else {
                XCTAssertGreaterThan(onset, 0.04)
            }
            rms(synth, 864)
            XCTAssertGreaterThan(rms(synth, 480), 0.04)
        }
    }
}
