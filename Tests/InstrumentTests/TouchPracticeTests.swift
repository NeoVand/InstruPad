import AVFoundation
import XCTest

@testable import Instrument

final class TouchPracticeTests: XCTestCase {
    func testEveryScaleAndPitchModeCanSlideFromEitherEdgeAndReturn() {
        for scale in Scale.allCases {
            for mode in PitchMode.allCases {
                for lane in [0, 10] {
                    let map = Keymap(root: lane == 0 ? 0 : 11, octave: lane == 0 ? -2 : 2,
                                     scale: scale, mode: mode)
                    let events = TouchPractice.score(map, lane: lane)
                    let origin = map.center(lane)
                    let tag = "\(scale) \(mode) from \(lane)"
                    XCTAssertEqual(events.first?.hit.x, origin, tag)
                    XCTAssertEqual(events.last?.hit.x, origin, tag)
                    XCTAssertEqual(Set(events.map { map.index($0.hit.x) }).count, 3, tag)
                    XCTAssertTrue(events.allSatisfy { event in
                        let hit = event.hit
                        guard (0...1).contains(hit.x), (0...1).contains(hit.slide) else { return false }
                        if mode == .free || mode == .glide {
                            return abs(hit.pitch - map.bend(hit.x, from: origin)) < 0.00001
                        }
                        // Guided crossings require an extra 15% of a lane.
                        guard let key = (0..<map.count).first(where: { Double(map.pitch($0)) == hit.pitch })
                        else { return false }
                        return abs(map.center(key) - hit.x) * Double(map.count) <= 0.651
                    }, tag)
                }
            }
        }
    }

    @MainActor func testLampFollowsTheSentTouchAndStopsWithTheGuide() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        let phrase = TouchPractice.score(s.keymap, lane: 5)
        for stage in 0...2 {
            var note = try XCTUnwrap(phrase.first { ($0.hit.neural?.click?.stage ?? 0) == stage })
            note.kind = .on
            note.beat = 0
            s.listenToLesson([note, BeatEvent(beat: 1, kind: .off, hit: note.hit)])
            let contact = try XCTUnwrap(s.lessonAudio.contact)
            XCTAssertEqual(contact.stage, stage)
            XCTAssertEqual(contact.pressure, note.hit.touch?.input)
            XCTAssertEqual(contact.pitch, note.hit.pitch)
            XCTAssertEqual(contact.x, note.hit.x)
            XCTAssertTrue(s.hits.isEmpty)
            XCTAssertTrue(s.loop.score.isEmpty)
            s.lessonAudio.stop()
            XCTAssertNil(s.lessonAudio.contact)
        }
        s.loop.toggleRecord()
        s.listenToLesson(phrase)
        XCTAssertNil(s.lessonAudio.contact)
        XCTAssertFalse(s.lessonAudio.playing)
        s.loop.toggleRecord()
    }

    func testSingleGateWithTwoDistinctClickLayersAndNoDeepPull() throws {
        let events = TouchPractice.score(Keymap(), lane: 5)
        let first = try XCTUnwrap(events.first)
        let last = try XCTUnwrap(events.last)
        XCTAssertEqual(first.kind, .on)
        XCTAssertEqual(first.beat, 0)
        XCTAssertGreaterThan(first.hit.id, 120_000_000)
        XCTAssertEqual(last.kind, .off)
        XCTAssertLessThanOrEqual(last.beat, 8)
        XCTAssertTrue(events.dropFirst().dropLast().allSatisfy { $0.kind == .move && !$0.repeatAttack })
        XCTAssertTrue(events.allSatisfy {
            $0.hit.id == first.hit.id && $0.hit.input == .pad && $0.hit.flowPart == nil
                && ($0.hit.neural?.stretchCents ?? 0) == 0
                && $0.hit.layers.allSatisfy { !$0.enabled || $0.route.allows(.pad) }
        })
        let pressure = events.compactMap(\.hit.touch?.input)
        XCTAssertEqual(pressure.count, events.count)
        XCTAssertTrue((0.69...0.76).contains(try XCTUnwrap(pressure.max())))
        XCTAssertLessThan(try XCTUnwrap(pressure.last), 0.3)
        XCTAssertTrue(zip(events, events.dropFirst()).allSatisfy { a, b in
            abs((b.beat - a.beat) * 60 / Double(DuetLessonPhrase.bpm) - 1.0 / 60) < 1e-8
                && abs(a.hit.x - b.hit.x) < 0.015
        })
        var notes = [Double](), stages = [Int]()
        for event in events {
            if notes.last != event.hit.pitch { notes.append(event.hit.pitch) }
            let stage = event.hit.neural?.click?.stage ?? 0
            if stage != stages.last { stages.append(stage) }
            if let layers = event.hit.neural?.click {
                XCTAssertEqual(event.hit.pitch, first.hit.pitch)
                XCTAssertGreaterThan(layers.body, 0)
                XCTAssertEqual(layers.air > 0, stage == 2)
                XCTAssertNotNil(layers.harmony)
            }
        }
        XCTAssertEqual(notes, [62, 64, 66, 64, 62])
        XCTAssertEqual(stages, [0, 1, 2, 1, 0])
    }

    /// PAD_TOUCH_AUDIO=1 swift test -c release --filter TouchPracticeTests
    func testSilkAudibleAcrossTheGestureWithCleanStereoPeaks() throws {
        let keep = ProcessInfo.processInfo.environment["PAD_TOUCH_AUDIO"] == "1"
        let url = keep ? URL(fileURLWithPath: ".build/Silk-Touch.wav")
                       : FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { if !keep { try? FileManager.default.removeItem(at: url) } }
        let bpm = DuetLessonPhrase.bpm
        let mix = Scene.silk.parameters(bpm: bpm, volume: 0.74)
        try Bounce.write(TouchPractice.score(Keymap(), lane: 5), beats: 8, bpm: bpm, parameters: mix, to: url)
        let file = try AVAudioFile(forReading: url)
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                 frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: pcm)
        XCTAssertEqual(pcm.frameLength, 240_000)
        let stereo = try XCTUnwrap(pcm.floatChannelData)
        var power = [Double](repeating: 0, count: 8)
        var peak = 0.0
        for i in 0..<Int(pcm.frameLength) {
            let l = Double(stereo[0][i]), r = Double(stereo[1][i])
            peak = max(peak, abs(l), abs(r))
            power[i * 8 / Int(pcm.frameLength)] += 0.5 * (l * l + r * r)
        }
        let levels = power.map { 10 * log10($0 / 30_000) }
        print("Silk touch dBFS by beat \(levels), peak \(peak)")
        XCTAssertLessThanOrEqual(peak, 0.781)
        XCTAssertTrue(levels.prefix(7).allSatisfy { (-55 ... -10).contains($0) })
        XCTAssertGreaterThan(levels[5], levels[0] + 3)
    }
}
