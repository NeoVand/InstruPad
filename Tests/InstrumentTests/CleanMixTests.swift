import Foundation
import Resonator
import XCTest

@testable import Instrument

final class CleanMixTests: XCTestCase {
    private func player(_ scene: Scene) -> HandEngine {
        var hand = HandEngine()
        hand.config.layers = scene.layers
        hand.config.settings.motion = 1
        hand.config.settings.depth = 1
        hand.config.pressureCurve = PressureCurve(light: 0.1468, full: 0.9831, sensitivity: 0.35)
        return hand
    }

    /// Use the same voicings, velocity and input routing as Mac number keys.
    private func chord(_ pitches: [Int], using scene: Scene, map: Keymap) -> [Hit] {
        var layers = scene.layers
        for i in layers.indices where !layers[i].route.allows(.chords) { layers[i].enabled = false }
        return pitches.enumerated().map { i, pitch in
            let y = 0.36 + Double(i) * 0.06
            return Hit(
                id: 2 * i + 2, pitch: Double(pitch), velocity: 0.35 + 0.43 * 0.53 + y * 0.15,
                pressure: 0.43, slide: y, x: 0.5, layers: layers, source: map)
        }
    }

    private struct Measurement {
        var peak = 0.0, energy = 0.0
        var flat = 0, nearCeiling = 0, count = 0
        var rms: Double { sqrt(energy / Double(count)) }
        var crest: Double { 20 * log10(peak / rms) }
        var report: String {
            String(format: "peak %.4f, RMS %.2f dBFS, crest %.2f dB, samples above 0.8 %d, flat triples %d",
                   peak, 20 * log10(rms), crest, nearCeiling, flat)
        }

        mutating func add(_ channel: [Float]) {
            count += channel.count
            for (i, value) in channel.enumerated() {
                let sample = abs(Double(value))
                peak = max(peak, sample)
                energy += sample * sample
                if sample >= 0.8 { nearCeiling += 1 }
                // Flat-topped peaks can occur well below digital full scale.
                if i >= 2 && sample > 0.5 && abs(value - channel[i-1]) < 0.000001
                    && abs(value - channel[i-2]) < 0.000001 {
                    flat += 1
                }
            }
        }
    }

    /// 120 Hz contact frames. Sweep both click stages on each sustained
    /// chord while independent fingers rock and older notes decay.
    func testPolyphonyAtFullMaster() throws {
        for scene in Scene.library {
            let synth = Synth(rate: 48_000)
            XCTAssertTrue(synth.instruments.contains(12))
            rsSet(synth.ptr, scene.parameters(bpm: 96, volume: 1))
            var hand = player(scene)
            hand.config.map = Keymap(root: 9, octave: -1, scale: .minor, mode: .guided)
            var pad = PadExpression(enhanced: true)
            var left = [Float](repeating: 0, count: 400)
            var right = left
            var previous = [Int]()
            var time = 0.0
            for count in [1, 3, 6, 10] {
                let map = hand.config.map
                previous = map.chord(count % 7, after: previous)
                let keys = count > 1 ? chord(previous, using: scene, map: map) : []
                var measurement = Measurement()
                for step in 0..<180 {
                    let u = Double(step) / 120
                    if step == 0 || step == 166 {
                        for hit in keys {
                            Instrument.perform(BeatEvent(beat: 0, kind: step == 0 ? .on : .off, hit: hit), on: synth.ptr)
                        }
                    }
                    var contacts = [PadFinger]()
                    for j in 0..<count where step < 174 {
                        let lane = [5, 2, 8, 0, 7, 4, 9, 1, 6, 3][j]
                        let phase = 2 * Double.pi * (4 + Double(j % 4)) * u
                        let wobble = 0.014 * sin(phase) * unit(4 * u)
                        let force = (j == 0 ? 0.98 : 0.90) - 0.31 * exp(-u * 8)
                        contacts.append(PadFinger(id: j + 1, x: map.center(lane) + wobble, y: 0.58 + 0.11 * sin(phase),
                                                  pressure: force, area: 0.56, timestamp: time))
                    }
                    let stage = step < 24 || step >= 161 ? 0 : step < 47 || step >= 135 ? 1 : 2
                    _ = pad.pressure(stage: stage, value: 0.64, time: time)
                    let touches = pad.update(contacts) ?? []
                    for event in hand.frame(touches, at: time) { Instrument.perform(event, on: synth.ptr) }
                    rsRender(synth.ptr, &left, &right, 400)
                    measurement.add(left)
                    measurement.add(right)
                    time += 1.0 / 120
                }
                let tag = "\(scene.name), \(count) contacts, \(keys.count) keys"
                print("Mix \(tag): \(measurement.report)")
                XCTAssertTrue(measurement.rms.isFinite, tag)
                XCTAssertGreaterThan(measurement.rms, 0.012, tag)
                XCTAssertLessThanOrEqual(measurement.peak, 0.781, tag)
                XCTAssertEqual(measurement.flat, 0, tag)
            }
        }
    }

