import Foundation
import Resonator
import XCTest

/// Render the outgoing string hard left and its successor hard right.
/// This measures their envelopes separately on the real shared output bus.
final class StringTailTests: XCTestCase {
    private typealias Audio = (left: [Float], right: [Float])

    @discardableResult
    private func render(_ synth: OpaquePointer, _ frames: Int) -> Audio {
        var left = [Float](repeating: 0, count: frames)
        var right = left
        rsRender(synth, &left, &right, Int32(frames))
        XCTAssertTrue(left.allSatisfy(\.isFinite) && right.allSatisfy(\.isFinite))
        return (left, right)
    }

    private func rms(_ samples: [Float]) -> Double {
        sqrt(samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(samples.count))
    }

    private func dry(rate: Double = 48_000, release: Float = 0.42) throws -> OpaquePointer {
        let synth = try XCTUnwrap(rsCreate(rate))
        var controls = rsDefaults()
        controls.attack = 0
        controls.release = release
        controls.vibrato = 0
        controls.compression = 0
        controls.drive = 0
        controls.delay = 0
        controls.reverb = 0
        rsSet(synth, controls)
        render(synth, Int(rate / 4))
        return synth
    }

    private func silk(_ s: OpaquePointer, id: Int32 = 4, pitch: Float = 57, pan: Float = -1) {
        rsFinger(s, id, true, 18, pitch, 0.72, 0.68, 0.54, 0.38, pan, 0.63, RSColor(), 0, 0)
    }

    private func crossing(_ openness: Float?, rate: Double = 48_000, release: Float = 0.42,
                          nextID: Int32 = 4, nextPitch: Float = 64) throws -> Audio {
        let s = try dry(rate: rate, release: release)
        defer { rsDestroy(s) }
        silk(s)
        render(s, Int(0.065 * rate))
        if let openness { rsRing(s, 4, openness) }
        silk(s, id: nextID, pitch: nextPitch, pan: 1)
        render(s, Int(0.22 * rate))
        return render(s, Int(0.08 * rate))
    }

    func testOpennessSeparatesTheStringsEvenWhenTheNewAttackReusesTheID() throws {
        for rate in [44_100.0, 48_000, 96_000] {
            let damped = try crossing(0, rate: rate)
            let middle = try crossing(0.5, rate: rate)
            let open = try crossing(1, rate: rate)
            let ordinary = try crossing(nil, rate: rate)
            let a = rms(damped.left), b = rms(middle.left), c = rms(open.left)
            XCTAssertLessThan(a, 0.0005)
            XCTAssertGreaterThan(b, 15 * a)
            XCTAssertGreaterThan(c, 1.7 * b)
            XCTAssertGreaterThan(c, 0.005)
            XCTAssertGreaterThan(c, 8 * rms(ordinary.left))
            XCTAssertGreaterThan(rms(open.right), 0.01)
            XCTAssertEqual(rms(open.right), rms(damped.right), accuracy: 0.001)
        }
        let low = try crossing(1, release: 0)
        let high = try crossing(1, release: 1)
        XCTAssertGreaterThan(rms(high.left), 1.2 * rms(low.left))
        XCTAssertLessThan(rms(high.left), 1.6 * rms(low.left))
        let above = try crossing(2, release: 1)
        XCTAssertTrue(above.left.elementsEqual(high.left))
        let below = try crossing(-1)
        XCTAssertTrue(try crossing(0).left.elementsEqual(below.left))
    }

    func testSamePitchRepluckDampsOnlyThatFingersPreviousString() throws {
        let sameID = try crossing(1)
        let separate = try crossing(1, nextID: 8)
        XCTAssertTrue(sameID.left.elementsEqual(separate.left))
        XCTAssertTrue(sameID.right.elementsEqual(separate.right))
        let repluck = try crossing(1, nextPitch: 57)
        let unison = try crossing(1, nextID: 8, nextPitch: 57)
        XCTAssertLessThan(rms(repluck.left), 1e-6)
        XCTAssertGreaterThan(rms(unison.left), 0.005)
        XCTAssertGreaterThan(rms(repluck.right), 0.01)
    }

    func testOneSweepContainsAllThreeChordFundamentals() throws {
        let s = try dry()
        defer { rsDestroy(s) }
        let pitches: [Float] = [57, 61, 64]
        for (i, pitch) in pitches.enumerated() {
            if i > 0 { rsRing(s, 4, 1) }
            silk(s, pitch: pitch)
            render(s, 2_400)
        }
        let window = render(s, 7_680).left
        func magnitude(_ midi: Double) -> Double {
            let step = 2 * Double.pi * 440 * exp2((midi - 69) / 12) / 48_000
            var real = 0.0, imaginary = 0.0
            for (i, sample) in window.enumerated() {
                let phase = Double(i) * step
                let w = 1 - cos(2 * Double.pi * Double(i) / Double(window.count - 1))
                real += Double(sample) * w * cos(phase)
                imaginary += Double(sample) * w * sin(phase)
            }
            return hypot(real, imaginary) / Double(window.count)
        }
        for pitch in pitches {
            let level = magnitude(Double(pitch))
            XCTAssertGreaterThan(level, 0.002)
            XCTAssertGreaterThan(level, 4 * magnitude(Double(pitch + 1)))
        }
    }

