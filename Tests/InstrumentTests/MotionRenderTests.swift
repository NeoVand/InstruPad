import Foundation
import Resonator
import XCTest

@testable import Instrument

final class MotionRenderTests: XCTestCase {
    private func ramp(_ t: Double) -> Double {
        let x = unit(t)
        return x * x * (3 - 2 * x)
    }

    /// Same gesture for the dry comparison, playback test and exported phrase.
    /// The pressure and contact area stay constant during the entire sweep.
    private func rock(_ t: Double) -> PadFinger {
        let u = min(3, max(0, t - 1))
        let cycles = u * (2.7 + 0.8 * u)  // 2.7 to 7.5 Hz over three seconds
        let motion = 0.018 * ramp(u * 5) * ramp((3 - u) * 6) * sin(2 * .pi * cycles)
        return PadFinger(
            id: 1, x: 0.5 + motion, y: 0.48,
            pressure: 0.46 + 0.23 * ramp(t * 6) * ramp((4.96 - t) * 5),
            area: 0.30, timestamp: t)
    }

    /// 120 contact reports per second. Each dry stereo window is 25 ms.
    private func render(oscillator: Bool, mode: PitchMode) throws -> [[Float]] {
        let synth = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(synth) }
        var controls = Scene.undertow.parameters(bpm: 60, volume: 0.74)
        controls.delay = 0
        controls.reverb = 0
        controls.compression = 0
        controls.drive = 0
        rsSet(synth, controls)
        var hand = HandEngine()
        hand.config.map.mode = mode
        hand.config.layers = Scene.undertow.layers
        if !oscillator { hand.config.settings.lfoAmount = 0 }
        let root = Double(hand.config.map.pitch(5))
        var left = [Float](repeating: 0, count: 400)
        var right = left
        var windows = [[Float]]()
        var motion: [Float] = []
        for frame in 0..<570 {
            let t = Double(frame) / 120
            let events = hand.frame([rock(t)], at: t)
            XCTAssertEqual(events.count, 1)
            let event = try XCTUnwrap(events.first)
            XCTAssertEqual(event.kind, frame == 0 ? .on : .move)
            XCTAssertEqual(event.hit.soundingPitch, root)
            XCTAssertNil(event.hit.strikes)
            let tone = try XCTUnwrap(event.hit.neural)
            motion.append(tone.color.motionTone)
            if oscillator && frame == 312 {
                let data = try PropertyListEncoder().encode(event)
                let replay = try PropertyListDecoder().decode(BeatEvent.self, from: data)
                XCTAssertNotNil(tone.articulation?.lfo)
                XCTAssertEqual(replay.hit.neural, tone)
            }
            Instrument.perform(event, on: synth)
            rsRender(synth, &left, &right, 400)
            if frame.isMultiple(of: 3) { windows.append([]) }
            windows[windows.count - 1] += left
            windows[windows.count - 1] += right
        }
        if oscillator {
            XCTAssertTrue(motion.prefix(120).allSatisfy { $0 == 0 })
            XCTAssertGreaterThan(motion.max()!, 0.25)
            XCTAssertLessThan(motion.min()!, -0.25)
            XCTAssertLessThan(abs(motion.last!), 0.08)
        } else {
            XCTAssertTrue(motion.allSatisfy { $0 == 0 })
        }
        return windows
    }

    func testRockModulatesSustainedAudioWithoutBendingOrGating() throws {
        func norm(_ samples: [Float]) -> Double {
            sqrt(samples.reduce(0.0) { $0 + Double($1) * Double($1) })
        }
        for mode in [PitchMode.guided, .snap] {
            let dry = try render(oscillator: false, mode: mode)
            let wet = try render(oscillator: true, mode: mode)
            XCTAssertTrue(dry.prefix(40).elementsEqual(wet.prefix(40)))
            var change = 0.0
            var worstDip = 0.0
            for i in 60..<160 {
                let a = norm(dry[i])
                let b = norm(wet[i])
                XCTAssertGreaterThan(min(a, b), 0.05)
                worstDip = max(worstDip, 20 * log10(a / b))
                // Compare each stereo window at equal RMS. Even a tremolo
                // with substantial gain change cannot pass as a new timbre.
                let delta = zip(dry[i], wet[i]).reduce(0.0) { total, pair in
                    let d = Double(pair.0) / a - Double(pair.1) / b
                    return total + d * d
                }
                change += sqrt(delta) / 100
            }
            XCTAssertGreaterThan(change, 0.05)
            XCTAssertLessThan(worstDip, 4)
            print(
                String(
                    format: "Undertow %@, %.1f%% normalized change, %.2f dB worst dip", mode.rawValue, change * 100,
                    worstDip))
        }
    }

    func testMotionAndPullStudy() throws {
        var hand = HandEngine()
        hand.config.layers = Scene.undertow.layers
        let map = hand.config.map
        let notes: [(start: Double, length: Double, lane: Int, level: Double)] = [
            (5, 0.32, 7, 0.74), (5.39, 0.30, 6, 0.71), (5.79, 0.36, 4, 0.72),
            (10, 0.28, 7, 0.74), (10.33, 0.24, 6, 0.71), (10.64, 0.98, 5, 0.72),
            (10.59, 0.92, 0, 0.58), (10.69, 0.69, 3, 0.53),
        ]
        var score = [BeatEvent]()
        for n in 0..<(12 * 120) {
            let t = Double(n) / 120
            var contacts = [PadFinger]()
            if t < 4.96 { contacts.append(rock(t)) }
            if (6.25..<9.95).contains(t) {
                let stage = t < 6.75 || t >= 9.78 ? 0 : t < 7.25 || t >= 9.62 ? 1 : 2
                let drift = 0.012 * sin(.pi * unit((t - 7.25) / 0.70))
                let pull = 0.15 * ramp((t - 8) / 0.61) * ramp((9.55 - t) / 0.56)
                let load = ramp((t - 6.25) / 1.24) * ramp((9.95 - t) / 0.4)
                contacts.append(
                    PadFinger(
                        id: 2, x: map.center(3) + drift + pull, y: 0.46,
                        pressure: 0.61 + 0.12 * load, area: 0.23 + 0.26 * load,
                        deepPress: stage == 2 ? 1 : 0.43 * Double(stage), timestamp: t, pressureStage: stage))
            }
            for (i, note) in notes.enumerated() {
                let u = (t - note.start) / note.length
                guard (0..<1).contains(u) else { continue }
                contacts.append(
                    PadFinger(
                        id: 3 + i, x: map.center(note.lane), y: 0.42,
                        pressure: note.level * (0.8 + 0.2 * sin(.pi * u)), area: 0.25, timestamp: t))
            }
            for var event in hand.frame(contacts, at: t) {
                event.beat = t
                score.append(event)
            }
        }
        XCTAssertEqual(score.filter { $0.kind == .on }.count, notes.count + 2)
        XCTAssertEqual(score.filter { $0.kind == .off }.count, notes.count + 2)
        XCTAssertTrue(score.allSatisfy { $0.hit.strikes == nil })
        let root = Double(map.pitch(3))
        let held = score.filter { (6.25..<9.95).contains($0.beat) }
        XCTAssertTrue(held.allSatisfy { $0.hit.pitch == root })
        XCTAssertTrue(held.filter { $0.beat < 8 || $0.beat >= 9.60 }.allSatisfy { $0.hit.soundingPitch == root })
        XCTAssertGreaterThan(try XCTUnwrap(held.map { $0.hit.soundingPitch }.max()), root + 1)
        if ProcessInfo.processInfo.environment["PAD_PREVIEW"] == "1" {
            var controls = Scene.undertow.parameters(bpm: 60, volume: 0.73)
            controls.delay = 0.04
            controls.reverb = 0.21
            let url = URL(fileURLWithPath: "/private/tmp/instrupad17-motion.wav")
            try Bounce.write(score, beats: 12, bpm: 60, parameters: controls, to: url)
        }
    }
}