    /// Four bars of Pacific Glass with a quiet pickup, one long press and
    /// a rocking upper voice. The ordinary loop renderer supplies the tails.
    func testGlassPhrase() throws {
        let scene = Scene.library[1]
        var hand = player(scene)
        hand.config.map = Keymap(root: 9, scale: .minor)
        let map = hand.config.map
        let notes: [(beat: Double, duration: Double, lane: Int, load: Double)] = [
            (0.08, 2.29, 7, 0.74), (0.56, 0.79, 4, 0.61), (1.53, 1.02, 2, 0.64),
            (2.62, 0.57, 1, 0.68), (3.26, 0.55, 2, 0.67),
            (4.05, 2.65, 4, 0.73), (4.53, 1.62, 6, 0.66), (5.06, 1.50, 8, 0.62),
            (6.81, 0.46, 9, 0.68), (7.34, 0.45, 8, 0.62),
            (8.08, 2.75, 6, 0.8), (9.52, 0.68, 3, 0.54),
            (10.93, 0.37, 8, 0.72), (11.43, 0.51, 6, 0.62),
            (12.06, 1.31, 4, 0.71), (12.82, 1.63, 2, 0.68), (13.52, 1.44, 0, 0.69),
        ]
        var previous = [Int]()
        var score = [BeatEvent]()
        for (bar, degree) in [5, 2, 4, 0].enumerated() {
            previous = map.chord(degree, after: previous)
            for hit in chord(previous, using: scene, map: map) {
                let start = Double(4 * bar)
                score.append(BeatEvent(beat: start, kind: .on, hit: hit))
                score.append(BeatEvent(beat: start + 2.92, kind: .off, hit: hit))
            }
        }
        for frame in 0...(16 * 75) {
            let t = Double(frame) / 120
            let beat = Double(frame) / 75
            var contacts = [PadFinger]()
            for (i, note) in notes.enumerated() {
                let u = (beat - note.beat) / note.duration
                guard (0..<1).contains(u) else { continue }
                let arc = sin(.pi * u)
                let wobble = note.duration < 1.5 ? 0 : 0.010 * arc * sin(t * 8.5 * .pi)
                let stage = note.beat != 8.08 || u < 0.24 || u > 0.74 ? 0 : ((0.43...0.57).contains(u) ? 2 : 1)
                contacts.append(
                    PadFinger(
                        id: i + 1, x: map.center(note.lane) + wobble, y: 0.31 + 0.20 * arc,
                        pressure: note.load * (0.84 + 0.16 * arc), area: 0.22 + 0.26 * arc,
                        deepPress: stage == 2 ? 1 : 0.25 * Double(stage), timestamp: t, pressureStage: stage))
            }
            for var event in hand.frame(contacts, at: t) {
                event.beat = beat
                score.append(event)
            }
        }
        XCTAssertTrue(score.contains { $0.hit.neural?.click?.stage == 2 })
        XCTAssertTrue(score.contains { $0.hit.neural?.articulation?.lfo != nil })
        XCTAssertTrue(score.allSatisfy { $0.hit.soundingPitch == $0.hit.pitch && $0.hit.strikes == nil })
        if ProcessInfo.processInfo.environment["PAD_PREVIEW"] == "1" {
            let url = URL(fileURLWithPath: "/private/tmp/instrumentmix18.wav")
            try Bounce.write(score.sorted { $0.beat < $1.beat }, beats: 16, bpm: 96,
                             parameters: scene.parameters(bpm: 96, volume: 1), to: url)
        }
    }
}
