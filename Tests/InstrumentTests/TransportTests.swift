import Resonator
import XCTest

@testable import Instrument

/// A synchronous main-thread test can advance past a beat or an entire
/// bar before the next timer callback, just like a late transport key.
final class TransportTests: XCTestCase {
    private final class Time { var now = 100.0 }

    private func withLoop(_ test: (Looper, Time) throws -> Void) throws {
        let ptr = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(ptr) }
        let time = Time()
        let loop = Looper(ptr: ptr, uptime: { time.now })
        defer { loop.stop() }
        loop.bars = 1
        loop.bpm = 120
        try test(loop, time)
    }

    private func note(_ id: Int, _ kind: BeatEvent.Kind, _ beat: Double, pressure: Double = 0.48) -> BeatEvent {
        let hit = Hit(id: id, pitch: 62, velocity: 0.7, pressure: pressure, slide: 0.3, x: 0.4,
                      layers: Scene.silk.layers, source: Keymap(), input: .pad)
        return BeatEvent(beat: beat, kind: kind, hit: hit)
    }

    @MainActor func testMutedGuideTracksThePlayheadWithNoNotesInTheEngineOrExport() throws {
        try withLoop { loop, time in
            let score = [note(1, .on, 0.5), note(1, .off, 1.0)]
            loop.load([score], persist: false)
            loop.setTakeMix(TakeMix(muted: true), at: 0)
            let revision = loop.revision
            let map = Keymap()
            func cues() -> [PracticeCue] { loop.padCues(map: map, split: false) }
            loop.togglePadGuide()
            XCTAssertEqual(loop.guidedTake, 0)
            XCTAssertTrue(cues().isEmpty)
            loop.play()
            XCTAssertEqual(try XCTUnwrap(cues().first).until, 0.5, accuracy: 0.001)
            time.now += 0.345
            loop.pause()
            let held = try XCTUnwrap(cues().first)
            XCTAssertEqual(held.until, 0)
            XCTAssertEqual(held.lane, 5)
            time.now += 60
            loop.bpm = 60
            loop.play()
            XCTAssertEqual(try XCTUnwrap(cues().first).until, 0)
            XCTAssertTrue(loop.sounding.isEmpty)
            XCTAssertTrue(loop.score.isEmpty)
            XCTAssertTrue(loop.noteEdges.isEmpty)
            loop.followsClock = true
            loop.follow(ClockBeat(position: 3.75, time: time.now, bpm: 150, seek: true))
            XCTAssertEqual(try XCTUnwrap(cues().first).until, 0.75, accuracy: 0.001)
            loop.follow(ClockBeat(position: 6, time: time.now, bpm: 96, seek: true))
            XCTAssertTrue(cues().isEmpty)
            loop.stop()
            XCTAssertEqual(loop.revision, revision)
            XCTAssertEqual(loop.snapshot().first?.count, score.count)
        }
    }

    @MainActor func testPadGuideRemembersSelectionButNeverAttachesToReplacementData() throws {
        try withLoop { loop, _ in
            let melody = [note(1, .on, 0), note(1, .off, 2)]
            var played = melody, arpeggiated = melody, partner = melody
            for i in melody.indices {
                played[i].hit.input = .keys
                arpeggiated[i].hit.arpeggiated = true
                partner[i].hit.flowPart = .reply
            }
            loop.load([played, melody, arpeggiated, partner, melody], persist: false)
            XCTAssertEqual(loop.guideTakes, [1, 4])
            loop.setTakeMix(TakeMix(muted: true), at: 1)
            loop.togglePadGuide()
            XCTAssertEqual(loop.guidedTake, 1, "Prefer a muted melody when no part was chosen")
            loop.showPadGuide(for: 2)
            XCTAssertEqual(loop.guidedTake, 1)
            loop.showPadGuide(for: 4)
            loop.togglePadGuide()
            XCTAssertNil(loop.guidedTake)
            loop.togglePadGuide()
            XCTAssertEqual(loop.guidedTake, 4)
            loop.undo()
            XCTAssertNil(loop.guidedTake)
            loop.redo()
            XCTAssertNil(loop.guidedTake)
            loop.togglePadGuide()
            XCTAssertEqual(loop.guidedTake, 1)
            loop.load([played, melody], persist: false)
            XCTAssertNil(loop.guidedTake)
            loop.showPadGuide(for: 1)
            loop.load([], persist: false)
            loop.togglePadGuide()
            XCTAssertNil(loop.guidedTake)
        }
    }

    @MainActor func testFollowingAMutedTakeDoesNotRecordItsGuide() throws {
        try withLoop { loop, time in
            let score = [note(1, .on, 0), note(1, .off, 2)]
            loop.load([score], persist: false)
            loop.setTakeMix(TakeMix(muted: true), at: 0)
            loop.showPadGuide(for: 0)
            loop.toggleRecord()
            XCTAssertTrue(loop.recording)
            XCTAssertFalse(loop.padCues(map: Keymap(), split: false).isEmpty)
            loop.record(note(2, .on, 0))
            time.now += 0.5
            loop.record(note(2, .off, 1))
            loop.stop()
            XCTAssertEqual(loop.guidedTake, 0)
            XCTAssertEqual(loop.snapshot().last?.map(\.hit.id), [2, 2])
            XCTAssertEqual(loop.score.count, 2)
            XCTAssertEqual(loop.count, 2)
        }
    }

    @MainActor func testPauseResumesOnlyHeldVoicesAtLatestPressureWithNewSoundTempoAndKey() throws {
        try withLoop { loop, time in
            var pressure = note(2, .move, 1, pressure: 0.9)
            pressure.hit.strikes = 1
            let phrase = [note(1, .on, 0), note(1, .off, 0.25), note(2, .on, 0.5),
                          pressure, note(2, .off, 2), note(3, .on, 3), note(3, .off, 4)]
            loop.load([phrase], persist: false)
            loop.play()
            XCTAssertEqual(Set(loop.sounding.keys), [-1])
            time.now += 0.625
            loop.pause()
            XCTAssertTrue(loop.paused)
            XCTAssertFalse(loop.playing)
            XCTAssertNil(loop.transport.anchor)
            XCTAssertTrue(loop.sounding.isEmpty)
            XCTAssertEqual(loop.position, 1.25)
            time.now += 60
            loop.pause()
            loop.bpm = 60
            loop.revoice(Keymap(root: 5))
            loop.changeSound(from: .silk, to: .undertow, replacing: [0])
            XCTAssertTrue(loop.sounding.isEmpty)
            XCTAssertEqual(loop.position, 1.25)
            loop.play()
            XCTAssertFalse(loop.paused)
            XCTAssertTrue(loop.playing)
            XCTAssertEqual(loop.transport.anchor, time.now - 1.25)
            XCTAssertEqual(Set(loop.sounding.keys), [-2])
            let held = try XCTUnwrap(loop.sounding[-2])
            XCTAssertEqual(held.pressure, 0.9)
            XCTAssertNil(held.strikes)
            XCTAssertEqual(held.pitch, 65)
            XCTAssertEqual(held.layers[0].patch, Scene.undertow.layers[0].patch)
            XCTAssertEqual(loop.snapshot()[0][3].hit.layers, Scene.silk.layers)
            time.now += 0.75
            loop.pause()
            loop.play()
            XCTAssertTrue(loop.sounding.isEmpty, "A release exactly at the cue wins")
            loop.pause()
            loop.stop()
            XCTAssertFalse(loop.paused)
            XCTAssertEqual(loop.position, 0)
            loop.play()
            XCTAssertEqual(Set(loop.sounding.keys), [-1])
        }
    }

    @MainActor func testResumeAtLoopBoundaryContinuesExternalSongPositionInsteadOfSendingStart() throws {
        try withLoop { loop, time in
            loop.load([[note(1, .on, 0), note(1, .off, 1)]], persist: false)
            var sender = ClockSender()
            var messages = [ClockMessage]()
            loop.onTransport = { messages += sender.change($0, at: time.now) }
            loop.play()
            time.now += 6 // Three full cycles
            loop.pause()
            XCTAssertTrue(loop.paused)
            XCTAssertEqual(loop.position, 0)
            time.now += 10
            loop.play()
            XCTAssertEqual(messages, [.start, .tick, .stop, .position(48), .resume, .tick])
            XCTAssertEqual(Set(loop.sounding.keys), [-1])
            loop.stop()
            loop.play()
            XCTAssertEqual(Array(messages.suffix(3)), [.stop, .start, .tick])
        }
    }

    @MainActor func testFollowTakesControlOfPausedCueAndLocalPauseStopsFollowing() throws {
        try withLoop { loop, time in
            loop.play()
            time.now += 0.5
            loop.pause()
            loop.followsClock = true
            loop.play()
            XCTAssertFalse(loop.playing)
            XCTAssertFalse(loop.paused)
            loop.follow(ClockBeat(position: 2, time: time.now, bpm: 120, seek: true))
            XCTAssertEqual(loop.position, 2)
            loop.pause()
            XCTAssertFalse(loop.paused)
            XCTAssertFalse(loop.playing)
            XCTAssertEqual(loop.position, 0)
            loop.followsClock = false
            loop.play()
            XCTAssertEqual(loop.position, 0)
        }
    }

    @MainActor func testRedoRestoresOriginalGesturesAndPerTakeEditsThroughCollidingFingerIDs() throws {
        try withLoop { loop, _ in
            var edit = PlaybackSound()
            edit.change(from: .silk, to: .undertow, replacing: [0])
            let mix = [PlaybackSound(), edit]
            let takes = [[note(1, .on, 0), note(1, .off, 1)],
                         [note(1, .on, 0, pressure: 0.77), note(1, .off, 4)]]
            var saves = 0
            loop.onSave = { saves += 1 }
            loop.load(takes, persist: false, instruments: mix)
            loop.play()
            loop.undo()
            XCTAssertFalse(loop.playing)
            XCTAssertTrue(loop.sounding.isEmpty)
            XCTAssertEqual(loop.instruments, [PlaybackSound()])
            loop.undo()
            loop.undo()
            XCTAssertFalse(loop.canUndo)
            XCTAssertTrue(loop.canRedo)
            XCTAssertTrue(loop.snapshot().isEmpty)
            loop.bars = 2
            loop.redo()
            XCTAssertEqual(loop.bars, 1)
            XCTAssertEqual(loop.instruments, [PlaybackSound()])
            loop.redo()
            loop.redo()
            XCTAssertEqual(saves, 4)
            XCTAssertFalse(loop.canRedo)
            XCTAssertEqual(loop.instruments, mix)
            XCTAssertEqual(loop.snapshot()[1][0].hit.id, 1)
            XCTAssertEqual(loop.snapshot()[1][0].hit.layers, Scene.silk.layers)
            loop.play()
            XCTAssertEqual(loop.sounding.count, 2)
            let edited = try XCTUnwrap(loop.sounding.values.first { $0.pressure == 0.77 })
            XCTAssertEqual(edited.layers[0].patch, Scene.undertow.layers[0].patch)
        }
    }

    @MainActor func testRecordingFromPauseCommitsHeldNotesAndOnlyRealTakesInvalidateRedo() throws {
        try withLoop { loop, time in
            let take = [note(1, .on, 0), note(1, .off, 1)]
            loop.load([take, take], persist: false)
            loop.undo()
            loop.play()
            time.now += 0.5
            loop.pause()
            loop.toggleRecord()
            XCTAssertEqual(loop.position, 0)
            XCTAssertFalse(loop.paused)
            XCTAssertTrue(loop.recording)
            XCTAssertFalse(loop.canUndo)
            XCTAssertFalse(loop.canRedo)
            loop.undo()
            loop.redo()
            XCTAssertTrue(loop.recording)
            loop.pause()
            XCTAssertFalse(loop.paused)
            XCTAssertTrue(loop.canRedo)
            loop.toggleRecord()
            loop.record(note(4, .on, 0))
            time.now += 0.875
            loop.pause()
            XCTAssertFalse(loop.canRedo)
            XCTAssertFalse(loop.recording)
            XCTAssertFalse(loop.playing)
            XCTAssertEqual(loop.snapshot().last?.map(\.kind), [.on, .off])
            XCTAssertEqual(loop.snapshot().last?.map(\.beat), [0, 1.75])
            loop.undo()
            loop.play()
            loop.toggleRecord()
            XCTAssertTrue(loop.armed)
            XCTAssertFalse(loop.canRedo)
            loop.pause()
            XCTAssertFalse(loop.armed)
            XCTAssertTrue(loop.canRedo)
            loop.load([take], persist: false)
            XCTAssertFalse(loop.canRedo)
        }
    }
}
