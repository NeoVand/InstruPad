import AVFoundation
import XCTest

@testable import Instrument

final class LessonAudioTests: XCTestCase {
    func testIllustratedAnswersAreWhatWeActuallyHear() {
        for scale in Scale.allCases {
            for mode in [FlowResponse.mirror, .echo] {
                let phrase = DuetLessonPhrase(map: Keymap(root: 7, scale: scale), lanes: [5, 10, 1, 1], response: mode)
                let events = phrase.score()
                let attacks = events.filter { $0.kind == .on }
                XCTAssertEqual(attacks.prefix(4).map(\.hit.pitch), phrase.call.map(\.pitch))
                XCTAssertEqual(attacks.dropFirst(4).map { Int($0.hit.pitch) }, phrase.reply.map(\.pitch))
                for (event, step) in zip(attacks.dropFirst(4), phrase.reply) {
                    XCTAssertEqual(event.beat, step.beat, accuracy: 0.002)
                }
                verify(events)
            }
        }
    }

    private func verify(_ score: [BeatEvent], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(score.isEmpty, file: file, line: line)
        var held = Set<Int>()
        var stamp = 0.0
        for event in score {
            XCTAssertGreaterThanOrEqual(event.beat, stamp, file: file, line: line)
            stamp = event.beat
            let id = event.hit.id
            XCTAssertGreaterThan(id, 100_000_000, file: file, line: line)
            XCTAssertNil(event.hit.flowPart, file: file, line: line)
            switch event.kind {
            case .on: XCTAssertTrue(held.insert(id).inserted, file: file, line: line)
            case .off: XCTAssertNotNil(held.remove(id), file: file, line: line)
            case .move: XCTAssertTrue(held.contains(id), file: file, line: line)
            }
        }
        XCTAssertTrue(held.isEmpty, file: file, line: line)
    }

    func testEveryPartnerHasAFiniteAudibleExample() throws {
        let phrase = DuetLessonPhrase(map: Keymap())
        for voice in FlowVoice.allCases {
            let example = DuetLessonPhrase(map: phrase.map, voice: voice)
            XCTAssertEqual(example.settings.voice, voice.isRhythm || voice == .ambient ? .orbit : voice)
            let answer = example.score().filter { $0.kind == .on }.dropFirst(4)
            XCTAssertEqual(answer.map { Int($0.hit.pitch) }, example.reply.map(\.pitch))
            let preview = phrase.score(solo: voice)
            XCTAssertTrue(preview.contains { $0.kind == .on && $0.hit.layers.contains { $0.gain > 0 } }, voice.rawValue)
            verify(preview)
        }
    }

    @MainActor func testAuditionKeepsStudioAndMIDIPrivateAndStopsOnPlaying() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        s.flow.mix = 0
        let initial = try PerformanceFile(s)
        let score = DuetLessonPhrase(map: s.keymap).score()
        s.listenToLesson(score)
        XCTAssertTrue(s.lessonAudio.playing)
        XCTAssertEqual(s.lessonAudio.cue, 0)
        XCTAssertTrue(s.hits.isEmpty)
        XCTAssertFalse(s.flowTrace.meter.running)
        XCTAssertTrue(s.loop.score.isEmpty)
        XCTAssertEqual(s.flow, initial.flow)
        XCTAssertEqual(s.scene, initial.scene)
        let key = PlayingKeys.notes[3]
        s.playKey(key, down: true)
        XCTAssertFalse(s.lessonAudio.playing)
        XCTAssertNil(s.lessonAudio.cue)
        s.playKey(key, down: false)
        s.loop.toggleRecord()
        s.listenToLesson(score)
        XCTAssertFalse(s.lessonAudio.playing)
        s.loop.toggleRecord()
        s.listenToLesson(score)
        XCTAssertTrue(s.lessonAudio.playing)
        s.loop.play()
        XCTAssertFalse(s.lessonAudio.playing)
        s.listenToLesson(score)
        XCTAssertFalse(s.lessonAudio.playing)
        XCTAssertTrue(s.loop.playing)
        s.loop.stop()
        s.listenToLesson(score)
        XCTAssertTrue(s.lessonAudio.playing)
        s.lessonAudio.stop()
        XCTAssertFalse(s.lessonAudio.playing)
        XCTAssertTrue(s.loop.snapshot().isEmpty)
    }

    func testRenderStudy() throws {
        guard ProcessInfo.processInfo.environment["PAD_LESSON_AUDIO"] == "1" else { return }
        let phrase = DuetLessonPhrase(map: Keymap())
        var settings = Scene.silk.parameters(bpm: 96, volume: 0.74)
        settings.chords = 0
        settings.duet = 0
        let echo = DuetLessonPhrase(map: phrase.map, response: .echo).score()
        let second = echo.map { event in
            var next = event
            next.beat += 5
            return next
        }
        let comparison = URL(fileURLWithPath: ".build/Learn-Compare.wav")
        try Bounce.write(phrase.score() + second, beats: 10, bpm: 96, parameters: settings, to: comparison)
        for voice in [nil] + FlowVoice.allCases.map(Optional.some) {
            let name = voice?.rawValue ?? "Question"
            let url = URL(fileURLWithPath: ".build/Learn-\(name).wav")
            try Bounce.write(phrase.score(solo: voice), beats: 5, bpm: 96, parameters: settings, to: url)
            let file = try AVAudioFile(forReading: url)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                       frameCapacity: AVAudioFrameCount(file.length)))
            try file.read(into: buffer)
            let channels = try XCTUnwrap(buffer.floatChannelData)
            var crest = 0.0, mean = 0.0
            for i in 0..<Int(file.length) {
                let a = Double(channels[0][i]), b = Double(channels[1][i])
                mean += (a * a + b * b) * 0.5
                crest = max(crest, abs(a), abs(b))
            }
            let level = 10 * log10(mean / Double(file.length))
            print("Lesson \(name) RMS \(level) dBFS, peak \(crest)")
            XCTAssertTrue((-54 ... -13).contains(level), name)
            XCTAssertLessThanOrEqual(crest, 0.781, name)
        }
    }
}
