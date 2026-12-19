import Foundation
import Resonator
import XCTest

@testable import Instrument

final class LegatoTests: XCTestCase {
    @discardableResult
    private func render(_ synth: OpaquePointer, _ frames: Int) -> [Float] {
        var left = [Float](repeating: 0, count: frames)
        var right = left
        rsRender(synth, &left, &right, Int32(frames))
        return left
    }

    private func dry(_ synth: OpaquePointer) {
        var controls = rsDefaults()
        controls.delay = 0
        controls.reverb = 0
        controls.drive = 0
        controls.compression = 0
        controls.vibrato = 0
        rsSet(synth, controls)
        render(synth, 8_000)
    }

    private func rms(_ x: some Collection<Float>) -> Double {
        sqrt(x.reduce(0) { $0 + Double($1) * Double($1) } / Double(x.count))
    }

    private func amplitude(_ x: [Float], at hz: Double) -> Double {
        var a = 0.0, b = 0.0
        for (i, sample) in x.enumerated() {
            let phi = 2 * .pi * hz * Double(i) / 48_000
            a += Double(sample) * sin(phi)
            b += Double(sample) * cos(phi)
        }
        return 2 * hypot(a, b) / Double(x.count)
    }

    // A deliberately late attack, polarity reversal and a distinctive
    // harmonic let us distinguish a register change from both resampling
    // the first key forever and retriggering the new one.
    private func addRegion(_ synth: OpaquePointer, patch: Int32 = 12, root: Float, marker: Int) {
        let frequency = 440 * exp2((Double(root) - 69) / 12)
        let period = 48_000 / frequency
        let loop = Int((80 * period).rounded())
        var data = [Float](repeating: 0, count: loop + 4_800)
        for i in 0..<loop {
            let phase = 2 * Double.pi * 80 * Double(i) / Double(loop)
            let base = marker == 0 ? sin(phase) : -sin(phase)
            data[4_800 + i] = Float(0.16 * (base + 0.37 * sin(phase * Double(marker))))
        }
        let count = Int32(data.count)
        XCTAssertTrue(rsAddSample(synth, patch, root, 48_000, data, count, 0, 4_800, count))
    }

