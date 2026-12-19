import AVFoundation
import XCTest

@testable import Instrument

/// Backshore • four bars in A major at 90 BPM. To keep the editable song
/// and five listening mixes: PAD_BAND_AUDIO=1 swift test --filter DuetTakeAudioTests
@MainActor
final class DuetTakeAudioTests: XCTestCase {
    private let map = Keymap(root: 9, scale: .major)
    private let keep = ProcessInfo.processInfo.environment["PAD_BAND_AUDIO"] == "1"

    private func isolatedStudio() throws -> Studio {
        let suite = "DuetTakeAudioTests." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        addTeardownBlock {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        let studio = Studio(preferences: prefs, loopFile: folder.appendingPathComponent("current.loop"))
        studio.loop.onSave = {}
        return studio
    }

    // Play number keys 4, 3, 2, 1: Dmaj7, C♯m7, Bm7, Amaj7. Keep the
    // four-part chords under both the questions and the generated answers.
    private func chord(_ pitches: [Int], bar: Int) -> [Hit] {
        var layers = Scene.silk.layers
        for i in layers.indices where !layers[i].route.allows(.chords) { layers[i].enabled = false }
        return pitches.enumerated().map { i, pitch in
            let slide = 0.36 + 0.06 * Double(i)
            return Hit(id: 2 * (1 + bar * 4 + i), pitch: Double(pitch),
                       velocity: 0.35 + 0.43 * 0.53 + slide * 0.15, pressure: 0.43, slide: slide,
                       x: map.chordLane(for: pitch).map(map.center) ?? 0.5, layers: layers,
                       source: map, input: .chords, chordLevel: sqrt(3 / Double(pitches.count)))
        }
    }

    private func playerTake(_ song: Studio) -> [BeatEvent] {
        // Each little rise ends with a breath. The third bar anticipates
        // the long note, then the last call reverses the opening figure.
        let melody: [(start: Double, length: Double, lane: Int, load: Double)] = [
            (0.04, 0.40, 7, 0.71), (0.54, 0.33, 8, 0.65), (1.03, 0.61, 9, 0.76),
            (4.04, 0.62, 6, 0.72), (4.77, 0.20, 8, 0.68), (5.06, 0.55, 6, 0.71),
            (8.01, 0.38, 8, 0.73), (8.52, 0.19, 9, 0.67), (8.78, 0.86, 10, 0.78),
            (12.06, 0.37, 9, 0.72), (12.53, 0.31, 8, 0.66), (13.01, 0.62, 7, 0.73),
        ]
        var hand = HandEngine()
        hand.config.map = map
        hand.config.layers = song.scene.layers
        hand.config.settings = song.neural
        hand.config.pressureCurve = song.pressureCurve
        hand.config.blend = song.scene.blend
        var sensor = PadExpression(enhanced: true)
        var pitches = [Int](), keys = [Hit](), take = [BeatEvent]()
        let ticks = 80  // 120 Hz
        for tick in 0..<(song.loop.beats * ticks) {
            let beat = Double(tick) / Double(ticks)
            let time = beat * song.loop.secondsPerBeat
            let bar = tick / (4 * ticks)
            let offset = tick % (4 * ticks)
            if offset == 0 {
                pitches = map.chord(3 - bar, after: pitches)
                keys = chord(pitches, bar: bar)
                take += keys.map { BeatEvent(beat: beat, kind: .on, hit: $0) }
                _ = hand.setKeys(keys)
            } else if offset == 4 * ticks - 16 {
                take += keys.map { BeatEvent(beat: beat, kind: .off, hit: $0) }
                keys.removeAll()
                _ = hand.setKeys(keys)
            }
            var fingers = [PadFinger]()
            if let note = melody.last(where: { $0.start <= beat }), beat < note.start + note.length {
                let age = beat - note.start
                let left = note.length - age
                let swell = sin(.pi * age / note.length)
                let rock = unit((age - 0.16) / 0.20) * unit(left / 0.14) * sin(time * 2 * .pi * 5.25)
                let pressure = (note.load + 0.026 * swell) * (0.94 + 0.06 * unit(age / 0.06))
                    * (0.79 + 0.21 * unit(left / 0.15))
                fingers = [PadFinger(id: 1, x: map.center(note.lane) + 0.012 * rock, y: 0.42 + 0.23 * swell,
                                     pressure: pressure, area: 0.15 + 0.32 * pressure, timestamp: time)]
            }
            guard let frame = sensor.update(fingers) else { continue }
            for var event in hand.frame(frame, at: time) {
                event.beat = beat
                take.append(event)
            }
        }
        return take
    }

    func testBackshorePartnersAnswerTheRecordingAndReopenByteExactly() throws {
        let song = try isolatedStudio()
        defer { song.panic() }
        song.loop.bars = 4
        song.loop.bpm = 90
        song.keymap = map
        song.select(.silk)
        song.neural.vibratoCents = 18
        song.chordMix = 0.46
        song.volume = 0.76
        // Keep live Duet off so the listener can play over the printed parts.
        song.flow = FlowSettings(style: .answer, voice: .tines, fill: 0.68, mix: 0.80, follow: false, response: .echo)
        let player = playerTake(song)
        XCTAssertEqual(player.filter { $0.kind == .on && $0.hit.input == .pad }.count, 12)
        XCTAssertEqual(player.filter { $0.kind == .on && $0.hit.input == .chords }.count, 16)
        song.loop.load([player], persist: false)
        let lead = try render(song, name: keep ? "Lead" : nil)

        let parts: [(voice: FlowVoice, style: FlowStyle, role: FlowPart, level: Double)] = [
            (.percussion, .ripple, .rhythm, 0.65),
            (.ambient, .sway, .bed, 0.54),
            (.tines, .answer, .reply, 1.0),
        ]
        for (index, part) in parts.enumerated() {
            var settings = song.flow
            settings.voice = part.voice
            settings.style = part.style
            settings.bass = part.voice.isRhythm
            let loop = song.loop
            let revision = loop.revision
            let events = TakeArrangement.make(loop.snapshot()[0], settings: settings, map: map,
                                              bpm: loop.bpm, bars: loop.bars)
            let attacks = events.filter { $0.kind == .on }
            XCTAssertFalse(attacks.isEmpty, part.voice.rawValue)
            XCTAssertTrue(attacks.allSatisfy { $0.hit.flowPart == part.role })
            if part.role == .reply {
                for bar in 0..<loop.bars {
                    let answers = attacks.filter { Int($0.beat / 4) == bar }
                    XCTAssertEqual(answers.count, 3)
                    XCTAssertTrue(answers.allSatisfy { $0.beat >= Double(bar * 4 + 2) - 0.001 })
                    let cadence = try XCTUnwrap(answers.last)
                    let harmony = map.chord(3 - bar).map { $0 % 12 }
                    XCTAssertTrue(harmony.contains(Int(cadence.hit.pitch) % 12))
                }
            }
            XCTAssertTrue(loop.appendDuet(events, revision: revision))
            loop.setTakeMix(TakeMix(level: part.level), at: index + 1)
        }
        let full = try render(song, name: keep ? "All" : nil)
        XCTAssertFalse(full == lead)
        let reopened = try isolatedStudio()
        defer { reopened.panic() }
        let file = try PerformanceFile(song)
        if keep {
            let url = URL(fileURLWithPath: ".build/Backshore.instrupad")
            try file.write(to: url)
            try reopened.restorePerformance(PerformanceFile.read(from: url))
        } else {
            try reopened.restorePerformance(PerformanceFile.decode(JSONEncoder().encode(file)))
        }
        let loop = reopened.loop
        XCTAssertEqual(loop.count, parts.count + 1)
        XCTAssertEqual(loop.instruments, song.loop.instruments)
        XCTAssertTrue(try render(reopened) == full)

        // Muting the partners must recover every sample of the source,
        // including the tails wrapped into the opening beat.
        for (i, part) in parts.enumerated() {
            loop.setTakeMix(TakeMix(level: part.level, muted: true), at: i + 1)
        }
        XCTAssertTrue(try render(reopened) == lead)
        guard keep else { return }
        for (i, part) in parts.enumerated() {
            loop.setTakeMix(TakeMix(level: part.level), at: i + 1)
            let mix = try render(reopened, name: part.voice.rawValue)
            XCTAssertFalse(mix == lead, part.voice.rawValue)
            loop.setTakeMix(TakeMix(level: part.level, muted: true), at: i + 1)
        }
    }

    private func render(_ song: Studio, name: String? = nil) throws -> Data {
        let url = name.map { URL(fileURLWithPath: ".build/Band-\($0).wav") }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { if name == nil { try? FileManager.default.removeItem(at: url) } }
        let loop = song.loop
        try Bounce.write(loop.score, beats: loop.beats, bpm: loop.bpm, parameters: song.exportParameters, to: url)
        if let name {
            let file = try AVAudioFile(forReading: url)
            let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                     frameCapacity: AVAudioFrameCount(file.length)))
            try file.read(into: pcm)
            let channels = try XCTUnwrap(pcm.floatChannelData)
            var energy = 0.0, peak = 0.0
            for i in 0..<Int(pcm.frameLength) {
                let l = Double(channels[0][i]), r = Double(channels[1][i])
                energy += (l * l + r * r) / 2
                peak = max(peak, abs(l), abs(r))
            }
            let level = 10 * log10(energy / Double(pcm.frameLength))
            print("Band \(name) RMS \(level) dBFS, peak \(peak)")
            XCTAssertTrue((-45 ... -10).contains(level))
            XCTAssertLessThanOrEqual(peak, 0.781)
        }
        return try Data(contentsOf: url)
    }
}
