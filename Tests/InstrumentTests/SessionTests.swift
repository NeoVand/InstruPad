import XCTest

@testable import Instrument

/// Exercise the actual autosave callbacks and quit path against an isolated
/// preferences domain and directory. No player defaults or device changes.
@MainActor final class SessionTests: XCTestCase {
    func testClosingImmediatelyRestoresTheMixAndTheRecordedGrid() throws {
        let name = "SessionTests." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let file = home.appendingPathComponent("current.loop")
        defer {
            prefs.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: home)
        }
        let studio = Studio(preferences: prefs, loopFile: file)
        let scene = try XCTUnwrap(SynthBank.scenes.first { $0.name == "Moon Pool" })
        studio.select(scene)
        studio.favorite()
        studio.loop.bars = 2
        studio.loop.bpm = 115
        studio.keymap = Keymap(root: 7, scale: .minor)
        studio.arp = ArpSettings(enabled: true, rate: .eighthTriplet)
        let key = Hit(id: 42, pitch: 55, velocity: 0.71, pressure: 0.5, slide: 0.32, x: 0.5,
                      layers: scene.layers, source: studio.keymap, input: .keys)
        studio.loop.load([[BeatEvent(beat: 0.33, kind: .on, hit: key),
                           BeatEvent(beat: 7.45, kind: .off, hit: key)]])
        studio.loop.play()
        studio.scene.layers[1].design?.syncMode = .note
        studio.scene.layers[2].gain = 0.36
        studio.close()

        let opened = Studio(preferences: prefs, loopFile: file)
        opened.load()
        defer { opened.close() }
        XCTAssertFalse(opened.loop.playing)
        XCTAssertEqual(opened.keymap, studio.keymap)
        XCTAssertEqual(opened.loop.bpm, 115)
        XCTAssertEqual(opened.loop.bars, 2)
        XCTAssertEqual(opened.arp, studio.arp)
        XCTAssertEqual(opened.scene, studio.scene)
        XCTAssertEqual(opened.favorites, [scene])
        XCTAssertEqual(opened.loop.instruments, studio.loop.instruments)
        XCTAssertEqual(opened.loop.snapshot().first?.first?.hit.layers, scene.layers)
        XCTAssertEqual(opened.loop.score.first?.hit.layers, studio.scene.layers)
        XCTAssertEqual(opened.loop.score.map(\.beat), [0.33, 7.45])
        _ = try PerformanceFile.decode(JSONEncoder().encode(PerformanceFile(opened)))
    }
}