    func testCrossesIntoSustainWithoutCancellationAndKeepsBothDynamics() throws {
        let synth = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(synth) }
        addRegion(synth, root: 69, marker: 0)
        addRegion(synth, root: 81, marker: 2)
        addRegion(synth, patch: 16, root: 69, marker: 0)
        addRegion(synth, patch: 16, root: 81, marker: 3)
        dry(synth)
        rsTouchOn(synth, 1, 12, 69, 0.6, 0.2, 0.6, 0.4, 0, 0.6)
        XCTAssertLessThan(rms(render(synth, 2_400)), 1e-6, "A real attack still starts at the beginning")
        let before = rms(render(synth, 9_600).suffix(2_400))
        XCTAssertGreaterThan(before, 0.005)
        rsTouchMove(synth, 1, 81, 0.2, 0.6, 0.6)
        let crossing = render(synth, 2_400)
        for i in stride(from: 0, to: crossing.count, by: 240) {
            let ratio = rms(crossing[i..<(i+240)]) / before
            XCTAssertGreaterThan(ratio, 0.80)
            XCTAssertLessThan(ratio, 1.3)
        }
        let soft = render(synth, 4_800)
        XCTAssertGreaterThan(amplitude(soft, at: 1_760), 0.25 * amplitude(soft, at: 880))
        XCTAssertLessThan(amplitude(soft, at: 2_640), 0.025 * amplitude(soft, at: 880))
        rsTouchMove(synth, 1, 81, 1, 0.6, 0.6)
        render(synth, 4_800)
        let forte = render(synth, 4_800)
        XCTAssertGreaterThan(amplitude(forte, at: 2_640), 0.25 * amplitude(forte, at: 880))
        XCTAssertLessThan(amplitude(forte, at: 1_760), 0.025 * amplitude(forte, at: 880))
    }

    func testVibratoNearBoundaryDoesNotSwapRegistersAndFastReversalsSettle() throws {
        let synth = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(synth) }
        addRegion(synth, root: 67, marker: 0)
        addRegion(synth, root: 71, marker: 2)
        dry(synth)
        rsTouchOn(synth, 1, 12, 67, 0.6, 0.5, 0.6, 0.4, 0, 0.6)
        render(synth, 12_000)
        func middle() -> Double {
            for note: Float in [69.2, 68.8, 69.1, 69] {
                rsTouchMove(synth, 1, note, 0.5, 0.6, 0.6)
                render(synth, 2_400)
            }
            let audio = render(synth, 4_800)
            return amplitude(audio, at: 880) / amplitude(audio, at: 440)
        }
        XCTAssertLessThan(middle(), 0.02)
        rsTouchMove(synth, 1, 71, 0.5, 0.6, 0.6)
        render(synth, 2_400)
        XCTAssertGreaterThan(middle(), 0.25)
        for note: Float in [67, 71] {
            rsTouchMove(synth, 1, note, 0.5, 0.6, 0.6)
            render(synth, 240)
        }
        render(synth, 4_800)
        XCTAssertGreaterThan(middle(), 0.25, "A reversal inside the fade must reach the last requested region")
        rsTouchMove(synth, 1, 67, 0.5, 0.6, 0.6)
        render(synth, 4_800)
        XCTAssertLessThan(middle(), 0.02)
    }

    // Compare the weakest 10 ms during each change with the quieter of
    // its two sustained notes. Effects are off so echoes cannot mask a gap.
    private func worstDip(retrigger: Bool) throws -> Double {
        let synth = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(synth) }
        XCTAssertEqual(Acoustic.load(into: synth), [12, 13, 14, 15, 17])
        dry(synth)
        var worst = 0.0
        for patch: Int32 in 12...15 {
            func strike(_ midi: Float) {
                rsTouchOn(synth, 1, patch, midi, 0.55, 0.58, 0.6, 0.35, 0, 0.6)
                var color = RSColor()
                color.aftertouch = 0.62
                rsColor(synth, 1, color)
            }
            strike(60)
            var sustain = render(synth, 21_600)
            for midi: Float in [72, 60] {
                let before = rms(sustain.suffix(4_800))
                if retrigger {
                    strike(midi)
                } else {
                    rsTouchMove(synth, 1, midi, 0.58, 0.6, 0.6)
                }
                let crossing = render(synth, 2_880)
                sustain = render(synth, 9_600)
                let after = rms(sustain)
                let windows = stride(from: 0, to: crossing.count, by: 480).map {
                    rms(crossing[$0..<($0 + 480)])
                }
                let context = "Patch \(patch), MIDI \(midi)"
                XCTAssertGreaterThan(min(before, after), 0.004, context)
                worst = max(worst, 20 * log10(min(before, after) / windows.min()!))
                if retrigger { continue }
                XCTAssertLessThan(windows.max()!, 1.7 * max(before, after), context)
                // The waveform should repeat near a period of the target
                // pitch, allowing the recording's natural vibrato.
                let hz = 440 * exp2((Double(midi) - 69) / 12)
                let lag = Int((48_000 / hz).rounded())
                let correlation = zip(sustain, sustain.dropFirst(lag)).reduce(0.0) {
                    $0 + Double($1.0) * Double($1.1)
                } / (Double(sustain.count - lag) * after * after)
                XCTAssertGreaterThan(correlation, 0.58, context)
            }
            rsOff(synth, 1)
            XCTAssertLessThan(rms(render(synth, 72_000).suffix(2_400)), 1e-5)
        }
        return worst
    }

    func testRealAcousticOctaveSlidesAtConstantPressure() throws {
        let strike = try worstDip(retrigger: true)
        let legato = try worstDip(retrigger: false)
        print(String(format: "Worst 10 ms dip over eight octave changes, new strikes %.2f dB, legato %.2f dB", strike, legato))
        XCTAssertLessThan(legato, 4)
        XCTAssertLessThan(legato, strike - 4)
    }
}
