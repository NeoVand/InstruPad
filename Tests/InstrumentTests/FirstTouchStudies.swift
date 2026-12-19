import AVFoundation
import Resonator
import XCTest

@testable import Instrument

/// PAD_FIRST_TOUCH=1 swift test --filter FirstTouchStudies
/// Use PAD_FIRST_TOUCH=bank for a level and response check in browser order.
/// Identical input, factory Gentle dynamics, no normalization or prior loop tails.
final class FirstTouchStudies: XCTestCase {
    func testLandingAndPhrase() throws {
        let mode = ProcessInfo.processInfo.environment["PAD_FIRST_TOUCH"]
        if mode == "bank" {
            var index = ""
            for scene in Scene.library {
                try render(scene)
                index += scene.name + "\n"
            }
            try index.write(toFile: ".build/FirstTouch.txt", atomically: true, encoding: .utf8)
            return
        }
        if mode == "grid" {
            let bank = try XCTUnwrap(SynthBank.collections.first { $0.title == "Shared pulse" })
            for scene in bank.sounds { try render(scene) }
            return
        }
        guard mode == "1" else { return }
        let names = ["Silk", "Draemy", "Worn Felt", "Sunbreak", "Daybreak", "Morning Glass"]
        for name in names {
            try render(XCTUnwrap(Scene.library.first { $0.name == name }))
        }
    }

    // 96 BPM, 75 contact frames per beat. Four bars after the opening
    // swell: detached taps, overlapping fingers, Bm7 to Dadd9 on number keys.
    private let notes: [(beat: Double, length: Double, lane: Int, load: Double)] = [
        (8, 0.27, 5, 0.56), (8.5, 0.30, 7, 0.62), (9, 0.38, 8, 0.70),
        (9.76, 0.20, 9, 0.65), (10, 0.32, 8, 0.62), (10.52, 0.93, 7, 0.68),
        (12, 2.86, 0, 0.64), (12.24, 1.86, 3, 0.59), (12.53, 2.42, 6, 0.72),
        (14.97, 0.41, 5, 0.63), (15.49, 0.28, 3, 0.62),
        (16.04, 1.24, 7, 0.71), (17.52, 0.31, 8, 0.64), (18, 1.36, 9, 0.77),
        (19.48, 0.34, 8, 0.68), (20.04, 0.69, 7, 0.72), (20.82, 0.38, 6, 0.64),
        (21.43, 2.09, 5, 0.68),
    ]

    private func gestures(_ tick: Int, map: Keymap, pad: inout PadExpression) -> [PadFinger]? {
        let time = Double(tick) / 120
        let beat = Double(tick) / 75
        func ease(_ t: Double) -> Double {
            let x = unit(t)
            return x * x * (3 - 2 * x)
        }
        if beat < 7 {
            let pressure = 0.43 + 0.10 * ease(beat / 2) + 0.24 * ease((beat - 2) / 3)
                - 0.34 * ease(beat - 6)
            let travel = ease((beat - 3) / 2) * ease((6.7 - beat) / 0.7)
            let stage = travel == 1 ? 2 : (travel > 0 ? 1 : 0)
            _ = pad.pressure(stage: stage, value: travel, time: time)
            let rock = ease(beat - 3) * ease(7 - beat) * sin(2 * .pi * 5.2 * time)
            return pad.update([PadFinger(
                id: 1, x: map.center(5) + 0.009 * rock, y: 0.44,
                pressure: pressure, area: 0.13 + 0.34 * pressure, timestamp: time)])
        }
        var fingers = [PadFinger]()
        for (i, note) in notes.enumerated() {
            let age = beat - note.beat, left = note.length - age
            guard age >= 0, left > 0 else { continue }
            let arc = sin(.pi * age / note.length)
            let rock = ease((age - 0.4) / 0.4) * ease(left / 0.25) * sin(2 * .pi * 5.1 * time)
            let load = note.load * (0.92 + 0.08 * ease(age / 0.075)) + 0.025 * arc
            fingers.append(PadFinger(
                id: i + 2, x: map.center(note.lane) + 0.011 * rock, y: 0.36 + 0.17 * arc,
                pressure: load, area: 0.13 + 0.34 * load, timestamp: time))
        }
        return pad.update(fingers)
    }

