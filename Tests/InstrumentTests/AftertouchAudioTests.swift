import Resonator
import XCTest

@testable import Instrument

final class AftertouchAudioTests: XCTestCase {
    private typealias Stereo = (left: [Float], right: [Float])

    @discardableResult
    private func render(_ synth: OpaquePointer, _ frames: Int) -> Stereo {
        var left = [Float](repeating: 0, count: frames)
        var right = left
        rsRender(synth, &left, &right, Int32(frames))
        return (left, right)
    }

    private func dry(_ synth: OpaquePointer) {
        var controls = rsDefaults()
        controls.delay = 0
        controls.reverb = 0
        controls.compression = 0
        controls.drive = 0
        rsSet(synth, controls)
        render(synth, 7200)
    }

    private func rms(_ values: [Float]) -> Double {
        sqrt(values.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(values.count))
    }

    // Compare level-matched waveforms, so a pure volume boost cannot pass.
    private func distance(_ a: [Float], _ b: [Float]) -> Double {
        let x = rms(a)
        let y = rms(b)
        return sqrt(
            zip(a, b).reduce(0.0) { total, pair in
                let delta = Double(pair.0) / x - Double(pair.1) / y
                return total + delta * delta
            } / Double(a.count))
    }

    func testLiftInTimbreOnEveryInstrumentWithTheSameStrikeAndLoudnessControl() throws {
        var model = GestureModel()
        let finger = PadFinger(id: 1, x: 0.5, y: 0.5, pressure: 0.51, area: 0.33)
        let onset = try XCTUnwrap(model.predict([finger], at: 0, settings: NeuralSettings())[1])
        func held(_ patch: Int, lean: Float?) throws -> [Float] {
            let synth = try XCTUnwrap(rsCreate(48_000))
            defer { rsDestroy(synth) }
            if Acoustic.instruments.contains(patch) {
                XCTAssertTrue(Acoustic.load(into: synth).contains(patch))
            }
            dry(synth)
            rsTouchOn(synth, 1, Int32(patch), 65, 0.55, 0.51, 0.5, 0.35, 0, 0.6)
            rsColor(synth, 1, onset.color)
            render(synth, 12_000)
            var tone = onset
            tone.aftertouch = lean
            rsColor(synth, 1, tone.color)
            render(synth, 4_800)
            let audio = render(synth, 6_000)
            return audio.left + audio.right
        }
        for patch in Scene.patches.indices {
            let before = try held(patch, lean: nil)
            let pressed = try held(patch, lean: 1)
            XCTAssertGreaterThan(distance(before, pressed), 0.025, "Patch \(patch)")
            XCTAssertLessThan(rms(pressed), rms(before) * 2, "Patch \(patch)")
        }
    }

    func testReleaseRestoresToneWithoutCrossModulatingANeighborInSpectralBypass() throws {
        func phrase(lean: Float) throws -> (pressed: Stereo, relaxed: Stereo) {
            let synth = try XCTUnwrap(rsCreate(48_000))
            defer { rsDestroy(synth) }
            dry(synth)
            // Separate a chord by pan. Keep the bus below the compressor knee.
            rsTouchOn(synth, 1, 8, 47, 0.48, 0.46, 0.5, 0.12, -1, 0.5)
            rsTouchOn(synth, 2, 7, 62, 0.55, 0.47, 0.6, 0.12, 1, 0.5)
            render(synth, 12_000)
            var color = RSColor()
            color.aftertouch = lean
            rsColor(synth, 1, color)
            render(synth, 4_800)
            let pressed = render(synth, 6_000)
            rsColor(synth, 1, RSColor())
            render(synth, 9_600)
            return (pressed, render(synth, 6_000))
        }
        let plain = try phrase(lean: 0)
        let played = try phrase(lean: 1)
        XCTAssertGreaterThan(distance(plain.pressed.left, played.pressed.left), 0.08)
        XCTAssertLessThan(distance(plain.pressed.right, played.pressed.right), 0.001)
        XCTAssertLessThan(distance(plain.relaxed.left, played.relaxed.left), 0.001)
    }

    func testPressureCanSoundAndSilenceASpentMalletWithoutAClickOrAnotherNoteOn() throws {
        let synth = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(synth) }
        dry(synth)
        rsTouchOn(synth, 1, 5, 67, 0.6, 0.55, 0.5, 0.6, 0, 0.7)
        render(synth, 4 * 48_000)
        XCTAssertLessThan(rms(render(synth, 4_800).left), 1e-6)
        var color = RSColor()
        color.aftertouch = 1
        rsColor(synth, 1, color)
        render(synth, 4_800)
        XCTAssertGreaterThan(rms(render(synth, 4_800).left), 0.001)
        rsColor(synth, 1, RSColor())
        render(synth, 36_000)
        XCTAssertLessThan(rms(render(synth, 4_800).left), 1e-6)
    }
}
