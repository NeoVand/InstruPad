import AVFoundation
import Resonator
import XCTest
@testable import Instrument

final class ShapeLessonTests: XCTestCase {
    private func sweep(_ sync: ModSync, cutoff: Double = 0.34) -> LayerPractice {
        .filter(LayerPractice.sweep(cutoff: cutoff, depth: 0.54, sync: sync))
    }

    func testArpChartAndAuditionAgreeInEveryScale() {
        for scale in Scale.allCases {
            let map = Keymap(root: 11, scale: scale)
            for pattern in [ArpPattern.up, .down, .bounce, .random] {
                let expected = ArpSettings(pattern: pattern).cycle(map.chord(0).map(Double.init)).map(\.pitch)
                let score = LayerPractice.arp(pattern).score(map)
                XCTAssertEqual(score.filter { $0.kind == .on }.map(\.hit.pitch), expected)
                XCTAssertEqual(score.filter { $0.kind == .off }.map(\.hit.pitch), expected)
                XCTAssertEqual(score.count, expected.count * 2)
                XCTAssertTrue(zip(score, score.dropFirst()).allSatisfy { $0.beat < $1.beat })
                XCTAssertTrue(score.allSatisfy { $0.hit.arpeggiated == true && $0.hit.playbackInput == .keys })
            }
        }
    }

    @MainActor func testDialChangesKeepPlayingAndNeverChangeThePerformance() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        s.loop.bpm = 127
        let before = try PerformanceFile(s)
        s.listenToPractice(sweep(.note))
        XCTAssertEqual(s.lessonAudio.cue, 0)
        XCTAssertEqual(s.lessonAudio.seconds, 60 / s.liveBPM, accuracy: 1e-10)
        let opened = sweep(.grid, cutoff: 0.62)
        s.lessonAudio.revise(sweep(.note), to: opened)
        XCTAssertEqual(s.lessonAudio.practice, opened)
        XCTAssertEqual(s.lessonAudio.cue, 0)
        s.listenToPractice(.arp(.up))
        s.lessonAudio.revise(.arp(.up), to: .arp(.bounce))
        XCTAssertEqual(s.lessonAudio.practice, .arp(.bounce))
        XCTAssertFalse(s.lessonAudio.waitingForReply)
        XCTAssertTrue(s.hits.isEmpty)
        XCTAssertEqual(s.scene, before.scene)
        XCTAssertEqual(s.arp, before.arp)
        XCTAssertEqual(s.loop.bpm, 127)
        XCTAssertTrue(s.loop.score.isEmpty)
        s.loop.bpm = 97
        s.lessonAudio.retimePractice()
        XCTAssertEqual(s.lessonAudio.seconds, 60.0 / 97, accuracy: 1e-10)
        XCTAssertEqual(s.lessonAudio.cue, 0)
        s.lessonAudio.stop()
        s.lessonAudio.revise(.arp(.bounce), to: .arp(.down))
        XCTAssertFalse(s.lessonAudio.playing)
        s.loop.toggleRecord()
        s.listenToPractice(opened)
        XCTAssertFalse(s.lessonAudio.playing)
        s.loop.toggleRecord()
        s.listenToLesson(DuetLessonPhrase(map: s.keymap).score())
        XCTAssertEqual(s.lessonAudio.seconds, 60 / Double(DuetLessonPhrase.bpm), accuracy: 1e-10)
        XCTAssertNil(s.lessonAudio.practice)
    }

    func testSweepMakesTheSharedBeatAudibleAcrossShortGates() throws {
        // The same sixteen keys should have a brighter middle half of
        // each beat in Grid. Use first differences to measure upper partials.
        func pulse(_ mode: ModSync) throws -> Double {
            let ptr = try XCTUnwrap(rsCreate(48_000))
            defer { rsDestroy(ptr) }
            rsSet(ptr, Scene.silk.parameters(bpm: 96, volume: 0.74))
            var left = [Float](repeating: 0, count: 7_500)
            var right = left
            rsRender(ptr, &left, &right, 4_096)
            rsGrid(ptr, 0)
            var cursor = 0
            var energy = [Double](repeating: 0, count: 4)
            var prior = 0.0
            func render(to end: Int) {
                while cursor < end {
                    let count = min(left.count, end - cursor)
                    rsRender(ptr, &left, &right, Int32(count))
                    for i in 0..<count {
                        let sample = Double(left[i] + right[i])
                        let delta = sample - prior
                        energy[((cursor + i) / 7_500) % 4] += delta * delta
                        prior = sample
                    }
                    cursor += count
                }
            }
            for event in sweep(mode).score(Keymap()) {
                render(to: Int((event.beat * 30_000).rounded()))
                Instrument.perform(event, on: ptr)
            }
            render(to: 120_000)
            return (energy[1] + energy[2]) / (energy[0] + energy[3])
        }
        let grid = try pulse(.grid), note = try pulse(.note)
        XCTAssertGreaterThan(grid, note * 1.2, "Grid \(grid), Note \(note)")
    }

    func testLayerAndSyncActuallyReachEachShortGate() throws {
        let map = Keymap()
        var prism = try XCTUnwrap(SynthEngine.prism.recipes.first)
        prism.macros = [0.21, 0.15, 0.49, 0.83]
        for mode in ModSync.allCases {
            let score = sweep(mode).score(map)
            XCTAssertEqual(score.count, 32)
            XCTAssertTrue(score.allSatisfy { $0.hit.layers.first?.design?.syncMode == mode })
            XCTAssertTrue(score.allSatisfy { $0.hit.id >= 111_000_000 && $0.hit.flowPart == nil })
            XCTAssertEqual(score.filter { $0.kind == .on }.map(\.beat), (0..<16).map { Double($0) / 4 })
        }
        let edits = LayerPractice.synth(prism).score(map)
        XCTAssertTrue(edits.allSatisfy { $0.hit.layers.first?.design == prism })
    }

    func testRenderPractice() throws {
        guard ProcessInfo.processInfo.environment["PAD_LESSON_AUDIO"] == "1" else { return }
        let studies: [(String, LayerPractice)] = [
            ("Grid", sweep(.grid)), ("Note", sweep(.note)), ("Keys", .arp(.bounce)),
            ("Prism", .synth(SynthEngine.prism.recipes[0]))
        ]
        let parameters = Scene.silk.parameters(bpm: 96, volume: 0.74)
        for (name, study) in studies {
            let url = URL(fileURLWithPath: ".build/Learn-\(name).wav")
            try Bounce.write(study.score(Keymap()), beats: 6, bpm: 96, parameters: parameters, to: url)
            let file = try AVAudioFile(forReading: url)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                       frameCapacity: AVAudioFrameCount(file.length)))
            try file.read(into: buffer)
            let channels = try XCTUnwrap(buffer.floatChannelData)
            var peak = 0.0, energy = 0.0
            for i in 0..<Int(file.length) {
                let l = Double(channels[0][i]), r = Double(channels[1][i])
                peak = max(peak, abs(l), abs(r))
                energy += (l * l + r * r) * 0.5
            }
            let level = 10 * log10(energy / Double(file.length))
            print("Practice \(name) RMS \(level) dBFS, peak \(peak)")
            XCTAssertTrue((-54 ... -13).contains(level))
            XCTAssertLessThanOrEqual(peak, 0.781)
        }
    }
}
