import XCTest

@testable import Instrument

/// Simulate real launches in private folders. Do not read the current user's
/// Application Support, audio devices, MIDI endpoints or standard defaults.
@MainActor final class RecoveryTests: XCTestCase {
    private struct Mac {
        let home: URL
        let prefs: UserDefaults
        var file: URL { home.appendingPathComponent("current.loop") }
        var safety: URL { home.appendingPathComponent("current.previous.loop") }
        @MainActor func open() -> Studio {
            let studio = Studio(preferences: prefs, loopFile: file)
            studio.load()
            return studio
        }
        func latest() throws -> PerformanceFile {
            try PerformanceFile.session(from: Data(contentsOf: file))
        }
        func retained() throws -> [Data] {
            let files = try FileManager.default.contentsOfDirectory(at: home, includingPropertiesForKeys: nil)
            XCTAssertFalse(files.contains { $0.pathExtension == "pending" })
            return try files.filter { $0.lastPathComponent.hasPrefix("Unreadable-") }.map { try Data(contentsOf: $0) }
        }
    }
    private func mac() throws -> Mac {
        let id = "RecoveryTests." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: id))
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        addTeardownBlock {
            UserDefaults(suiteName: id)?.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: home)
        }
        return Mac(home: home, prefs: prefs)
    }
    private func take(_ id: Int = 42) -> [BeatEvent] {
        let hit = Hit(id: id, pitch: 62, velocity: 0.81, pressure: 0.56, slide: 0.63,
                      x: 0.5, layers: Scene.silk.layers, source: Keymap(), input: .pad)
        return [BeatEvent(beat: 0.12, kind: .on, hit: hit), BeatEvent(beat: 2.34, kind: .off, hit: hit)]
    }
    private func seed(_ mac: Mac) throws {
        let s = mac.open()
        s.select(.silk)
        s.haptics = .roots
        s.loop.bars = 1
        s.loop.bpm = 110
        s.loop.load([take()])
        XCTAssertNil(s.close())
        XCTAssertTrue(s.hasSafetyCopy)
    }
    private func replace(_ mac: Mac) throws {
        let s = mac.open()
        s.select(.undertow)
        s.keymap = Keymap(root: 7, scale: .minor)
        s.loop.bpm = 136
        s.haptics = .notes
        s.loop.load([take(95)])
        s.loop.play()
        s.scene.layers[0].pan = -0.68
        XCTAssertNil(s.close())
    }

    func testMusicAndMixWinOverStaleSettingsOfEqualLengthButKeepDevicePreferences() async throws {
        let m = try mac()
        try seed(m)
        let older = try XCTUnwrap(m.prefs.data(forKey: "session"))
        try replace(m)
        let latest = try m.latest()
        XCTAssertFalse(try XCTUnwrap(latest.instruments.first).isOriginal)
        m.prefs.set(older, forKey: "session")
        let s = m.open()
        XCTAssertNil(s.notice)
        XCTAssertFalse(s.loop.playing)
        XCTAssertEqual(s.haptics, .roots)
        XCTAssertEqual(s.loop.bpm, 136)
        XCTAssertEqual(s.keymap, Keymap(root: 7, scale: .minor))
        XCTAssertEqual(s.scene, latest.scene)
        XCTAssertEqual(s.loop.instruments, latest.instruments)
        XCTAssertEqual(s.loop.score.first?.hit.id, -95)
        XCTAssertEqual(s.safetyCopyInfo, "Silk · 110 BPM · 1 take")
        let copy = try await s.readSafetyCopy()
        XCTAssertEqual(copy.bpm, 110)
        XCTAssertEqual(copy.scene, .silk)
        try s.restorePerformance(copy)
        XCTAssertEqual(s.loop.score.first?.hit.id, -42)
        XCTAssertEqual(s.previousPerformance?.instruments, latest.instruments)
        XCTAssertNil(s.close())
        let back = try await s.readSafetyCopy()
        XCTAssertEqual(back.instruments, latest.instruments)
        XCTAssertEqual(back.takes.first?.first?.hit.id, 95)
        XCTAssertEqual(try m.latest().bpm, 110)
    }

    func testLegacyFileReplacedBeforeFirstSaveKeepsItsOwnMusicInSafetyCopy() async throws {
        struct Legacy: Encodable { let bars: Int, takes: [[BeatEvent]] }
        let m = try mac()
        try seed(m)
        let old = Legacy(bars: 1, takes: [take(88)])
        try PropertyListEncoder().encode(old).write(to: m.file, options: .atomic)
        try replace(m)
        let opened = m.open()
        XCTAssertNil(opened.notice)
        let protected = try await opened.readSafetyCopy()
        XCTAssertEqual(protected.takes.first?.first?.hit.id, 88)
        XCTAssertEqual(protected.scene, .silk)
        XCTAssertEqual(protected.bpm, 110)
        XCTAssertEqual(opened.loop.score.first?.hit.id, -95)
        XCTAssertNil(opened.close())
    }

    func testDamagedPrimaryRecoversAndPreservesTheBrokenBytesAcrossRelaunch() throws {
        let m = try mac()
        try seed(m)
        try replace(m)
        let damaged = Data(try Data(contentsOf: m.file).prefix(115))
        try damaged.write(to: m.file, options: .atomic)
        let s = m.open()
        XCTAssertTrue(s.notice?.contains("safety copy") == true)
        XCTAssertEqual(s.loop.bpm, 110)
        XCTAssertEqual(s.scene, .silk)
        XCTAssertEqual(s.haptics, .notes)
        XCTAssertNil(s.close())
        let next = m.open()
        XCTAssertNil(next.notice)
        XCTAssertEqual(next.loop.score.first?.hit.id, -42)
        XCTAssertNil(next.close())
        XCTAssertEqual(try m.retained(), [damaged])
    }

    func testBadSafetySlotIsNotAdvertisedAndDoesNotPreventFirstTakeProtection() async throws {
        let m = try mac()
        try Data().write(to: m.safety)
        let s = m.open()
        XCTAssertFalse(s.hasSafetyCopy)
        s.loop.load([take()])
        XCTAssertNil(s.close())
        let copy = try await s.readSafetyCopy()
        XCTAssertEqual(copy.takes.first?.first?.hit.id, 42)
        XCTAssertEqual(try m.retained(), [Data()])
    }

    func testRefuseToDowngradeFutureSessionsOrReplaceAnotherInstancesRecording() throws {
        let future = try PropertyListSerialization.data(
            fromPropertyList: ["format": "InstruPad", "version": 999] as [String: Any],
            format: .binary, options: 0)
        for beforeLaunch in [true, false] {
            let m = try mac()
            try seed(m)
            let old = try XCTUnwrap(m.prefs.data(forKey: "session"))
            if beforeLaunch { try future.write(to: m.file, options: .atomic) }
            let s = m.open()
            if !beforeLaunch { try future.write(to: m.file, options: .atomic) }
            s.loop.bpm = 77
            s.loop.load([take(17)])
            XCTAssertNotNil(s.close())
            XCTAssertEqual(try Data(contentsOf: m.file), future)
            XCTAssertEqual(m.prefs.data(forKey: "session"), old)
            XCTAssertTrue(try m.retained().isEmpty)
        }
    }

    func testFailedRotationKeepsLatestSessionIntactAndRetrySavesNewMusic() throws {
        let m = try mac()
        let s = m.open()
        let fm = FileManager.default
        try fm.createDirectory(at: m.safety, withIntermediateDirectories: false)
        s.loop.load([take()])
        XCTAssertNotNil(s.close())
        XCTAssertFalse(fm.fileExists(atPath: m.file.path))
        XCTAssertNil(m.prefs.data(forKey: "session"))
        XCTAssertTrue(try m.retained().isEmpty)
        try fm.removeItem(at: m.safety)
        XCTAssertNil(s.close())
        XCTAssertEqual(try m.latest().takes.first?.first?.hit.id, 42)
    }

    func testMixSettlesWithoutQuitAndDoesNotRotateTheSafetyCopy() async throws {
        let m = try mac()
        try seed(m)
        try replace(m)
        let original = try Data(contentsOf: m.safety)
        let s = m.open()
        s.loop.play()
        for i in 1...25 { s.scene.layers[0].pan = Double(i) / 40 }
        XCTAssertNotEqual(try m.latest().instruments, s.loop.instruments)
        try await Task.sleep(for: .seconds(1.1))
        _ = try await s.readSafetyCopy() // serial disk barrier
        XCTAssertEqual(try m.latest().instruments, s.loop.instruments)
        XCTAssertEqual(try Data(contentsOf: m.safety), original)
        s.scene.layers[0].pan = 0.91
        let heard = s.loop.instruments
        s.loop.undo() // before the next scheduled mix save
        XCTAssertNil(s.close())
        XCTAssertTrue(try m.latest().takes.isEmpty)
        let copy = try await s.readSafetyCopy()
        XCTAssertEqual(copy.instruments, heard)
        XCTAssertEqual(copy.scene.layers[0].pan, 0.91)
    }

    func testGridMixProducesTheSameStereoSamplesAfterReopen() throws {
        let m = try mac()
        try seed(m)
        func render(_ s: Studio, _ name: String) throws -> Data {
            let url = m.home.appendingPathComponent(name + ".wav")
            try Bounce.write(s.loop.score, beats: 4, bpm: s.loop.bpm, parameters: s.parameters, to: url)
            return try Data(contentsOf: url)
        }
        let s = m.open()
        s.loop.play()
        s.select(try XCTUnwrap(SynthBank.scenes.first { $0.name == "Moon Pool" }))
        s.scene.layers[1].gain = 0.55
        s.loop.pause()
        let before = try render(s, "before")
        XCTAssertNil(s.close())
        let other = m.open()
        XCTAssertEqual(other.loop.instruments, s.loop.instruments)
        let after = try render(other, "after")
        XCTAssertGreaterThan(after.count, 100_000)
        XCTAssertEqual(before, after)
        XCTAssertNil(other.close())
    }
}