    private func render(_ scene: Scene) throws {
        let rate = 48_000.0
        let ticks = 28 * 75
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(ticks * 400)))
        buffer.frameLength = buffer.frameCapacity
        let channels = try XCTUnwrap(buffer.floatChannelData)
        let synth = Synth(rate: rate)
        rsSet(synth.ptr, scene.parameters(bpm: 96, volume: 0.74))
        var hand = HandEngine()
        hand.config.layers = scene.layers
        hand.config.blend = scene.blend
        hand.config.palette = scene.palette
        let map = hand.config.map
        var pad = PadExpression(enhanced: true)
        var keys = [Hit]()
        var pitches = [Int]()
        var layers = scene.layers
        for i in layers.indices where !layers[i].route.allows(.chords) { layers[i].enabled = false }
        for tick in 0..<ticks {
            if tick == 16 * 75 || tick == 20 * 75 {
                pitches = map.chord(tick == 16 * 75 ? 4 : 5, after: pitches)
                for (i, pitch) in pitches.enumerated() {
                    let y = 0.36 + Double(i) * 0.06
                    let hit = Hit(
                        id: 2 * (tick + i), pitch: Double(pitch), velocity: 0.35 + 0.43 * 0.53 + y * 0.15,
                        pressure: 0.43, slide: y, x: map.chordLane(for: pitch).map(map.center) ?? 0.5,
                        layers: layers, source: map, input: .chords, chordLevel: sqrt(3 / Double(pitches.count)))
                    keys.append(hit)
                    Instrument.perform(BeatEvent(beat: 0, kind: .on, hit: hit), on: synth.ptr)
                }
                _ = hand.setKeys(keys)
            } else if tick == 20 * 75 - 22 || tick == 24 * 75 - 44 {
                for hit in keys { Instrument.perform(BeatEvent(beat: 0, kind: .off, hit: hit), on: synth.ptr) }
                keys.removeAll()
                _ = hand.setKeys(keys)
            }
            if let fingers = gestures(tick, map: map, pad: &pad) {
                for event in hand.frame(fingers, at: Double(tick) / 120) {
                    Instrument.perform(event, on: synth.ptr)
                }
            }
            rsRender(synth.ptr, channels[0] + tick * 400, channels[1] + tick * 400, 400)
        }
        XCTAssertTrue(hand.active.isEmpty)
        var peak = 0.0
        var onset: Int?
        let powers = (0..<(ticks * 400)).map { i -> Double in
            let l = Double(channels[0][i]), r = Double(channels[1][i])
            peak = max(peak, abs(l), abs(r))
            if onset == nil && peak >= 0.001 { onset = i }
            return (l * l + r * r) / 2
        }
        XCTAssertTrue(powers.allSatisfy(\.isFinite), scene.name)
        XCTAssertLessThanOrEqual(peak, 0.781, scene.name)
        let first = try XCTUnwrap(onset)
        XCTAssertLessThan(first, 30_000, scene.name)
        func rms(_ beats: Range<Int>) -> Double {
            let samples = powers[(beats.lowerBound * 30_000)..<(beats.upperBound * 30_000)]
            return 10 * log10(max(1e-14, samples.reduce(0, +) / Double(samples.count)))
        }
        let light = rms(0..<1), deep = rms(5..<6), taps = rms(8..<12)
        let overlap = rms(12..<16), chords = rms(16..<24)
        // A full swell needs room to grow. Compare the two polyphonic
        // passages, since a short detached tap has a much lower duty cycle.
        XCTAssertGreaterThan(deep - light, 12, "\(scene.name) lost its gentle landing")
        XCTAssertGreaterThan(taps, -42, "\(scene.name) lost the short notes")
        XCTAssertGreaterThan(min(overlap, chords), -38, "\(scene.name) lost a part")
        XCTAssertLessThan(abs(chords - overlap), 6, "\(scene.name) jumped at the chord")
        let windows = [
            ("light", light), ("lean", rms(1..<3)), ("click", rms(3..<5)), ("deep", deep),
            ("taps", taps), ("overlap", overlap), ("chords", chords), ("tail", rms(24..<28)),
        ]
        let levels = windows.map { label, db in
            return "\(label) " + String(format: "%.1f", db)
        }
        let summary = String(format: "first -60 dBFS %.1f ms, peak %.3f", Double(first) / 48, peak)
        print("\(scene.name): \(summary), RMS dBFS " + levels.joined(separator: ", "))
        let slug = scene.name.replacingOccurrences(of: " ", with: "")
        let url = URL(fileURLWithPath: ".build/FirstTouch-\(slug).wav")
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 24, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ])
        try file.write(from: buffer)
    }
}
