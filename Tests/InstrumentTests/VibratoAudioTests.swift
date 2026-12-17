import Foundation
import Resonator
import XCTest

@testable import Instrument

final class VibratoAudioTests: XCTestCase {
    private struct Reading {
        let cents: [Double]
        let levelSwing: Double
    }

    /// Simulate one sustained finger, then rock it after a quarter second.
    /// Measure the output itself, with delay and reverb off so they can't hide a cut.
    private func render(hz: Double, horizontal: Double, pressure: Double = 0) throws -> Reading {
        let synth = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(synth) }
        var controls = Scene.undertow.parameters(bpm: 96, volume: 0.74)
        controls.delay = 0
        controls.reverb = 0
        controls.compression = 0
        controls.drive = 0
        rsSet(synth, controls)

        var pad = PadExpression(enhanced: true)
        var hand = HandEngine()
        hand.config.settings.vibratoCents = 36
        hand.config.layers = Scene.undertow.layers
        let root = Double(hand.config.map.pitch(hand.config.map.index(0.5)))
        let frequency = 440 * exp2((root - 69) / 12)
        let hop = 400  // 48 kHz / 120 contact updates per second
        var left = [Float](repeating: 0, count: hop)
        var right = left
        var mono = [Double]()
        var power = [Double]()
        for frame in 0..<243 {
            let time = Double(frame) / 120
            let wave = sin(2 * Double.pi * hz * max(0, time - 0.25))
            let finger = PadFinger(
                id: 1, x: 0.5 + horizontal * wave, y: 0.5, pressure: 0.65 + pressure * wave,
                area: 0.3, timestamp: time)
            let contacts = try XCTUnwrap(pad.update([finger]))
            let events = hand.frame(contacts, at: time)
            XCTAssertEqual(events.count, 1)
            let event = try XCTUnwrap(events.first)
            XCTAssertEqual(event.kind, frame == 0 ? .on : .move)
            XCTAssertEqual(event.hit.pitch, root)
            XCTAssertEqual(event.hit.strikes ?? 0, 0)
            Instrument.perform(event, on: synth)
            rsRender(synth, &left, &right, Int32(hop))
            var sum = 0.0
            for i in 0..<hop {
                let l = Double(left[i])
                let r = Double(right[i])
                mono.append((l + r) / 2)
                sum += l * l + r * r
            }
            power.append(sum / Double(2 * hop))
        }

        // Sliding 25 ms stereo RMS from the first shake through the last one.
        let levels: [Double] = (30..<240).map { i -> Double in
            let window = power[i] + power[i + 1] + power[i + 2]
            return 10.0 * log10(max(1e-15, window / 3.0))
        }
        XCTAssertGreaterThan(levels.min()!, -60)

        // Follow the fundamental's phase relative to the unbent note through
        // a Hann window. Its change per hop gives the pitch offset in cents.
        let phases = (120...240).map { frame in
            var real = 0.0
            var imaginary = 0.0
            for i in 0..<(4 * hop) {
                let sample = (frame - 2) * hop + i
                let angle = 2 * Double.pi * frequency * Double(sample) / 48_000
                let weighted = mono[sample] * (1 - cos(2 * Double.pi * Double(i) / Double(4 * hop)))
                real += weighted * cos(angle)
                imaginary -= weighted * sin(angle)
            }
            return atan2(imaginary, real)
        }
        let cents = zip(phases, phases.dropFirst()).map { previous, current in
            let step = current - previous
            let deltaHz = atan2(sin(step), cos(step)) * 120 / (2 * Double.pi)
            return 1200 * log2(1 + deltaHz / frequency)
        }
        return Reading(cents: cents, levelSwing: levels.max()! - levels.min()!)
    }

    func testSmallRockBendsPitchAtFingerRateWithoutGating() throws {
        for hz in [5.0, 6.0] {
            // Opposite finger phases cancel the synth's built-in vibrato.
            // Measure just the pitch oscillation at the performer's rate.
            let a = try render(hz: hz, horizontal: 0.014)
            let b = try render(hz: hz, horizontal: -0.014)
            var x = 0.0
            var y = 0.0
            for i in a.cents.indices {
                let angle = 2 * Double.pi * hz * Double(i) / 120
                let difference = (a.cents[i] - b.cents[i]) / 2
                x += difference * cos(angle)
                y += difference * sin(angle)
            }
            let depth = 2 * hypot(x, y) / Double(a.cents.count)
            let swing = max(a.levelSwing, b.levelSwing)
            print(String(format: "Undertow %.0f Hz shake, %.1f cents depth, %.1f dB level range", hz, depth, swing))
            XCTAssertGreaterThan(depth, 2)
            XCTAssertLessThan(depth, 55)
            XCTAssertLessThan(swing, 5)
        }
    }

    func testDeliberatePressurePulsesStillChangeVolume() throws {
        let pulse = try render(hz: 5, horizontal: 0, pressure: 0.10)
        print(String(format: "Undertow 5 Hz pressure pulses, %.1f dB level range", pulse.levelSwing))
        XCTAssertGreaterThan(pulse.levelSwing, 7)
    }
}
