import XCTest
import UniformTypeIdentifiers
@testable import Instrument

@MainActor final class PerformanceFileTests: XCTestCase {
    private func makeStudio() -> Studio {
        let s = Studio()
        // Never touch a user's autosave or audio device.
        s.loop.onSave = {}
        return s
    }

    private func temporary(_ ext: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
    }

    func testDirectAndStoreBuildsDeclareTheSamePerformanceType() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        for path in ["Assets/Info.plist", "Tools/Distribution/StoreInfo.plist"] {
            let data = try Data(contentsOf: root.appendingPathComponent(path))
            let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
            let info = try XCTUnwrap(plist as? [String: Any])
            let exports = try XCTUnwrap(info["UTExportedTypeDeclarations"] as? [[String: Any]])
            let entry = try XCTUnwrap(exports.first { $0["UTTypeIdentifier"] as? String == UTType.performance.identifier })
            let tags = try XCTUnwrap(entry["UTTypeTagSpecification"] as? [String: [String]])
            XCTAssertEqual(tags["public.filename-extension"], [PerformanceFile.pathExtension])
            XCTAssertEqual(entry["UTTypeConformsTo"] as? [String], [UTType.json.identifier])
        }
    }

    func testDeferredSaveFreezesTheSelectedPassAndCanSwapBack() async throws {
        let s = makeStudio()
        XCTAssertTrue(s.canTransfer)
        s.scene = .silk
        s.loop.load([Bounce.undertow()])
        let snapshot = try PerformanceFile(s)
        let file = temporary("instrupad")
        defer { try? FileManager.default.removeItem(at: file) }
        s.scene = .seaGlass
        s.loop.load([])
        try await s.writePerformance(snapshot, to: file)
        let opened = try PerformanceFile.read(from: file)
        XCTAssertEqual(opened.scene, .silk)
        XCTAssertEqual(opened.takes.count, 1)
        XCTAssertEqual(s.scene, .seaGlass)
        try s.restorePerformance(opened)
        s.loop.toggleRecord()
        XCTAssertFalse(s.canTransfer)
        s.swapPerformance()
        XCTAssertEqual(s.loop.count, 1)
        s.loop.stop()
        s.swapPerformance()
        XCTAssertEqual(s.scene, .seaGlass)
        XCTAssertEqual(s.loop.count, 0)
        s.swapPerformance()
        XCTAssertEqual(s.scene, .silk)
        XCTAssertEqual(s.loop.count, 1)
    }

    func testEveryFactorySetupSavesAndDecodesWithoutRecording() throws {
        let s = makeStudio()
        for scene in Scene.library {
            s.scene = scene
            let data = try JSONEncoder().encode(PerformanceFile(s))
            let file = try PerformanceFile.decode(data)
            XCTAssertEqual(scene, file.scene, scene.name)
            XCTAssertTrue(file.takes.isEmpty)
        }
    }

    func testPerformanceTravelsWithoutMachinePreferencesOrLearningData() throws {
        let s = makeStudio()
        s.scene = try XCTUnwrap(Scene.library.first { $0.name == "Beach Bum" })
        s.scene.layers[1].design?.macros[3] = 0.91
        s.neural.lfoSource = .hold
        s.neural.airLevel = 0.37
        s.pressureCurve = .balanced
        s.echoBypassed = true
        s.flow = FlowSettings(enabled: true, voice: .drums, latch: true)
        s.arp = ArpSettings(enabled: true, octaves: 4, hold: true)
        s.volume = 0.51
        s.chordMix = 0.31
        s.splitOctaves = true
        s.keymap = Keymap(root: 8, octave: -2, scale: .minor)
        s.loop.bpm = 202
        s.loop.load([Bounce.expressionStudy(), Bounce.undertow(), Bounce.demo])
        s.loop.play()
        s.scene.layers[0].pan = -0.43
        s.scene.layers[2].design?.macros[0] = 0.21
        let snapshot = try PerformanceFile(s)
        let file = temporary("instrupad")
        defer { try? FileManager.default.removeItem(at: file) }
        try snapshot.write(to: file)
        XCTAssertTrue(s.loop.playing, "Saving while listening must not interrupt playback")
        let original = s.loop.score
        s.loop.stop()
        XCTAssertFalse(snapshot.instruments[1].isOriginal)
        let data = try Data(contentsOf: file)
        let keys = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any]).keys
        for key in ["mpe", "frames", "raw", "haptics", "favorites", "discovery", "midiClock"] {
            XCTAssertFalse(keys.contains(key))
        }

        let dst = makeStudio()
        dst.scene = .stillwater
        dst.haptics = .roots
        dst.loop.load([Bounce.demo])
        dst.loop.play()
        let incoming = try PerformanceFile.read(from: file)
        try dst.restorePerformance(incoming)
        XCTAssertFalse(dst.loop.playing)
        XCTAssertEqual(dst.haptics, .roots)
        XCTAssertEqual(dst.loop.bpm, 202)
        XCTAssertEqual(dst.volume, s.volume)
        XCTAssertEqual(dst.chordMix, s.chordMix)
        XCTAssertTrue(dst.echoBypassed)
        XCTAssertEqual(dst.scene, snapshot.scene)
        XCTAssertEqual(dst.pressureCurve, .balanced)
        XCTAssertEqual(dst.neural, s.neural)
        XCTAssertEqual(dst.flow, s.flow)
        XCTAssertEqual(dst.arp, s.arp)
        XCTAssertEqual(dst.splitOctaves, s.splitOctaves)
        XCTAssertEqual(dst.keymap, s.keymap)
        XCTAssertEqual(dst.loop.instruments, snapshot.instruments)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(try encoder.encode(original), try encoder.encode(dst.loop.score))
        dst.loop.restoreInstruments()
        XCTAssertTrue(dst.loop.instruments.allSatisfy(\.isOriginal))
        let before = try XCTUnwrap(dst.previousPerformance)
        try dst.restorePerformance(before)
        XCTAssertEqual(dst.scene, .stillwater)
        XCTAssertEqual(dst.loop.count, 1)
        XCTAssertEqual(dst.previousPerformance?.takes.count, 3)
    }

    func testChangingTheMixInATakeSurvivesSampleForSample() throws {
        let s = makeStudio()
        s.scene = try XCTUnwrap(Scene.library.first { $0.name == "Worn Felt" })
        s.loop.bpm = 123
        s.loop.bars = 1
        var hit = Hit(id: 28, pitch: 61, velocity: 0.8, pressure: 0.71, slide: 0.4, x: 0.68,
                      layers: s.scene.layers, source: s.keymap, input: .keys)
        let on = BeatEvent(beat: 0, kind: .on, hit: hit)
        var newLayers = s.scene.layers
        newLayers[1].enabled.toggle()
        newLayers[2].design?.filter = .high
        var move = hit.remix(newLayers)
        move.beat = 0.43
        let off = BeatEvent(beat: 4, kind: .off, hit: hit)
        // A planted finger can appear in two overdubs with the same ID.
        s.loop.load([[on, move, off], [on, move, off]])
        s.loop.play()
        s.scene.layers[0].gain = 0.36
        s.loop.stop()
        let dst = makeStudio()
        try dst.restorePerformance(PerformanceFile.decode(JSONEncoder().encode(PerformanceFile(s))))
        func render(_ studio: Studio) throws -> Data {
            let url = temporary("wav")
            defer { try? FileManager.default.removeItem(at: url) }
            try Bounce.write(studio.loop.score, beats: studio.loop.beats, bpm: studio.loop.bpm,
                             parameters: studio.parameters, to: url)
            return try Data(contentsOf: url)
        }
        let expected = try render(s)
        XCTAssertGreaterThan(expected.count, 500_000)
        XCTAssertEqual(expected, try render(dst))
    }

    func testDuetPartnersAndRecordedContactFrames() throws {
        let s = makeStudio()
        s.loop.bars = EnsembleStudy.beats / 4
        for voice in [FlowVoice.drums, .chamber, .tines] {
            let score = EnsembleStudy.score(voice: voice, style: .ripple, mix: 1, chords: true)
            XCTAssertTrue(score.contains { $0.hit.flowPart != nil })
            s.loop.load([score])
            let data = try JSONEncoder().encode(PerformanceFile(s))
            XCTAssertNoThrow(try PerformanceFile.decode(data), voice.rawValue)
        }
    }

    func testRejectBrokenFilesBeforeTouchingCurrentSession() throws {
        let s = makeStudio()
        s.scene = try XCTUnwrap(Scene.library.first { $0.name == "Beach Bum" })
        var hit = Hit(id: 21, pitch: 60, velocity: 0.7, pressure: 0.4, slide: 0.5, x: 0.6,
                      layers: s.scene.layers, source: s.keymap)
        let on = BeatEvent(beat: 0, kind: .on, hit: hit)
        let off = BeatEvent(beat: 2, kind: .off, hit: hit)
        s.loop.load([[on, off]])
        let encoded = try JSONEncoder().encode(PerformanceFile(s))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let valid = try PerformanceFile.decode(encoded)
        XCTAssertThrowsError(try PerformanceFile.decode(encoded.dropLast()))
        XCTAssertThrowsError(try PerformanceFile.decode(Data("[]".utf8)))
        for (key, bad) in [("bars", 0), ("version", 2), ("bpm", -1), ("master", 1000)] {
            var changed = json
            changed[key] = bad
            XCTAssertThrowsError(try PerformanceFile.decode(JSONSerialization.data(withJSONObject: changed)))
        }
        json["instruments"] = []
        XCTAssertThrowsError(try PerformanceFile.decode(JSONSerialization.data(withJSONObject: json)))
        for invalid in [[on], [off, on], [on, on, off], [on, BeatEvent(beat: 20, kind: .off, hit: hit)]] {
            s.loop.load([invalid])
            XCTAssertThrowsError(try PerformanceFile.decode(JSONEncoder().encode(PerformanceFile(s))))
        }
        hit.layers[0].enabled.toggle()
        s.loop.load([[on, BeatEvent(beat: 4, kind: .off, hit: hit)]])
        XCTAssertThrowsError(try PerformanceFile.decode(JSONEncoder().encode(PerformanceFile(s))))
        s.loop.load([[on, off]])
        s.scene.layers[0].design?.macros = []
        XCTAssertThrowsError(try PerformanceFile.decode(JSONEncoder().encode(PerformanceFile(s))))
        s.scene = .silk
        s.loop.toggleRecord()
        XCTAssertThrowsError(try PerformanceFile(s))
        XCTAssertThrowsError(try s.restorePerformance(valid))
        XCTAssertTrue(s.loop.armed || s.loop.recording)
        XCTAssertEqual(s.scene, .silk)
        XCTAssertNil(s.previousPerformance)
        s.loop.stop()
    }
}
