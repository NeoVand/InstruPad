import Foundation
import XCTest

@testable import Instrument

@MainActor final class SessionFormatTests: XCTestCase {
    // The old current.loop decoder must still find its fields at the root.
    private struct Recording: Codable {
        var bars: Int
        var takes: [[BeatEvent]]
    }

    private func studio() throws -> Studio {
        let name = "SessionFormatTests." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        addTeardownBlock {
            UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: home)
        }
        let studio = Studio(preferences: prefs, loopFile: home.appendingPathComponent("current.loop"))
        studio.loop.onSave = {}
        return studio
    }

    private func pair(id: Int = 1, gain: Double = 0.68) -> [BeatEvent] {
        let hit = Hit(id: id, pitch: 62, velocity: 0.7, pressure: 0.43, slide: 0.54,
                      x: 0.5, layers: [Layer(17, gain)])
        return [BeatEvent(beat: 0, kind: .on, hit: hit), BeatEvent(beat: 4, kind: .off, hit: hit)]
    }

    func testBinarySnapshotKeepsTheLegacyRootAndPortableJSONSeparate() throws {
        let s = try studio()
        s.scene = .silk
        s.loop.bars = 1
        s.loop.bpm = 137
        s.keymap = Keymap(root: 5, octave: -1, scale: .minor)
        s.neural.lfoSource = .sync
        s.chordMix = 0.31
        s.echoBypassed = true
        s.loop.load([pair()], persist: false)
        s.loop.play()
        s.scene.layers[0].pan = -0.77
        let snapshot = PerformanceFile(committed: s)
        XCTAssertFalse(try XCTUnwrap(snapshot.instruments.first).isOriginal)
        // Deferred autosave must remain a snapshot after another project loads.
        s.loop.load([], persist: false)
        s.scene = .seaGlass
        let binary = try snapshot.sessionData()
        XCTAssertTrue(binary.starts(with: "bplist00".utf8))
        let legacy = try PropertyListDecoder().decode(Recording.self, from: binary)
        XCTAssertEqual(legacy.bars, 1)
        XCTAssertEqual(legacy.takes.first?.map(\.beat), [0, 4])
        XCTAssertEqual(legacy.takes.first?.map(\.hit.id), [1, 1])
        try PerformanceFile.validateTakes(legacy.takes, bars: legacy.bars)
        XCTAssertThrowsError(try PerformanceFile.session(from: PropertyListEncoder().encode(legacy)))

        let recovered = try PerformanceFile.session(from: binary)
        XCTAssertEqual(recovered.scene, snapshot.scene)
        XCTAssertEqual(recovered.map, snapshot.map)
        XCTAssertEqual(recovered.bpm, 137)
        XCTAssertEqual(recovered.instruments, snapshot.instruments)
        XCTAssertEqual(recovered.chords, 0.31)
        XCTAssertTrue(recovered.echoBypassed)
        XCTAssertEqual(recovered.neural, snapshot.neural)
        let json = JSONEncoder()
        json.outputFormatting = .sortedKeys
        let portable = try json.encode(snapshot)
        XCTAssertEqual(try json.encode(recovered), portable)
        XCTAssertEqual(try PerformanceFile.decode(portable).instruments, snapshot.instruments)
        XCTAssertThrowsError(try PerformanceFile.decode(binary))
        XCTAssertThrowsError(try PerformanceFile.session(from: portable))
        let xml = PropertyListEncoder()
        xml.outputFormat = .xml
        XCTAssertThrowsError(try PerformanceFile.session(from: xml.encode(snapshot)))
    }

    func testAutosaveWhileArmedAndRecordingExcludesTheOpenPassWithoutInterruptingIt() throws {
        let s = try studio()
        defer { s.loop.stop() }
        s.loop.toggleRecord()
        XCTAssertTrue(s.loop.armed)
        XCTAssertThrowsError(try PerformanceFile(s))
        let blank = try PerformanceFile(committed: s).sessionData()
        XCTAssertTrue(try PerformanceFile.session(from: blank).takes.isEmpty)
        XCTAssertTrue(s.loop.armed)
        s.loop.toggleRecord()
        s.loop.load([pair()], persist: false)
        s.loop.toggleRecord()
        let overdub = pair(id: 7)
        s.loop.record(overdub[0])
        XCTAssertTrue(s.loop.recording)
        XCTAssertThrowsError(try PerformanceFile(s))
        let inFlight = PerformanceFile(committed: s)
        XCTAssertTrue(s.loop.recording && s.loop.playing)
        s.loop.record(overdub[1])
        s.loop.stop()
        let prior = try PerformanceFile.session(from: inFlight.sessionData())
        XCTAssertEqual(prior.takes.count, 1)
        XCTAssertEqual(prior.instruments.count, 1)
        XCTAssertEqual(prior.takes.first?.first?.hit.id, 1)
        let complete = try PerformanceFile.session(from: PerformanceFile(s).sessionData())
        XCTAssertEqual(complete.takes.count, 2)
        XCTAssertEqual(complete.takes.last?.map(\.hit.id), [7, 7])
    }

    func testRejectsPartialUnsupportedAndInconsistentSnapshots() throws {
        let s = try studio()
        s.loop.load([pair()], persist: false)
        let binary = try PerformanceFile(committed: s).sessionData()
        XCTAssertThrowsError(try PerformanceFile.session(from: binary.dropLast()))
        let plist = try PropertyListSerialization.propertyList(from: binary, format: nil)
        let fields = try XCTUnwrap(plist as? [String: Any])
        func changing(_ key: String, to value: Any?) throws -> Data {
            var updated = fields
            updated[key] = value
            return try PropertyListSerialization.data(fromPropertyList: updated, format: .binary, options: 0)
        }
        let future = try changing("version", to: 2)
        let changedSchema = try PropertyListSerialization.data(
            fromPropertyList: ["format": "InstruPad", "version": 3, "tracks": [Int]()] as [String: Any],
            format: .binary, options: 0)
        for unsupported in [future, changedSchema] {
            XCTAssertThrowsError(try PerformanceFile.session(from: unsupported)) { error in
                guard case PerformanceFile.Failure.version = error else { return XCTFail("\(error)") }
            }
        }
        for malformed in try [
            changing("format", to: "Other"), changing("version", to: nil),
            changing("bpm", to: 0), changing("bars", to: Int.max),
            changing("master", to: 2.0), changing("map", to: nil),
            changing("instruments", to: [Int]()), changing("takes", to: [[Int]()]),
        ] {
            XCTAssertThrowsError(try PerformanceFile.session(from: malformed))
        }
        // Even a snapshot constructed in memory must pass before a write.
        s.loop.load([[pair()[0]]], persist: false)
        XCTAssertThrowsError(try PerformanceFile(committed: s).sessionData())
    }

    func testLegacyValidationBoundsBeforeArithmeticAndAcceptsOldLayers() throws {
        // Above-unity trim is used by accompaniment. The take's IDs are
        // independent of other passes, even at the old low end of the range.
        let notes = pair(gain: 1.02)
        try PerformanceFile.validateTakes([notes, notes], bars: 1)
        try PerformanceFile.validateTakes([], bars: 16)
        for bars in [Int.min, -1, 0, 3, Int.max] {
            XCTAssertThrowsError(try PerformanceFile.validateTakes([notes], bars: bars))
        }
        for id in [Int.min, -1, 0, Int.max] {
            XCTAssertThrowsError(try PerformanceFile.validateTakes([pair(id: id)], bars: 1))
        }
        var late = notes, infinite = notes, nan = notes
        late[1].beat = 4.01
        infinite[1].hit.pressure = .infinity
        var values = SIMD16<Float>(repeating: 0.5)
        values[7] = .nan
        nan[0].hit.neural = NeuralTone(values: values, speed: 0, area: 0, deep: 0)
        for invalid in [[], [notes[0]], [notes[1]], [notes[0], notes[0], notes[1]],
                        late, infinite, nan, pair(gain: .nan)] {
            XCTAssertThrowsError(try PerformanceFile.validateTakes([invalid], bars: 1))
        }
    }

    func testEveryFactorySceneAndBundledStudyRoundTripsInBinary() throws {
        let s = try studio()
        for scene in Scene.library {
            s.scene = scene
            let data = try PerformanceFile(committed: s).sessionData()
            XCTAssertEqual(try PerformanceFile.session(from: data).scene, scene, scene.name)
        }
        let studies: [(String, Int, () -> [BeatEvent])] = [
            ("La Jolla", 4, { Bounce.demo }),
            ("Undertow", 4, { Bounce.undertow() }),
            ("Expression", 4, { Bounce.expressionStudy() }),
            ("Aftertouch", 4, { Bounce.aftertouchStudy() }),
            ("Sea Glass", 4, { Bounce.seaGlassStudy() }),
            ("Phrasing", 8, { Bounce.phrasingStudy() }),
            ("Duet", 8, { Bounce.duetStudy() }),
            ("Ensemble", 8, { EnsembleStudy.score(voice: .drums, style: .sway, mix: 1, chords: true) }),
        ]
        for (name, bars, make) in studies {
            try autoreleasepool {
                let score = make()
                s.loop.bars = bars
                s.loop.load([score], persist: false)
                let binary = try PerformanceFile(committed: s).sessionData()
                let restored = try PerformanceFile.session(from: binary)
                let result = try XCTUnwrap(restored.takes.first)
                XCTAssertEqual(result.count, score.count, name)
                XCTAssertTrue(zip(score, result).allSatisfy { a, b in
                    a.beat == b.beat && a.kind == b.kind && a.hit.id == b.hit.id &&
                    a.hit.pitch == b.hit.pitch && a.hit.layers == b.hit.layers &&
                    a.hit.touch == b.hit.touch && a.hit.neural == b.hit.neural
                }, name)
            }
        }
    }
}
