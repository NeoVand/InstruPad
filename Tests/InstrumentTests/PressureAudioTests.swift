import Foundation
import Resonator
import XCTest

@testable import Instrument

final class PressureAudioTests: XCTestCase {
    // Each reading is one simulated 120 Hz contact update at 48 kHz.
    // Return stereo mean-square power per update, before any file normalization.
    private func render(
        _ loads: [Double], neural: Bool = true, legacy: Bool = false, dry: Bool = false
    ) throws -> [Double] {
        let synth = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(synth) }
        var pad = PadExpression(enhanced: true)
        var hand = HandEngine()
        if legacy { hand.config.pressureCurve = nil }
        hand.config.layers = Scene.undertow.layers
        hand.config.settings.enabled = neural
        var controls = Scene.undertow.parameters(bpm: 96, volume: 0.74)
        if dry {
            // Isolate the held note from echoes of its previous, louder level.
            controls.delay = 0
            controls.reverb = 0
            controls.compression = 0
            controls.drive = 0
        }
        rsSet(synth, controls)
        var left = [Float](repeating: 0, count: 64)
        var right = left
        for _ in 0..<120 { rsRender(synth, &left, &right, 64) }  // Settle mixer controls.
        var powers = [Double]()
        for (i, load) in loads.enumerated() {
            let time = Double(i) / 120
            let finger = PadFinger(id: 1, x: 0.5, y: 0.5, pressure: load, area: 0.3, timestamp: time)
            let frame = try XCTUnwrap(pad.update([finger]))
            let event = try XCTUnwrap(hand.frame(frame, at: time).first)
            XCTAssertEqual(event.kind, i == 0 ? .on : .move)
            XCTAssertNil(event.hit.strikes)
            Instrument.perform(event, on: synth)
            var sum = 0.0
            for offset in stride(from: 0, to: 400, by: 64) {
                let count = min(64, 400 - offset)
                rsRender(synth, &left, &right, Int32(count))
                for j in 0..<count {
                    sum += Double(left[j] * left[j] + right[j] * right[j])
                }
                if i == 0 && offset == 0 {
                    XCTAssertGreaterThan(sum, 1e-10, "The first 64 samples must already contain sound")
                }
            }
            XCTAssertTrue(sum.isFinite)
            powers.append(sum / 800)
        }
        return powers
    }

    private func dB(_ powers: some Collection<Double>) -> Double {
        10 * log10(powers.reduce(0, +) / Double(powers.count))
    }

    func testDefaultUndertowOnsetsComparedWithVersion13() throws {
        for load in [0.30, 0.50, 0.96] {
            let held = Array(repeating: load, count: 12)
            let before = dB(try render(held, legacy: true))
            let after = dB(try render(held))
            let delta = after - before
            print(
                String(
                    format: "Undertow simulated %.0f%% load, first 100 ms RMS  %.1f → %.1f dBFS (%+.1f dB)",
                    load * 100, before, after, delta))
            if load < 0.4 {
                XCTAssertLessThan(delta, -18)
            } else if load < 0.9 {
                XCTAssertLessThan(delta, -12)
            } else {
                XCTAssertEqual(delta, 0, accuracy: 2)
            }
        }
    }

    func testSingleQuietContactCanSwellAndEaseOffWithOrWithoutNeuralColor() throws {
        let light = Array(repeating: 0.30, count: 18)
        let firm = Array(repeating: 0.96, count: 18)
        let ramp = (1...48).map { 0.30 + 0.66 * Double($0) / 48 }
        let loads = light + ramp + firm + ramp.reversed() + light
        for enabled in [false, true] {
            let note = try render(loads, neural: enabled, dry: true)
            let crest = dB(note[72..<84])
            let direct = dB(try render(firm, neural: enabled, dry: true).suffix(12))
            XCTAssertGreaterThan(crest - dB(note.prefix(18)), 24)
            XCTAssertGreaterThan(crest - dB(note.suffix(12)), 24)
            XCTAssertEqual(crest, direct, accuracy: 4, "A soft strike must still reach full volume")
        }
    }
}