    func testBendingThenLiftingTheNewNoteCannotRetuneOrStopTheFirstOne() throws {
        func phrase(_ id: Int32) throws -> Audio {
            let s = try dry(release: 0)
            defer { rsDestroy(s) }
            silk(s, id: -4)
            render(s, 2_400)
            rsRing(s, -4, 1)
            silk(s, id: id, pitch: 66, pan: 1)
            render(s, 1_024)
            rsFinger(s, id, false, 18, 69, 0.8, 0.92, 0.75, 0.42, 1, 0.9, RSColor(), 1, 0)
            render(s, 1_024)
            rsOff(s, id)
            render(s, 12_000)
            return render(s, 3_840)
        }
        let reused = try phrase(-4), independent = try phrase(-8)
        XCTAssertTrue(reused.left.elementsEqual(independent.left))
        XCTAssertTrue(reused.right.elementsEqual(independent.right))
        XCTAssertGreaterThan(rms(reused.left), 0.005)
        XCTAssertLessThan(rms(reused.right), 0.001)
    }

    func testLongSweepRetiresTheOldestOpenStringAndPanicClearsTheRest() throws {
        let s = try dry(release: 1)
        defer { rsDestroy(s) }
        silk(s)
        render(s, 1_024)
        for i in 1...8 {
            rsRing(s, 4, 1)
            silk(s, pitch: Float(57 + i), pan: 1)
            render(s, 640)
            if i == 7 { XCTAssertGreaterThan(rms(render(s, 960).left), 0.005) }
        }
        render(s, 7_200)
        let last = render(s, 960)
        XCTAssertLessThan(rms(last.left), 1e-6)
        XCTAssertGreaterThan(rms(last.right), 0.01)
        rsPanic(s)
        let quiet = render(s, 512)
        XCTAssertEqual(rms(quiet.left) + rms(quiet.right), 0)
    }

    func testEveryPatchCanReleaseUnderStealingWithoutTakingAHeldFinger() throws {
        let s = try dry(release: 1)
        defer { rsDestroy(s) }
        silk(s)
        render(s, 1_024)
        for i in 0..<102 {
            let id = Int32(40 + 4 * i)
            let pitch = Float(49 + i % 24)
            rsOn(s, id, Int32(i % 34), pitch, 0.72, 0.6, 0.5, 0.16, 1)
            render(s, 64)
            rsRing(s, id, 0)
        }
        XCTAssertGreaterThan(rms(render(s, 1_024).right), 0.005)
        render(s, 21_600)
        let last = render(s, 3_072)
        XCTAssertGreaterThan(rms(last.left), 0.003)
        XCTAssertLessThan(rms(last.right), 1e-6)
    }

    func testFastThreeLayerStrummingStaysFiniteAndWithinTheRenderBudget() throws {
        let s = try dry(release: 1)
        defer { rsDestroy(s) }
        let pitches: [Float] = [50, 54, 57, 62, 66, 69, 74, 69, 66, 62, 57, 54]
        let patches: [Int32] = [18, 3, 32]
        var left = [Float](repeating: 0, count: 128)
        var right = left
        var peak: Float = 0
        for block in 0..<384 {
            if block.isMultiple(of: 6) {
                let pitch = pitches[(block / 6) % pitches.count]
                for (layer, patch) in patches.enumerated() {
                    let id = Int32(4 + layer)
                    if block > 0 { rsRing(s, id, 1) }
                    var tone = RSColor()
                    tone.aftertouch = 0.45
                    rsFinger(s, id, true, patch, pitch, 0.7, 0.64, 0.5, 0.34, 0, 0.6, tone, 0, 0)
                }
            }
            rsRender(s, &left, &right, 128)
            for i in left.indices {
                guard left[i].isFinite, right[i].isFinite else { return XCTFail("Non-finite strum") }
                peak = max(peak, abs(left[i]), abs(right[i]))
            }
        }
        let stats = rsRenderStats(s)
        print("64 three-layer strokes, 128-frame p95 \(stats.p95 * 100)% of budget, peak \(peak)")
        XCTAssertEqual(stats.count, 256)
        XCTAssertGreaterThan(peak, 0.07)
        XCTAssertLessThan(peak, 0.79)
        XCTAssertTrue(stats.p95.isFinite)
        XCTAssertLessThan(stats.p95, 1)
    }
}
