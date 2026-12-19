import AVFoundation
import XCTest

@testable import Instrument

/// Render the real wave, but never start an audio device in a test.
@MainActor final class SongAudioTests: XCTestCase {
    private final class SilentPlayer: SongAudio.Player {
        var isPlaying = false
        var currentTime = 0.8
        var duration = 2.0
        var numberOfLoops = -1
        var volume: Float = 1
        var starts = 0
        func play() -> Bool {
            starts += 1
            isPlaying = true
            return true
        }
        func stop() { isPlaying = false }
        func setVolume(_ volume: Float, fadeDuration: TimeInterval) { self.volume = volume }
    }

    private func setupSong() throws -> (Studio, URL) {
        let name = "SongAudioTests." + UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock {
            UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: directory)
        }
        let studio = Studio(preferences: try XCTUnwrap(UserDefaults(suiteName: name)),
                            loopFile: directory.appendingPathComponent("current.loop"))
        studio.loop.onSave = {}
        studio.loop.bpm = 120
        studio.loop.bars = 1
        studio.select(.silk)
        studio.keymap = Keymap(root: 7)
        studio.echoBypassed = true
        studio.volume = 0.37
        studio.chordMix = 0.32
        func voice(_ pitch: Double, _ input: Routing) -> [BeatEvent] {
            let hit = Hit(id: 7, pitch: pitch, velocity: 0.67, pressure: 0.55, slide: 0.4, x: 0.5,
                          layers: [Layer(3, 0.72)], source: Keymap(), input: input)
            return [BeatEvent(beat: 0, kind: .on, hit: hit), BeatEvent(beat: 3.7, kind: .off, hit: hit)]
        }
        // The two takes reuse the same contact ID and were recorded in D.
        studio.loop.load([voice(62, .pad), voice(50, .chords)], persist: false)
        studio.loop.setTakeMix(TakeMix(level: 0.48), at: 1)
        return (studio, directory)
    }

    private func eventually(_ check: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(8)
        while !check() {
            if ContinuousClock.now >= deadline { return XCTFail("Preview did not settle") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    func testPreviewEqualsExportForOneLoopAndBackingOnly() async throws {
        let (studio, folder) = try setupSong()
        let song = try PerformanceFile(studio)
        let renderer = SongAudio.Renderer(folder: folder)
        let full = try await renderer.wave(song)
        let backing = try await renderer.wave(song.forPractice(volume: studio.volume, curve: .gentle, muteLead: 0))
        XCTAssertFalse(full == backing)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        XCTAssertFalse(studio.loop.playing)
        XCTAssertTrue(studio.loop.isTakeAudible(0))
        let expected = folder.appendingPathComponent("export.wav")
        for (muted, bytes) in [(false, full), (true, backing)] {
            studio.loop.setTakeMix(TakeMix(muted: muted), at: 0)
            try Bounce.write(studio.loop.score, beats: 4, bpm: 120, parameters: studio.exportParameters, to: expected)
            XCTAssertTrue(try Data(contentsOf: expected) == bytes)
            let wave = try AVAudioFile(forReading: expected)
            XCTAssertEqual(wave.length, 96_000)
        }
    }

    func testCancelReplaceFinishAndStopUseOnlyTheCurrentPlayer() async throws {
        let (studio, folder) = try setupSong()
        let song = try PerformanceFile(studio)
        let speaker = SilentPlayer()
        let audio = SongAudio(renderer: .init(folder: folder)) { _ in speaker }
        defer { audio.stop() }
        audio.play(song)
        XCTAssertTrue(audio.preparing)
        await Task.yield()
        audio.stop()
        XCTAssertFalse(audio.preparing)
        audio.play(song)
        try await eventually { audio.playing && audio.progress > 0 }
        XCTAssertEqual(speaker.starts, 1)
        XCTAssertEqual(speaker.numberOfLoops, 0)
        XCTAssertEqual(audio.progress, 0.4, accuracy: 0.001)
        XCTAssertFalse(audio.preparing)
        XCTAssertNil(audio.error)
        // Native players may rewind before the first tick after completion.
        speaker.currentTime = 0
        speaker.isPlaying = false
        try await eventually { !audio.playing }
        XCTAssertEqual(audio.progress, 1)
        audio.play(song)
        try await eventually { audio.playing }
        audio.stop()
        XCTAssertFalse(speaker.isPlaying)
        XCTAssertEqual(audio.progress, 0)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    func testSilentMixDoesNotOpenAPlayerAndStopClearsTheMessage() async throws {
        let (studio, folder) = try setupSong()
        for track in 0..<2 { studio.loop.setTakeMix(TakeMix(muted: true), at: track) }
        let audio = SongAudio(renderer: .init(folder: folder)) { _ in
            XCTFail("No audible takes")
            return SilentPlayer()
        }
        audio.play(try PerformanceFile(studio))
        try await eventually { !audio.preparing }
        XCTAssertNotNil(audio.error)
        XCTAssertFalse(audio.playing)
        audio.stop()
        XCTAssertNil(audio.error)
    }
}
