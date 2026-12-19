import Foundation
import Resonator
import XCTest

@testable import Instrument

final class PianoTests: XCTestCase {
    @discardableResult
    private func render(_ synth: OpaquePointer, _ frames: Int) -> [Float] {
        var left = [Float](repeating: 0, count: frames)
        var right = left
        rsRender(synth, &left, &right, Int32(frames))
        XCTAssertTrue(left.allSatisfy(\.isFinite) && right.allSatisfy(\.isFinite))
        return left
    }

    private func rms(_ x: some Collection<Float>) -> Double {
        sqrt(x.reduce(0) { $0 + Double($1) * Double($1) } / Double(x.count))
    }

    private func dry(_ synth: OpaquePointer, vibrato: Float = 0) {
        var c = Scene.stillwater.parameters(bpm: 92, volume: 0.8)
        c.delay = 0
        c.reverb = 0
        c.vibrato = vibrato
        rsSet(synth, c)
        render(synth, 12_000)
    }

    func testRecordedDecayAndNoAutomaticPitchWobble() throws {
        func held(vibrato: Float) -> [Float] {
            let synth = Synth(rate: 48_000)
            dry(synth.ptr, vibrato: vibrato)
            rsOn(synth.ptr, 1, 17, 57, 0.53, 0.48, 0.4, 0.4, 0)
            return render(synth.ptr, 5 * 48_000)
        }
        let note = held(vibrato: 0)
        XCTAssertTrue(note == held(vibrato: 1))
        let early = rms(note.prefix(16_800))
        XCTAssertGreaterThan(early, 0.012)
        XCTAssertLessThan(early, 0.05)
        XCTAssertGreaterThan(rms(note[48_000..<60_000]), 0.0005)
        XCTAssertLessThan(rms(note.suffix(4_800)), 1e-6)
    }

    func testTouchUnloadsIntoDamperInsteadOfChoppingTheNote() {
        let s = Synth(rate: 48_000)
        dry(s.ptr)
        rsTouchOn(s.ptr, 2, 17, 65, 0.5, 0.63, 0.4, 0.87, 0, 0.54)
        let body = rms(render(s.ptr, 12_000).suffix(4_800))
        rsTouchMove(s.ptr, 2, 65, 0, 0.4, 0)
        render(s.ptr, 960)
        rsOff(s.ptr, 2)
        let release = render(s.ptr, 72_000)
        XCTAssertGreaterThan(body, 0.01)
        XCTAssertGreaterThan(rms(release.prefix(4_800)), 0.2 * body)
        XCTAssertLessThan(rms(release.suffix(4_800)), 0.005 * body)
    }

    func testGuidedSlideRestrikesOnlyTheHammer() throws {
        var hand = HandEngine()
        hand.config.layers = [Layer(17, 0.75), Layer(14, 0.27)]
        let onset = try XCTUnwrap(hand.frame([PadFinger(id: 3, x: 0.35, y: 0.4, pressure: 0.65)], at: 0).first)
        let move = try XCTUnwrap(hand.frame([PadFinger(id: 3, x: 0.61, y: 0.4, pressure: 0.62)], at: 0.3).first)
        XCTAssertEqual(move.hit.id, onset.hit.id)
        XCTAssertEqual(move.hit.strikes, 1)
    }

    func testMissingPianoBankFallsBackEvenWithForteViolinInstalled() throws {
        let s = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(s) }
        let silent = [Float](repeating: 0, count: 24_000)
        XCTAssertTrue(rsAddSample(s, 17, 60, 48_000, silent, 24_000, 0, 0, 0))
        dry(s)
        rsOn(s, 1, 17, 60, 0.6, 0.55, 0.4, 0.5, 0)
        XCTAssertGreaterThan(rms(render(s, 12_000)), 0.01)
    }
}
