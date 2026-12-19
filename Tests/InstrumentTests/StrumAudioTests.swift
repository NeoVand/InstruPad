import AVFoundation
import XCTest

@testable import Instrument

/// PAD_STRUM_AUDIO=1 swift test --filter StrumAudioTests keeps both the
/// editable performances and the audio made by reopening those files.
@MainActor
final class StrumAudioTests: XCTestCase {
    private func studio(in folder: URL) throws -> Studio {
        let suite = "StrumAudioTests." + UUID().uuidString
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let s = Studio(preferences: preferences, loopFile: folder.appendingPathComponent(suite + ".loop"))
        s.loop.onSave = {}
        return s
    }

    func testFoamLines() throws { try play(.foamLines) }
    func testSkipStone() throws { try play(.skipStone) }

    private func play(_ study: StrumStudy) throws {
        let files = FileManager.default
        let scratch = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: scratch) }
        let keep = ProcessInfo.processInfo.environment["PAD_STRUM_AUDIO"] == "1"
        let output = keep ? URL(fileURLWithPath: ".build") : scratch
        let session = output.appendingPathComponent(study.fileName + ".instrupad")
        let wave = output.appendingPathComponent(study.fileName + ".wav")
        let before = scratch.appendingPathComponent("before.wav")

        let source = try studio(in: scratch)
        defer { source.panic() }
        study.prepare(source)
        try checkPerformance(source, study)
        try render(source, to: before)
        try PerformanceFile(source).write(to: session)

        let reopened = try studio(in: scratch)
        defer { reopened.panic() }
        try reopened.restorePerformance(PerformanceFile.read(from: session))
        try checkPerformance(reopened, study)
        try render(reopened, to: wave)
        XCTAssertTrue(try Data(contentsOf: wave) == Data(contentsOf: before),
                      "Reopened audio changed in \(study.title)")
        try checkAudio(wave, study)
    }

    private func checkPerformance(_ s: Studio, _ study: StrumStudy) throws {
        XCTAssertEqual(s.keymap, study.map)
        XCTAssertEqual(s.scene.name, study == .foamLines ? "Silk" : "Moon Pool")
        XCTAssertEqual(s.loop.beats, study.beats)
        XCTAssertEqual(s.loop.bpm, study.bpm)
        XCTAssertEqual(s.loop.count, 1)
        let take = try XCTUnwrap(s.loop.snapshot().first)
        let fingers = take.filter { $0.hit.input == .pad }
        let landings = fingers.filter { $0.kind == .on }
        let crossings = fingers.filter { $0.kind == .move && $0.startsNote }
        XCTAssertEqual(landings.count, study == .foamLines ? 8 : 15)
        XCTAssertEqual(fingers.filter { $0.kind == .off }.count, landings.count)
        XCTAssertEqual(crossings.count, study == .foamLines ? 20 : 23)
        XCTAssertTrue(crossings.allSatisfy { $0.hit.ring != nil })
        // A passing string should get out of the way; a member of the
        // number-key chord should still be resonating under its neighbor.
        let rings = crossings.compactMap(\.hit.ring)
        XCTAssertLessThan(try XCTUnwrap(rings.min()), 0.22)
        XCTAssertGreaterThan(try XCTUnwrap(rings.max()), 0.60)
        for (bar, key) in study.progression.enumerated() {
            let chord = take.filter { $0.kind == .on && $0.hit.input == .chords && Int($0.beat / 4) == bar }
            XCTAssertEqual(Set(chord.map { Int($0.hit.pitch) % 12 }), Set(study.map.chord(key - 1).map { $0 % 12 }))
        }
        guard study == .foamLines else { return }
        let pull = fingers.filter { (9.61...11.05).contains($0.beat) }
        XCTAssertFalse(pull.contains { $0.startsNote })
        XCTAssertEqual(Set(pull.map(\.hit.pitch)), [69.0])
        XCTAssertGreaterThan(try XCTUnwrap(pull.map(\.hit.soundingPitch).max()), 70.95)
        XCTAssertEqual(try XCTUnwrap(pull.last).hit.soundingPitch, 69, accuracy: 0.02)
    }

    private func render(_ s: Studio, to url: URL) throws {
        try Bounce.write(s.loop.score, beats: s.loop.beats, bpm: s.loop.bpm, parameters: s.exportParameters, to: url)
    }

    private func checkAudio(_ url: URL, _ study: StrumStudy) throws {
        let file = try AVAudioFile(forReading: url)
        XCTAssertEqual(file.processingFormat.sampleRate, 48_000)
        XCTAssertEqual(file.length, AVAudioFramePosition(48_000 * 60 * study.beats / study.bpm))
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                 frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: pcm)
        guard pcm.format.channelCount == 2 else { return XCTFail("Expected a stereo bounce") }
        let channels = try XCTUnwrap(pcm.floatChannelData)
        var energy = 0.0, side = 0.0, peak = 0.0
        for i in 0..<Int(pcm.frameLength) {
            let l = Double(channels[0][i]), r = Double(channels[1][i])
            energy += (l * l + r * r) / 2
            side += (l - r) * (l - r) / 4
            peak = max(peak, abs(l), abs(r))
        }
        let rms = 10 * log10(energy / Double(pcm.frameLength))
        print("\(study.title) RMS \(rms) dBFS, peak \(peak), side \(10 * log10(side / energy)) dB")
        XCTAssertTrue((-45 ... -10).contains(rms))
        XCTAssertGreaterThan(side, 0.0001 * energy)
        XCTAssertLessThanOrEqual(peak, 0.781)
    }
}
