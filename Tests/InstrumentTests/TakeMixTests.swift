import Foundation
import Resonator
import XCTest

@testable import Instrument

/// Clock-driven transport checks use no live device, sleeps or run-loop timing.
@MainActor final class TakeMixTests: XCTestCase {
    private final class Clock { var now = 100.0 }

    private func withLoop(_ body: (Looper, Clock) throws -> Void) throws {
        let ptr = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(ptr) }
        let clock = Clock()
        let loop = Looper(ptr: ptr, uptime: { clock.now })
        loop.bpm = 120
        loop.bars = 1
        defer { loop.stop() }
        try body(loop, clock)
    }

    private func mix(_ level: Double = 1, muted: Bool = false, solo: Bool = false, pinned: Bool = false) -> TakeMix {
        var result = TakeMix()
        result.level = level
        result.muted = muted
        result.solo = solo
        result.pinned = pinned
        return result
    }

    private func line(_ id: Int, pitch: Double = 62, part: FlowPart? = nil, end: Double = 3) -> [BeatEvent] {
        var hit = Hit(id: id, pitch: pitch, velocity: 0.75, pressure: 0.25, slide: 0.4, x: 0.5,
                      layers: [Layer(5, 0.6)], source: Keymap(), input: .keys,
                      flowPart: part, flowMix: part == nil ? nil : 0.75)
        let attack = BeatEvent(beat: 0, kind: .on, hit: hit)
        hit.pressure = 0.84
        return [attack, BeatEvent(beat: 1, kind: .move, hit: hit), BeatEvent(beat: end, kind: .off, hit: hit)]
    }

    private func audible(_ loop: Looper, _ ids: Set<Int>, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(Set(loop.sounding.keys), ids, file: file, line: line)
        XCTAssertEqual(Set(loop.score.map(\.hit.id)), ids, file: file, line: line)
        XCTAssertEqual(Set(loop.noteEdges.map(\.hit.id)), ids, file: file, line: line)
    }

    func testSoloIsAdditiveAndMuteAndZeroLevelWinWithoutLosingNotes() throws {
        try withLoop { loop, _ in
            loop.load([line(2), line(3), line(4)], persist: false)
            loop.play()
            let anchor = loop.transport.anchor
            var transportChanges = 0
            loop.onTransport = { _ in transportChanges += 1 }
            loop.setTakeMix(mix(0.5, solo: true), at: 0)
            audible(loop, [-2])
            XCTAssertTrue(loop.isTakeAudible(0))
            XCTAssertFalse(loop.isTakeAudible(2))
            XCTAssertTrue(loop.instruments[0].isOriginal, "Level and solo must not replace the patch")
            let voice = try XCTUnwrap(loop.sounding[-2])
            XCTAssertEqual(voice.layerGains[0], 0.3, accuracy: 1e-8)
            XCTAssertEqual(voice.velocity, 0.75)
            XCTAssertEqual(voice.pressure, 0.25)
            loop.setTakeMix(mix(solo: true), at: 2)
            audible(loop, [-2, -4])
            loop.setTakeMix(mix(0.5, muted: true, solo: true), at: 0)
            audible(loop, [-4])
            XCTAssertFalse(loop.isTakeAudible(0))
            loop.clearSolos()
            audible(loop, [-3, -4])
            XCTAssertEqual(loop.instruments[0].mix, mix(0.5, muted: true))
            loop.setTakeMix(mix(0), at: 1)
            audible(loop, [-4])
            XCTAssertFalse(loop.isTakeAudible(1))
            loop.setTakeMix(mix(muted: true), at: 2)
            audible(loop, [])
            XCTAssertEqual(loop.snapshot().map(\.count), [3, 3, 3])
            XCTAssertEqual(loop.snapshot()[0][0].hit.layerGains[0], 0.6)
            loop.resetTakeMix()
            audible(loop, [-2, -3, -4])
            XCTAssertTrue(loop.instruments.allSatisfy { $0.mix == TakeMix() })
            XCTAssertTrue(loop.playing)
            XCTAssertEqual(loop.transport.anchor, anchor)
            XCTAssertEqual(transportChanges, 0)
        }
    }

    func testSilentSeekThenUnmuteChasesCurrentPressureAndRespectsPastReleases() throws {
        try withLoop { loop, clock in
            loop.load([line(10), line(11, end: 1.25)], persist: false)
            loop.setTakeMix(mix(muted: true), at: 0)
            loop.setTakeMix(mix(0), at: 1)
            loop.followsClock = true
            loop.follow(ClockBeat(position: 65.5, time: clock.now, bpm: 120, seek: true))
            let before = loop.transport
            XCTAssertTrue(loop.sounding.isEmpty)
            loop.revoice(Keymap(root: 5))
            XCTAssertTrue(loop.sounding.isEmpty)
            loop.setTakeScene(.undertow, at: 0)
            XCTAssertTrue(loop.sounding.isEmpty)
            loop.setTakeMix(mix(0.25, pinned: true), at: 0)
            let held = try XCTUnwrap(loop.sounding[-10])
            XCTAssertEqual(held.pressure, 0.84)
            XCTAssertEqual(held.pitch, 65)
            XCTAssertEqual(held.layers[0].patch, Scene.undertow.layers[0].patch)
            XCTAssertEqual(held.layerGains[0], Scene.undertow.layers[0].gain * 0.25, accuracy: 1e-8)
            loop.setTakeMix(mix(), at: 1)
            XCTAssertNil(loop.sounding[-11], "An ended voice must not reappear when its fader rises")
            XCTAssertEqual(loop.transport, before)
            XCTAssertEqual(loop.position, 1.5)
            clock.now += 1
            loop.follow(ClockBeat(position: 67.5, time: clock.now, bpm: 120, seek: true))
            loop.resetTakeMix()
            XCTAssertTrue(loop.sounding.isEmpty)
        }
    }

    func testPinningProtectsHeldVoicesAndDuetWhileOtherTakesFollowTheScene() throws {
        try withLoop { loop, clock in
            let paired = (line(7) + line(8, pitch: 50, part: .bass)).sorted { $0.beat < $1.beat }
            loop.load([paired, line(9)], persist: false)
            loop.play()
            clock.now += 0.75
            loop.pause()
            loop.setTakeMix(mix(0.4), at: 0)
            loop.setTakeScene(.undertow, at: 0)
            XCTAssertEqual(loop.instruments[0].assignedName, Scene.undertow.name)
            XCTAssertEqual(loop.instruments[0].mix, mix(0.4, pinned: true))
            XCTAssertTrue(loop.paused)
            XCTAssertTrue(loop.sounding.isEmpty)
            loop.play()
            let transport = loop.transport
            loop.changeSound(from: .silk, to: .seaGlass, replacing: [0, 1, 2])
            XCTAssertEqual(loop.sounding[-7]?.layers.first?.patch, Scene.undertow.layers[0].patch)
            XCTAssertEqual(loop.sounding[-9]?.layers.first?.patch, Scene.seaGlass.layers[0].patch)
            let partner = try XCTUnwrap(loop.sounding[-8])
            XCTAssertEqual(partner.flowPart, .bass)
            XCTAssertEqual(partner.layers.map(\.patch), [5])
            XCTAssertEqual(partner.layerGains[0], 0.6 / 0.75 * 0.4, accuracy: 1e-8)
            loop.setTakeScene(.stillwater, at: 0)
            XCTAssertEqual(loop.sounding[-7]?.layers.first?.patch, Scene.stillwater.layers[0].patch)
            XCTAssertEqual(loop.sounding[-7]?.pressure, 0.84)
            XCTAssertEqual(loop.transport, transport)
            XCTAssertEqual(loop.position, 1.5)
            loop.resetTakeMix()
            XCTAssertEqual(loop.instruments[0].assignedName, Scene.stillwater.name)
            XCTAssertEqual(loop.instruments[0].mix, TakeMix())
            XCTAssertEqual(loop.sounding[-7]?.layers.first?.patch, Scene.stillwater.layers[0].patch)
            loop.changeSound(from: .seaGlass, to: .silk, replacing: [0, 1, 2])
            XCTAssertEqual(loop.sounding[-7]?.layers.first?.patch, Scene.silk.layers[0].patch)
            loop.setTakeMix(mix(0.33, solo: true), at: 0)
            loop.setTakeScene(.seaGlass, at: 0)
            loop.setTakeScene(nil, at: 0)
            XCTAssertTrue(loop.instruments[0].isOriginal)
            XCTAssertNil(loop.instruments[0].assignedName)
            XCTAssertEqual(loop.instruments[0].mix, mix(0.33, solo: true))
            XCTAssertEqual(loop.sounding[-7]?.layers.first?.patch, 5)
            XCTAssertEqual(loop.snapshot()[0][0].hit.layers.first?.patch, 5)
            XCTAssertNil(loop.sounding[-9])
            loop.restoreInstruments()
            XCTAssertTrue(loop.instruments.allSatisfy(\.isOriginal))
            XCTAssertEqual(loop.instruments[0].mix, mix(0.33, solo: true))
            loop.clearSolos()
            XCTAssertEqual(loop.sounding[-9]?.layers.first?.patch, 5)
        }
    }

    func testTakeGainAfterVoiceCeilingAndEditsNeverAccumulateInTheSource() throws {
        try withLoop { loop, _ in
            var hot = line(6, part: .rhythm)
            for i in hot.indices { hot[i].hit.flowMix = 0.25 }
            loop.load([hot], persist: false)
            loop.play()
            for level in [0.95, 0.1, 0.66, 0.5, 0.1] {
                loop.setTakeMix(mix(level), at: 0)
                let voice = try XCTUnwrap(loop.sounding[-6])
                XCTAssertEqual(voice.layerGains[0], level, accuracy: 1e-8)
                XCTAssertEqual(voice.layers.first?.gain, 0.6)
                XCTAssertTrue(loop.score.allSatisfy { $0.hit.layerGains[0] == level })
            }
            XCTAssertTrue(loop.snapshot()[0].allSatisfy { $0.hit.takeLevel == nil })
            loop.resetTakeMix()
            XCTAssertNil(loop.sounding[-6]?.takeLevel)
        }
    }

    func testInvalidEditsAndStaleTakeIndicesCannotDisturbPlaybackOrRequestSaves() throws {
        try withLoop { loop, _ in
            loop.load([line(12)], persist: false)
            loop.play()
            var saves = 0
            loop.onMixChange = { saves += 1 }
            for index in [-1, 1, Int.max] {
                XCTAssertFalse(loop.isTakeAudible(index))
                loop.setTakeMix(mix(muted: true), at: index)
                loop.setTakeScene(.silk, at: index)
            }
            var invalid = Scene.silk
            invalid.layers.removeLast()
            loop.setTakeScene(invalid, at: 0)
            for value in [Double.nan, .infinity, -.infinity, -0.01, 1.01] {
                loop.setTakeMix(mix(value), at: 0)
                var bad = PlaybackSound()
                bad.mix = mix(value)
                XCTAssertFalse(bad.isPlayable)
            }
            loop.setTakeMix(TakeMix(), at: 0)
            loop.clearSolos()
            loop.resetTakeMix()
            XCTAssertEqual(saves, 0)
            XCTAssertEqual(loop.instruments, [PlaybackSound()])
            audible(loop, [-12])
            loop.setTakeMix(mix(0.6), at: 0)
            loop.setTakeMix(mix(0.6), at: 0)
            XCTAssertEqual(saves, 1)
        }
        var resolved = line(9)
        resolved[0].hit.takeLevel = 0.5
        XCTAssertThrowsError(try PerformanceFile.validateTakes([resolved], bars: 1))
    }

    func testUndoRedoRestoresSoloAndAssignmentWithCollidingFingerIDs() throws {
        try withLoop { loop, _ in
            loop.load([line(5), line(5, pitch: 69)], persist: false)
            loop.setTakeMix(mix(0.7), at: 0)
            loop.setTakeMix(mix(0.48, solo: true), at: 1)
            loop.setTakeScene(.silk, at: 1)
            let before = loop.instruments
            XCTAssertEqual(loop.score.map(\.hit.pitch), [69, 69, 69])
            loop.undo()
            XCTAssertTrue(loop.canRedo)
            XCTAssertEqual(loop.instruments, [before[0]])
            XCTAssertTrue(loop.isTakeAudible(0))
            XCTAssertEqual(loop.score.map(\.hit.pitch), [62, 62, 62])
            loop.redo()
            XCTAssertEqual(loop.instruments, before)
            XCTAssertFalse(loop.isTakeAudible(0))
            loop.play()
            XCTAssertEqual(loop.sounding.values.map(\.pitch), [69])
            loop.clearSolos()
            XCTAssertEqual(Set(loop.sounding.values.map(\.pitch)), [62, 69])
            XCTAssertEqual(loop.instruments[1].mix, mix(0.48, pinned: true))
            XCTAssertEqual(loop.instruments[1].assignedName, Scene.silk.name)
            loop.load([], persist: false)
            XCTAssertTrue(loop.instruments.isEmpty)
            XCTAssertTrue(loop.score.isEmpty)
            XCTAssertFalse(loop.canRedo)
        }
    }

    func testChangingAMutedBackingDuringOverdubDoesNotPrintItsFaderOrPinOnTheNewTake() throws {
        try withLoop { loop, clock in
            loop.load([line(2)], persist: false)
            loop.setTakeMix(mix(muted: true), at: 0)
            loop.play()
            loop.toggleRecord()
            let solo = line(3, pitch: 69)
            clock.now += 2
            loop.record(solo[0])
            XCTAssertTrue(loop.recording)
            loop.setTakeMix(mix(0.24), at: 0)
            loop.setTakeScene(.undertow, at: 0)
            XCTAssertTrue(loop.recording)
            XCTAssertEqual(loop.sounding[-2]?.layers.first?.patch, Scene.undertow.layers[0].patch)
            clock.now += 0.5
            loop.record(solo[1])
            clock.now += 1
            loop.record(solo[2])
            clock.now += 0.5
            loop.toggleRecord()
            XCTAssertEqual(loop.instruments.map(\.mix), [mix(0.24, pinned: true), TakeMix()])
            XCTAssertEqual(loop.instruments.last, PlaybackSound())
            XCTAssertEqual(loop.snapshot().last?.map(\.beat), [0, 1, 3])
            audible(loop, [-2, -3])
            XCTAssertEqual(loop.sounding[-3]?.layers.first?.patch, 5)
            XCTAssertEqual(loop.sounding[-3]?.layerGains[0], 0.6)
        }
    }

    func testPortableSnapshotAndImmediateQuitPreserveRawTakesAndMix() async throws {
        let name = "TakeMixTests." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let file = home.appendingPathComponent("current.loop")
        defer {
            prefs.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: home)
        }
        let s = Studio(preferences: prefs, loopFile: file)
        s.load()
        s.scene = .silk
        s.loop.load([line(1), line(2), line(3)])
        s.loop.play()
        s.loop.setTakeMix(mix(0.37, muted: true), at: 0)
        s.loop.setTakeMix(mix(0.8, solo: true), at: 1)
        s.loop.setTakeScene(.seaGlass, at: 1)
        XCTAssertEqual(s.scene, .silk, "A take assignment must leave global effects untouched")
        let expected = s.loop.instruments
        let snapshot = try PerformanceFile(s)
        XCTAssertNil(s.close(), "Quit must flush edits even before the mix debounce fires")
        let saved = try PerformanceFile.session(from: Data(contentsOf: file))
        XCTAssertEqual(saved.instruments, expected)
        XCTAssertEqual(saved.takes.map(\.count), [3, 3, 3])
        let reopened = Studio(preferences: prefs, loopFile: file)
        reopened.load()
        defer { reopened.close() }
        XCTAssertEqual(reopened.loop.instruments, expected)
        XCTAssertEqual(reopened.loop.score.map(\.hit.id), [-2, -2, -2])
        reopened.loop.resetTakeMix()
        XCTAssertEqual(reopened.loop.score.count, 9)
        let decoded = try PerformanceFile.decode(JSONEncoder().encode(snapshot))
        // Files from before the take mixer have no strip fields.
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        fields["instruments"] = Array(repeating: ["edits": [String: String]()], count: 3)
        let legacy = try PerformanceFile.decode(JSONSerialization.data(withJSONObject: fields))
        XCTAssertTrue(legacy.instruments.allSatisfy { $0.mix == TakeMix() && $0.isOriginal })
        var bad = expected
        bad[0].mix = mix(1.5)
        fields["instruments"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(bad))
        XCTAssertThrowsError(try PerformanceFile.decode(JSONSerialization.data(withJSONObject: fields)))
        try reopened.restorePerformance(decoded)
        XCTAssertEqual(reopened.loop.instruments, expected)
        XCTAssertEqual(reopened.loop.snapshot()[1].first?.hit.layers.first?.patch, 5)
        reopened.loop.play()
        audible(reopened.loop, [-2])
        XCTAssertEqual(reopened.loop.sounding[-2]?.layers.first?.patch, Scene.seaGlass.layers[0].patch)

        // An undo can arrive before the debounce, too. The safety copy
        // must retain the just-edited take, not its initial assignment.
        reopened.loop.setTakeMix(mix(0.27), at: 2)
        reopened.loop.setTakeScene(.stillwater, at: 2)
        let beforeUndo = reopened.loop.instruments
        reopened.loop.undo()
        let safety = try await reopened.readSafetyCopy()
        XCTAssertEqual(safety.instruments, beforeUndo)
        XCTAssertEqual(safety.takes.count, 3)
        XCTAssertEqual(reopened.loop.count, 2)
    }
}
