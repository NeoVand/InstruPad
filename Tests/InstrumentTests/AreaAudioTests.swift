import Foundation
import Resonator
import XCTest

@testable import Instrument

final class AreaAudioTests: XCTestCase {
    /// Hold pressure, pitch and position fixed. Change either the contact
    /// area or the angle of an ellipse with constant area.
    private func render(mix: Double, turn: Double? = nil) throws -> (levels: [Double], sustained: [Double]) {
        let synth = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(synth) }
        var controls = Scene.undertow.parameters(bpm: 96, volume: 0.74)
        controls.delay = 0
        controls.reverb = 0
        controls.compression = 0
        controls.drive = 0
        rsSet(synth, controls)

        var hand = HandEngine()
        hand.config.layers = Scene.undertow.layers
        hand.config.settings.areaMix = mix
        let root = Double(hand.config.map.pitch(hand.config.map.index(0.5)))
        let hop = 400  // 120 sensor updates per second
        var left = [Float](repeating: 0, count: hop)
        var right = left
        var levels = [Double]()
        var sustained = [Double]()
        var power = 0.0
        for frame in 0..<120 {
            let time = Double(frame) / 120
            let roll = unit((time - 0.25) / 0.4)
            let shape = turn.map { ContactFootprint(major: 10, minor: 6, angle: 1.1 + $0 * roll) }
                ?? ContactFootprint(major: 7 + 10 * roll, minor: 5 + 7 * roll, angle: 1.1)
            let finger = PadFinger(
                id: 1, x: 0.5, y: 0.5, pressure: 0.65, area: unit(shape.major * shape.minor / 195),
                timestamp: time, footprint: shape)
            let events = hand.frame([finger], at: time)
            XCTAssertEqual(events.count, 1)
            let event = try XCTUnwrap(events.first)
            XCTAssertEqual(event.kind, frame == 0 ? .on : .move)
            XCTAssertEqual(event.hit.strikes ?? 0, 0)
            XCTAssertEqual(event.hit.soundingPitch, root)
            Instrument.perform(event, on: synth)
            rsRender(synth, &left, &right, Int32(hop))
            for i in left.indices {
                let l = Double(left[i])
                let r = Double(right[i])
                power += l * l + r * r
                if frame >= 90 {
                    sustained.append(l)
                    sustained.append(r)
                }
            }
            // Stereo RMS in 25 ms windows, excluding the initial attack.
            if frame % 3 == 2 {
                if frame >= 30 { levels.append(10 * log10(max(1e-15, power / Double(6 * hop)))) }
                power = 0
            }
        }
        return (levels, sustained)
    }

    private func compare(
        _ gesture: String, _ base: (levels: [Double], sustained: [Double]),
        _ blend: (levels: [Double], sustained: [Double]), levelLimit: Double, minimumDifference: Double
    ) {
        let delta = zip(base.levels, blend.levels).map { abs($0 - $1) }.max()!
        XCTAssertGreaterThan(blend.levels.min()!, -55)
        XCTAssertLessThan(delta, levelLimit)

        // Compare level-matched samples to exclude a simple gain change.
        func norm(_ samples: [Double]) -> Double { sqrt(samples.reduce(0) { $0 + $1 * $1 }) }
        let a = norm(base.sustained)
        let b = norm(blend.sustained)
        let difference = norm(zip(base.sustained, blend.sustained).map { $0 / a - $1 / b })
        print(
            String(
                format: "Undertow \(gesture), %.1f%% normalized difference, %.2f dB max level change",
                difference * 100, delta))
        XCTAssertGreaterThan(difference, minimumDifference)
    }

    func testFlatteningChangesSustainedSoundWithoutLevelDropOrRestrike() throws {
        try compare("area blend", render(mix: 0), render(mix: 0.80), levelLimit: 3, minimumDifference: 0.03)
    }

    func testTurnWithoutFlatteningChangesTheSustainedSpectrum() throws {
        try compare("finger roll", render(mix: 0.8, turn: 0), render(mix: 0.8, turn: 0.5),
                    levelLimit: 1.5, minimumDifference: 0.01)
    }
}
