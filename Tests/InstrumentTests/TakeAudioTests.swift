import AVFoundation
import Resonator
import XCTest
@testable import Instrument

/// Real stereo bounces, with no Studio, preference store or audio device.
@MainActor final class TakeAudioTests: XCTestCase {
    private let map = Keymap(root: 2, scale: .major)

    private func withLooper(_ body: (Looper) throws -> Void) throws {
        let ptr = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(ptr) }
        let loop = Looper(ptr: ptr)
        loop.bars = 1
        loop.bpm = 120
        loop.revoice(map)
        try body(loop)
    }

    private func note(_ id: Int, _ pitch: Int, at beat: Double, length: Double,
                      layers: [Layer], pressure: Double = 0.64, input: Routing = .keys,
                      part: FlowPart? = nil) -> [BeatEvent] {
        let hit = Hit(id: id, pitch: Double(pitch), velocity: 0.74, pressure: pressure, slide: 0.53,
                      x: 0.50, layers: layers, source: map, input: input, flowPart: part,
                      chordLevel: input == .chords && part == nil ? 0.80 : nil,
                      flowMix: part == nil ? nil : 0.60)
        return [BeatEvent(beat: beat, kind: .on, hit: hit),
                BeatEvent(beat: beat + length, kind: .off, hit: hit)]
    }

    private struct Audio {
        let bytes: Data
        let rms: Double
        let peak: Double
    }

    private func render(_ loop: Looper, _ controls: RSControls, name: String? = nil) throws -> Audio {
        let url = name.map { URL(fileURLWithPath: ".build/Take-\($0).wav") }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { if name == nil { try? FileManager.default.removeItem(at: url) } }
        try Bounce.write(loop.score, beats: loop.beats, bpm: loop.bpm, parameters: controls, to: url)
        let file = try AVAudioFile(forReading: url)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                    frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let channels = try XCTUnwrap(buffer.floatChannelData)
        var energy = 0.0, peak = 0.0
        for i in 0..<Int(buffer.frameLength) {
            let l = Double(channels[0][i]), r = Double(channels[1][i])
            energy += (l * l + r * r) / 2
            peak = max(peak, abs(l), abs(r))
        }
        return Audio(bytes: try Data(contentsOf: url), rms: sqrt(energy / Double(buffer.frameLength)), peak: peak)
    }

    func testInaudibleTakeCannotStealVoicesOrDriveTheCompressor() throws {
        try withLooper { loop in
            var controls = Scene.silk.parameters(bpm: loop.bpm, volume: 0.72)
            controls.compression = 0.93
            let lead = note(7, 62, at: 0, length: 3.72, layers: [Layer(0, 0.64)])
            loop.load([lead], persist: false)
            let expected = try render(loop, controls)
            XCTAssertGreaterThan(expected.rms, 0.001)
            // 120 attackers after the lead would exhaust the voice pool even
            // if merely given a zero output gain. They must never reach DSP.
            let cluster = (0..<40).flatMap { i in
                note(50 + i, 42 + i, at: 0.30, length: 2.60, layers: [Layer(0, 1), Layer(3, 1), Layer(4, 1)])
            }
            loop.load([lead, cluster], persist: false)
            for strip in [TakeMix(muted: true), TakeMix(level: 0), TakeMix()] {
                loop.setTakeMix(strip, at: 1)
                loop.setTakeMix(TakeMix(solo: strip == TakeMix()), at: 0)
                XCTAssertFalse(loop.isTakeAudible(1))
                XCTAssertEqual(loop.score.count, lead.count)
                XCTAssertTrue(try render(loop, controls).bytes == expected.bytes)
            }
            loop.clearSolos()
            XCTAssertTrue(loop.isTakeAudible(1))
            loop.setTakeMix(TakeMix(muted: true), at: 1)
            loop.setTakeMix(TakeMix(level: 0), at: 0)
            XCTAssertTrue(loop.score.isEmpty)
            XCTAssertLessThan(try render(loop, controls).peak, 0.000001)
        }
    }

    func testHalfLevelIsSixDecibelsOnTheDryMixIncludingChordAndDuetBuses() throws {
        try withLooper { loop in
            var dry = Scene.silk.parameters(bpm: loop.bpm, volume: 0.54)
            dry.delay = 0
            dry.reverb = 0
            dry.compression = 0
            dry.drive = 0
            let voice = [Layer(0, 0.34)]
            let take = note(1, 62, at: 0, length: 0.81, layers: voice)
                + note(2, 54, at: 1.10, length: 0.86, layers: voice, input: .chords)
                + note(3, 69, at: 2.26, length: 1.03, layers: voice, input: .chords, part: .reply)
            loop.load([take], persist: false)
            let full = try render(loop, dry)
            loop.setTakeMix(TakeMix(level: 0.50), at: 0)
            let half = try render(loop, dry)
            XCTAssertGreaterThan(half.rms, 0.001)
            XCTAssertEqual(20 * log10(half.rms / full.rms), -6.02, accuracy: 0.25)
            loop.resetTakeMix()
            XCTAssertTrue(try render(loop, dry).bytes == full.bytes)
        }
    }

    func testReopenedMixAndRestoredRecordedSoundAreByteExact() throws {
        try withLooper { loop in
            let controls = Scene.silk.parameters(bpm: loop.bpm, volume: 0.66)
            let bed = note(1, 50, at: 0, length: 3.53, layers: [Layer(4, 0.55)])
            let line = note(2, 69, at: 0.26, length: 1.43, layers: [Layer(5, 0.62)])
                + note(3, 66, at: 2.04, length: 1.54, layers: [Layer(5, 0.62)])
            loop.load([bed, line], persist: false)
            let original = try render(loop, controls)
            loop.setTakeMix(TakeMix(level: 0.38), at: 0)
            loop.setTakeScene(try scene("Paper Lantern"), at: 1)
            XCTAssertTrue(loop.instruments[1].mix.pinned)
            let changed = try render(loop, controls)
            XCTAssertFalse(changed.bytes == original.bytes)
            let saved = try JSONEncoder().encode(loop.instruments)
            let reopened = try JSONDecoder().decode([PlaybackSound].self, from: saved)
            loop.load(loop.snapshot(), persist: false, instruments: reopened)
            XCTAssertTrue(try render(loop, controls).bytes == changed.bytes)
            loop.resetTakeMix()
            XCTAssertFalse(loop.instruments[1].isOriginal)
            loop.setTakeScene(nil, at: 1)
            XCTAssertTrue(try render(loop, controls).bytes == original.bytes)
        }
    }

    private func scene(_ name: String) throws -> Scene {
        try XCTUnwrap(SynthBank.scenes.first { $0.name == name })
    }

    /// PAD_TAKE_AUDIO=1 swift test -c release --filter TakeAudioTests
    /// Four bars of a single performance. Only the take mixer changes.
    func testListenToTheSamePhraseFourWays() throws {
        guard ProcessInfo.processInfo.environment["PAD_TAKE_AUDIO"] == "1" else { return }
        try withLooper { loop in
            loop.bars = 4
            loop.bpm = 96
            let keys = try scene("Moon Pool")
            let bass = try scene("Undercurrent")
            let lead = try scene("Wind Harp")
            var broken = [BeatEvent](), roots = [BeatEvent]()
            // Bm7, Gmaj7, Dmaj9, A7. Leave an eighth free before the turnaround.
            let chords = [[54, 57, 59, 62], [55, 59, 62, 66], [52, 54, 57, 61], [52, 55, 57, 61]]
            for bar in chords.indices {
                let start = Double(bar * 4)
                let root = [47, 43, 50, 45][bar]
                roots += note(200 + bar, root, at: start + 0.025, length: bar == 3 ? 2.42 : 3.18,
                              layers: bass.layers, pressure: 0.45)
                for (i, key) in [0, 2, 1, 3, 2, 1, 3, 2].enumerated() where bar != 3 || i < 7 {
                    let beat = start + Double(i) / 2 + (i.isMultiple(of: 2) ? 0 : 0.022)
                    broken += note(100 + bar * 8 + i, chords[bar][key], at: beat, length: 0.42,
                                   layers: keys.layers, pressure: i.isMultiple(of: 4) ? 0.63 : 0.49, input: .chords)
                }
            }
            loop.load([broken, roots, melody(lead, bpm: loop.bpm)], persist: false)
            var controls = keys.parameters(bpm: loop.bpm, volume: 0.72)
            controls.chords = 0.51
            @MainActor func listen(_ name: String) throws {
                let audio = try render(loop, controls, name: name)
                print("Take \(name) RMS \(20 * log10(audio.rms)) dBFS, peak \(audio.peak)")
                XCTAssertGreaterThan(audio.rms, 0.004)
                XCTAssertLessThanOrEqual(audio.peak, 0.781)
            }
            try listen("All")
            loop.setTakeMix(TakeMix(solo: true), at: 2)
            try listen("Solo")
            loop.setTakeMix(TakeMix(muted: true), at: 2)
            try listen("MinusLead")
            loop.resetTakeMix()
            loop.setTakeScene(try scene("Paper Lantern"), at: 2)
            try listen("Revoiced")
        }
    }

    private func melody(_ scene: Scene, bpm: Int) -> [BeatEvent] {
        var hand = HandEngine()
        hand.config.map = map
        hand.config.layers = scene.layers
        hand.config.blend = scene.blend
        hand.config.splitOctaves = true
        let line: [(start: Double, length: Double, lane: Int)] = [
            (0.56, 0.36, 2), (1.02, 0.45, 4), (1.54, 1.72, 5), (3.54, 0.37, 4),
            (4.04, 1.23, 2), (5.46, 0.38, 1), (5.99, 1.43, 0),
            (8.04, 0.87, 1), (9.04, 0.41, 2), (9.54, 1.28, 4), (11.02, 0.71, 6),
            (12.04, 1.21, 5), (13.44, 0.49, 4), (14.06, 1.35, 1),
        ]
        var events = [BeatEvent]()
        for tick in 0..<(16 * 60) {
            let beat = Double(tick) / 60, time = beat * 60 / Double(bpm)
            var fingers = [PadFinger]()
            for (i, note) in line.enumerated() where beat >= note.start && beat < note.start + note.length {
                let age = beat - note.start
                let swell = sin(.pi * age / note.length)
                let rock = unit((age - 0.36) / 0.44) * swell * sin(2 * .pi * 5.2 * time)
                fingers.append(PadFinger(id: i + 1, x: map.center(note.lane) + 0.013 * rock,
                                         y: 0.64 + 0.13 * swell, pressure: 0.55 + 0.17 * swell,
                                         area: 0.24 + 0.09 * swell, timestamp: time))
            }
            for var event in hand.frame(fingers, at: time) {
                event.beat = beat
                events.append(event)
            }
        }
        return events
    }
}
