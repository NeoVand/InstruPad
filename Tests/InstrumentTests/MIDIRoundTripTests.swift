import AudioToolbox
import AVFoundation
import Foundation
import XCTest

@testable import Instrument

/// Use Apple's SMF reader as the other end of the exchange. No MusicPlayer,
/// virtual endpoint, output device, or saved session is opened.
@MainActor
final class MIDIRoundTripTests: XCTestCase {
    private struct Note {
        let track: UInt32
        let beat: Double
        let message: MIDINoteMessage
    }

    private struct Control {
        let beat: Double
        let message: MIDIChannelMessage
    }

    private struct Score {
        let bpm: Int
        var notes = [Note]()
        var controls = [Control]()
        var pitches: [UInt8] { notes.map { $0.message.note }.sorted() }
    }

    private func check(_ status: OSStatus) throws {
        if status != noErr { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    private func read(_ data: Data, bpm: Int, tracks: Int) throws -> Score {
        // Format 1, conductor plus the musical tracks, 960 ticks to a quarter.
        let header: [UInt8] = [77, 84, 104, 100, 0, 0, 0, 6, 0, 1, 0, UInt8(tracks + 1), 3, 192]
        XCTAssertEqual(Array(data.prefix(header.count)), header)
        XCTAssertNotNil(data.range(of: Data([0xff, 0x58, 4, 4, 2, 24, 8])))  // 4/4

        var created: MusicSequence?
        try check(NewMusicSequence(&created))
        let sequence = try XCTUnwrap(created)
        defer { DisposeMusicSequence(sequence) }
        try check(MusicSequenceFileLoadData(sequence, data as CFData, .midiType, []))
        var seconds = 0.0
        try check(MusicSequenceGetSecondsForBeats(sequence, 4, &seconds))
        XCTAssertEqual(seconds, 240 / Double(bpm), accuracy: 0.000005)
        var count: UInt32 = 0
        try check(MusicSequenceGetTrackCount(sequence, &count))
        guard seconds.isFinite, seconds > 0 else { throw CocoaError(.fileReadCorruptFile) }
        var score = Score(bpm: Int((240 / seconds).rounded()))
        for index in 0..<count {
            var track: MusicTrack?
            try check(MusicSequenceGetIndTrack(sequence, index, &track))
            var createdIterator: MusicEventIterator?
            try check(NewMusicEventIterator(XCTUnwrap(track), &createdIterator))
            let iterator = try XCTUnwrap(createdIterator)
            defer { DisposeMusicEventIterator(iterator) }
            while true {
                var hasEvent = DarwinBoolean(false)
                try check(MusicEventIteratorHasCurrentEvent(iterator, &hasEvent))
                if !hasEvent.boolValue { break }
                var beat = 0.0, type = MusicEventType(), size: UInt32 = 0
                var bytes: UnsafeRawPointer?
                try check(MusicEventIteratorGetEventInfo(iterator, &beat, &type, &bytes, &size))
                if let bytes, type == kMusicEventType_MIDINoteMessage, size >= MemoryLayout<MIDINoteMessage>.size {
                    let note = bytes.loadUnaligned(as: MIDINoteMessage.self)
                    XCTAssertGreaterThan(note.duration, 0)
                    XCTAssertGreaterThan(note.velocity, 0)
                    score.notes.append(Note(track: index, beat: beat, message: note))
                } else if let bytes, type == kMusicEventType_MIDIChannelMessage,
                          size >= MemoryLayout<MIDIChannelMessage>.size {
                    score.controls.append(Control(beat: beat, message: bytes.loadUnaligned(as: MIDIChannelMessage.self)))
                }
                try check(MusicEventIteratorNextEvent(iterator))
            }
        }
        XCTAssertEqual(Set(score.notes.map(\.track)).count, tracks)
        return score
    }

    private func isolatedStudio() throws -> Studio {
        let name = "MIDIRoundTripTests." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        addTeardownBlock {
            UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: folder)
        }
        let studio = Studio(preferences: prefs, loopFile: folder.appendingPathComponent("current.loop"))
        studio.loop.onSave = {}
        return studio
    }

    // One finger over a two-note chord and an overlapping Duet response.
    // The drum and response deliberately reuse the first finger's raw ID.
    private func example() throws -> Studio {
        let s = try isolatedStudio()
        let d = Keymap(root: 2, scale: .major)
        s.keymap = Keymap(root: 4, scale: .major)
        s.mpeRoute = .slide
        s.loop.bars = 1
        s.loop.bpm = 103
        s.chordMix = 0.83
        s.flow.mix = 0.78
        func gate(_ id: Int, _ pitch: Double, _ start: Double, _ end: Double,
                  _ input: Routing, _ part: FlowPart? = nil) -> [BeatEvent] {
            let patch = part == .rhythm ? Drum.shaker.rawValue : 2
            let hit = Hit(id: id, pitch: pitch, velocity: 0.78, pressure: 0.30, slide: 0.24,
                          x: 0.5, layers: [Layer(patch, 0.72)], source: d, input: input,
                          flowPart: part, flowMix: part == nil ? nil : 0.60)
            return [BeatEvent(beat: start, kind: .on, hit: hit), BeatEvent(beat: end, kind: .off, hit: hit)]
        }
        var player = gate(1, 62, 0.375, 2.125, .pad)
        var pressed = player[0].hit
        pressed.pressure = 0.87
        pressed.slide = 0.76
        pressed.neural = NeuralTone(values: .zero, speed: 0, area: 0, deep: 0, stretchCents: 100)
        player.append(BeatEvent(beat: 1.125, kind: .move, hit: pressed))
        player += gate(2, 50, 0, 3, .chords) + gate(3, 57, 0, 3, .chords)
        player.sort { $0.beat < $1.beat }
        let reply = gate(1, 69, 1.5, 2.75, .chords, .reply)
        let shaker = gate(1, 82, 0.5, 0.625, .chords, .rhythm)
        s.loop.load([player, reply, shaker, gate(4, 42, 0, 1, .keys)], persist: false)
        s.loop.setTakeMix(TakeMix(muted: true), at: 3)
        return s
    }

    func testNamedTracksRetuneMusicButKeepPercussionAndOriginalGates() throws {
        let s = try example()
        let before = try PerformanceFile(s)
        let revision = s.loop.revision
        let data = try s.midiExport().data(.tracks)
        let score = try read(data, bpm: 103, tracks: 4)
        for label in ["01 Melody", "01 Chords", "02 Duet", "03 Drums"] {
            XCTAssertNotNil(data.range(of: Data(label.utf8)), label)
        }
        XCTAssertEqual(score.pitches, [52, 59, 64, 70, 71])
        let lead = try XCTUnwrap(score.notes.first { $0.message.note == 64 })
        XCTAssertEqual(lead.beat, 0.375, accuracy: 0.00001)
        XCTAssertEqual(lead.message.duration, 1.75, accuracy: 0.00001)
        let drums = score.notes.filter { $0.message.channel == 9 }
        XCTAssertEqual(drums.map { $0.message.note }, [70])
        XCTAssertEqual(try XCTUnwrap(drums.first).message.duration, 0.125, accuracy: 0.00001)
        XCTAssertFalse(s.midi.active)
        XCTAssertFalse(s.loop.playing)
        XCTAssertEqual(s.loop.revision, revision)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        XCTAssertTrue(try encoder.encode(before) == encoder.encode(PerformanceFile(s)))
    }

    func testMPEReadbackHasIndependentExpressionOnTheHeldLead() throws {
        let s = try example()
        let data = try s.midiExport().data(.mpe)
        XCTAssertNotNil(data.range(of: Data("InstruPad MPE".utf8)))
        let score = try read(data, bpm: 103, tracks: 1)
        XCTAssertEqual(score.pitches, [52, 59, 64, 71])
        let channels = Set(score.notes.map { $0.message.channel })
        XCTAssertEqual(channels.count, 4)
        XCTAssertFalse(channels.contains(0))
        var ranges = Set<UInt8>()
        for control in score.controls {
            let message = control.message
            if (message.status & 0xf0) == 0xb0, message.data1 == 6, message.data2 == 48 {
                ranges.insert(message.status & 15)
            }
        }
        XCTAssertEqual(ranges, Set(UInt8(1)...15))
        let lead = try XCTUnwrap(score.notes.first { $0.message.note == 64 })
        XCTAssertEqual(lead.message.duration, 1.75, accuracy: 0.00001)
        let member = lead.message.channel
        let motion: [MIDIChannelMessage] = score.controls.filter { abs($0.beat - 1.125) < 0.001 }.map(\.message)
        XCTAssertTrue(motion.contains { $0.status == (0xd0 | member) && $0.data1 > 80 })
        XCTAssertTrue(motion.contains { $0.status == (0xb0 | member) && $0.data1 == 74 && $0.data2 == 97 })
        let bend = try XCTUnwrap(motion.first { $0.status == (0xe0 | member) })
        XCTAssertEqual(Int(bend.data1) + 128 * Int(bend.data2), 8363)
        XCTAssertFalse(s.midi.active)
    }

    func testSnapshotFreezesLevelsAndSoloMembershipBeforeLaterEdits() throws {
        let s = try example()
        let original = s.midiExport()
        s.loop.setTakeMix(TakeMix(level: 0.5, solo: true), at: 0)
        s.chordMix = 0.33
        let solo = s.midiExport()
        s.loop.resetTakeMix()
        s.flow.mix = 0.26
        s.loop.setTakeMix(TakeMix(solo: true), at: 1)
        let partner = s.midiExport()
        s.loop.bpm = 120
        s.keymap.root = 3
        let full = try read(original.data(.tracks), bpm: 103, tracks: 4)
        let quiet = try read(solo.data(.tracks), bpm: 103, tracks: 2)
        let reply = try read(partner.data(.tracks), bpm: 103, tracks: 1)
        XCTAssertEqual(quiet.pitches, [52, 59, 64])
        XCTAssertEqual(reply.pitches, [71])
        // At a 78% strike, half the take level gives velocity 50, or 16
        // through a 33% chord return. The partner uses its own 26% return.
        XCTAssertEqual(quiet.notes.map { $0.message.velocity }.sorted(), [16, 16, 50])
        XCTAssertEqual(reply.notes.first?.message.velocity, 26)
        XCTAssertEqual(full.pitches, [52, 59, 64, 70, 71])
    }

    /// Run with PAD_BAND_AUDIO=1 PAD_MIDI_DEMO=1 after including DuetTakeAudioTests.
    func testExportEditableBackshoreExamples() throws {
        guard ProcessInfo.processInfo.environment["PAD_MIDI_DEMO"] == "1" else { return }
        let s = try isolatedStudio()
        let base = URL(fileURLWithPath: ".build", isDirectory: true)
        try s.restorePerformance(PerformanceFile.read(from: base.appendingPathComponent("Backshore.instrupad")))
        let export = s.midiExport()
        let tracks = try export.data(.tracks)
        let mpe = try export.data(.mpe)
        let saved = base.appendingPathComponent("Backshore-Tracks.mid")
        try tracks.write(to: saved, options: .atomic)
        let ordinary = try read(Data(contentsOf: saved), bpm: 90, tracks: 5)
        let expressive = try read(mpe, bpm: 90, tracks: 1)
        let pitched = ordinary.notes.filter { $0.message.channel != 9 }
        XCTAssertEqual(pitched.map { $0.message.note }.sorted(), expressive.pitches)
        XCTAssertTrue(ordinary.notes.contains { $0.message.channel == 9 })
        XCTAssertTrue(expressive.controls.contains { $0.message.status & 0xf0 == 0xd0 && $0.beat > 0 })
        print("Backshore MIDI: \(ordinary.notes.count) notes, \(expressive.notes.count) pitched, "
              + "\(expressive.controls.count) MPE controls")
        try mpe.write(to: base.appendingPathComponent("Backshore-MPE.mid"), options: .atomic)
        let isolated = try export.prepare().selecting([.melody]).data(.mpe, route: .neural)
        let melody = try read(isolated, bpm: 90, tracks: 1)
        XCTAssertEqual(melody.notes.count, 12)
        XCTAssertEqual(melody.pitches, ordinary.notes.filter { $0.message.channel == 0 }.map { $0.message.note }.sorted())
        XCTAssertTrue(melody.controls.contains { $0.message.status & 0xf0 == 0xb0 && $0.message.data1 == 74 && $0.beat > 0 })
        XCTAssertTrue(melody.controls.contains { $0.message.status & 0xf0 == 0xe0 && $0.beat > 0 })
        try isolated.write(to: base.appendingPathComponent("Backshore-Lead-MPE.mid"), options: .atomic)
        try recut(ordinary, to: base.appendingPathComponent("Backshore-Recut.wav"))
    }

    /// A second arrangement from the saved SMF alone. No recorded patches,
    /// Duet generator or source gestures are available on this side. Preserve
    /// every imported gate, onset and velocity, including the drummer's swing.
    private func recut(_ score: Score, to url: URL) throws {
        func stack(_ name: String) throws -> [Layer] {
            try XCTUnwrap(SynthBank.scenes.first { $0.name == name }).layers
        }
        let glass = try stack("Cut Crystal")
        let keys = try stack("Moon Pool")
        let bass = try stack("Undercurrent")
        let strings = try stack("Wind Harp")
        let air = try stack("Air Column")
        let kit: [UInt8: Drum] = [36: .kick, 38: .snare, 42: .hat, 64: .hand, 76: .wood, 70: .shaker]
        var played = Set<UInt8>()
        var events = [BeatEvent]()
        let chords = score.notes.filter { $0.message.channel == 1 }
        for (i, note) in score.notes.enumerated() {
            let channel = note.message.channel
            let pitch = note.message.note
            let v = Double(note.message.velocity) / 127
            let gate = Double(note.message.duration)
            let layers: [Layer]
            var trim = 1.0
            switch channel {
            case 0: // A struck string with a crystal attack on the left.
                layers = [Layer(3, 0.62, pan: -0.22), glass[0], glass[1]]
            case 1: // Double just the lowest voice of each chord below the keys.
                let bottom = !chords.contains { $0.beat == note.beat && $0.message.note < pitch }
                layers = bottom ? [bass[0], bass[1], keys[0]] : [keys[0], keys[1]]
                trim = bottom ? 0.72 : 0.56
            case 2: // Long Duet holds follow one shared pulse.
                layers = [strings[0], strings[1]]
                trim = 0.42
            case 3: // Short answers on the right with a breath-shaped envelope.
                layers = [Layer(15, 0.72, pan: 0.22), air[0], strings[2]]
                trim = 0.85
            case 9:
                let drum = try XCTUnwrap(kit[pitch])
                played.insert(pitch)
                layers = [Layer(drum.rawValue, drum.level, pan: drum.pan)]
                trim = 0.82
            default:
                return XCTFail("Unexpected Backshore channel \(channel + 1)")
            }
            let pressure = sqrt(v)
            var hit = Hit(id: i + 1, pitch: Double(pitch), velocity: v, pressure: pressure,
                          slide: 0.38 + 0.32 * v, x: 0.5, layers: layers, input: .keys, takeLevel: trim)
            events.append(BeatEvent(beat: note.beat, kind: .on, hit: hit))
            if channel == 3 {
                for step in 1..<12 {
                    let phase = Double(step) / 12
                    hit.pressure = pressure * (0.94 + 0.23 * sin(.pi * phase) - 0.33 * phase * phase)
                    hit.slide = 0.43 + 0.27 * sin(.pi * phase)
                    events.append(BeatEvent(beat: note.beat + gate * phase, kind: .move, hit: hit))
                }
            }
            events.append(BeatEvent(beat: note.beat + gate, kind: .off, hit: hit))
        }
        XCTAssertEqual(played, [64, 70, 76])
        events.sort { $0.beat < $1.beat }
        let last = try XCTUnwrap(events.last)
        let beats = Int(ceil((last.beat - 0.00001) / 4)) * 4
        XCTAssertEqual(beats, 16)
        let room = Scene(name: "Backshore Recut", layers: glass, tone: 0.56, attack: 0.055, release: 0.47,
                         vibrato: 0.08, reverb: 0.46, delay: 0.14, feedback: 0.29, compression: 0.30, drive: 0.02)
        // Match the original performance's loudness for the A/B. The new
        // strings and bass ring out longer than the recorded Silk attacks.
        try Bounce.write(events, beats: beats, bpm: score.bpm,
                         parameters: room.parameters(bpm: score.bpm, volume: 0.47), to: url)
        let file = try AVAudioFile(forReading: url)
        XCTAssertEqual(file.processingFormat.channelCount, 2)
        XCTAssertEqual(file.length, 512_000)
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
        print("Backshore Recut RMS \(level) dBFS, peak \(peak)")
        XCTAssertTrue((-40 ... -10).contains(level))
        XCTAssertLessThanOrEqual(peak, 0.781)
    }
}
