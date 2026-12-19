import Resonator
import XCTest

@testable import Instrument

/// A one-bar project at 120 bpm. Advance the main-thread clock explicitly
/// so a note, rather than a timer callback, can arrive first at the wrap.
final class HeldPunchTests: XCTestCase {
    private final class Clock { var now = 100.0 }

    private func note(_ id: Int, _ kind: BeatEvent.Kind, _ pitch: Double = 62,
                      input: Routing = .keys, beat: Double = 0) -> BeatEvent {
        let hit = Hit(id: id, pitch: pitch, velocity: 0.7, pressure: 0.5, slide: 0.4, x: 0.5,
                      layers: Scene.silk.layers, source: Keymap(), input: input)
        return BeatEvent(beat: beat, kind: kind, hit: hit)
    }

    private func withLoop(empty: Bool = false, _ run: (Looper, Clock) throws -> Void) throws {
        let ptr = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(ptr) }
        let time = Clock()
        let loop = Looper(ptr: ptr, uptime: { time.now })
        defer { loop.stop() }
        loop.bpm = 120
        loop.bars = 1
        if !empty { loop.load([[note(1, .on), note(1, .off, beat: 1)]], persist: false) }
        loop.play()
        try run(loop, time)
    }

    @MainActor func testOverlappingChordsRetainCommonVoicesWithoutRetrigger() throws {
        try withLoop { loop, time in
            loop.record(note(2, .on, 50, input: .chords))
            loop.toggleRecord()
            time.now = 101.9
            loop.record(note(3, .on, 54, input: .chords))
            loop.record(note(4, .on, 57, input: .chords))

            // D major to B minor changes A to B. Studio keeps the
            // common D and F♯ voices without sending fresh attacks.
            time.now = 102.5
            loop.record(note(4, .off, 57, input: .chords))
            loop.record(note(5, .on, 59, input: .chords))
            time.now = 103
            for (id, pitch) in [(2, 50.0), (3, 54.0), (5, 59.0)] {
                loop.record(note(id, .off, pitch, input: .chords))
            }
            loop.stop()
            XCTAssertEqual(loop.count, 2)
            let take = try XCTUnwrap(loop.snapshot().last)
            XCTAssertEqual(take.map(\.beat), [0, 0, 0, 1, 1, 2, 2, 2])
            XCTAssertEqual(take.filter { $0.kind == .on }.map(\.hit.pitch), [50, 54, 57, 59])
            XCTAssertEqual(take.filter { $0.kind == .off }.map(\.hit.id), [4, 2, 3, 5])
            loop.revoice(Keymap(root: 5))
            loop.play()
            XCTAssertEqual(loop.sounding[-2]?.pitch, 53)
            XCTAssertEqual(loop.sounding[-3]?.pitch, 57)
            XCTAssertEqual(loop.sounding[-4]?.pitch, 60)
            XCTAssertNil(loop.sounding[-5])
        }
    }

    @MainActor func testPedaledTouchUsesLatestExpressionAndMixerBeforeLift() throws {
        try withLoop { loop, time in
            var hand = HandEngine()
            hand.config.pedal = true
            loop.toggleRecord()
            let finger = PadFinger(id: 8, x: 0.3, y: 0.5, pressure: 0.63)
            for e in hand.frame([finger], at: 0) { loop.record(e) }
            for e in hand.frame([], at: 0.4) { loop.record(e) }
            var config = hand.config
            config.layers[0].pan = -0.73
            let edit = try XCTUnwrap(hand.remix(config).first)
            loop.record(edit)
            time.now = 102.25
            for e in hand.lift() { loop.record(e) }
            loop.stop()
            let take = try XCTUnwrap(loop.snapshot().last)
            XCTAssertEqual(take.map(\.kind), [.on, .off])
            XCTAssertEqual(take.map(\.beat), [0, 0.5])
            let attack = try XCTUnwrap(take.first)
            XCTAssertNil(attack.previous)
            XCTAssertEqual(attack.hit.layers[0].pan, -0.73)
            XCTAssertNotNil(attack.hit.touch)
            XCTAssertEqual(attack.hit.touch, edit.hit.touch)
            XCTAssertEqual(attack.hit.pressure, edit.hit.pressure)
        }
    }

    @MainActor func testLatePreWrapFrameAndDownbeatReleaseDoNotLeavePhantomNotes() throws {
        try withLoop { loop, time in
            loop.toggleRecord()
            for id in 2...4 { loop.record(note(id, .on)) }
            loop.record(note(2, .off))
            time.now = 102
            loop.record(note(3, .off))
            time.now = 102.125
            loop.record(note(5, .on))
            // A pad frame queued before the keyboard arrives after it.
            loop.record(note(4, .off), at: 101.999)
            loop.record(note(6, .on), at: 101.998)
            loop.record(note(6, .move, 66), at: 101.999)
            time.now = 102.5
            loop.record(note(5, .off))
            loop.record(note(6, .off, 66))
            loop.stop()
            let take = try XCTUnwrap(loop.snapshot().last)
            XCTAssertEqual(take.map(\.hit.id), [6, 5, 5, 6])
            XCTAssertEqual(take.map(\.beat), [0, 0.25, 1, 1])
            XCTAssertEqual(take.first?.hit.pitch, 66)
        }
    }

    @MainActor func testRepeatAfterWrapKeepsItsOffsetWithoutTwoNoteOns() throws {
        try withLoop { loop, time in
            loop.toggleRecord()
            loop.record(note(2, .on, input: .pad))
            var repeatMove = note(2, .move, input: .pad)
            repeatMove.hit.strikes = 1
            repeatMove.hit.pressure = 0.79
            repeatMove.hit.phrase = Phrasing(link: 0.5, repeated: true)
            loop.record(repeatMove)
            time.now = 102.125
            loop.record(repeatMove)
            time.now = 102.5
            loop.stop()
            let take = try XCTUnwrap(loop.snapshot().last)
            XCTAssertEqual(take.map(\.kind), [.on, .move, .off])
            XCTAssertEqual(take.map(\.beat), [0, 0.25, 1])
            XCTAssertNil(take.first?.hit.strikes)
            XCTAssertEqual(take.first?.hit.phrase?.repeated, false)
            XCTAssertEqual(take.first?.hit.pressure, 0.79)
            XCTAssertEqual(take.filter(\.repeatAttack).map(\.beat), [0.25])
        }
    }

    @MainActor func testGeneratedGatesNeverMasqueradeAsPlantedNotesOrCauseAnEarlyHandoff() throws {
        try withLoop { loop, time in
            var calls = [[Bool]]()
            loop.onFirstReplay = { calls.append([$0, $1]) }
            loop.toggleRecord()
            var step = note(2, .on), duet = note(3, .on)
            step.hit.arpeggiated = true
            duet.hit.flowPart = .bed
            loop.record(step)
            loop.record(duet)
            loop.record(note(4, .on))
            time.now = 102.125
            loop.record(note(4, .off))
            // A second gate was queued just before the wrap, but did not
            // reach the recorder until after the keyboard opened the take.
            var queued = step
            queued.hit.id = 5
            loop.record(queued, at: 101.999)
            step.kind = .off
            duet.kind = .off
            loop.record(step)
            loop.record(duet)
            time.now = 104
            loop.toggleRecord()
            XCTAssertTrue(calls.isEmpty)
            XCTAssertEqual(loop.snapshot().last?.map(\.hit.id), [4, 4])

            loop.toggleRecord()
            time.now = 106
            step.kind = .on
            loop.record(step)
            time.now = 108
            loop.toggleRecord()
            XCTAssertEqual(calls, [[false, true]])
            XCTAssertEqual(loop.snapshot().last?.map(\.hit.id), [2, 2])
        }
    }

    @MainActor func testSameFingerSurvivesSuccessivePunchesButReleasesEndCapture() throws {
        try withLoop { loop, time in
            loop.record(note(1, .on))
            for start in [102.0, 106.0] {
                loop.toggleRecord()
                time.now = start
                loop.record(note(999, .off)) // Advance transport without a real performance event.
                time.now += 2
                loop.toggleRecord()
                XCTAssertEqual(loop.snapshot().last?.map(\.beat), [0, 4])
            }
            XCTAssertEqual(loop.count, 3)
            XCTAssertEqual(loop.sounding.count, 3, "Each pass uses an independent playback ID")
            loop.record(note(1, .off))
            loop.toggleRecord()
            time.now = 110
            loop.record(note(999, .off))
            loop.stop()
            XCTAssertEqual(loop.count, 3)
        }
    }

    @MainActor func testStopPanicLoadAndEmptyFirstTakeNeverSeedAnOldVoice() throws {
        enum Reset: CaseIterable { case stop, panic, load, first }
        for reset in Reset.allCases {
            try withLoop(empty: reset == .first) { loop, time in
                loop.record(note(2, .on))
                switch reset {
                case .stop: loop.stop()
                case .panic:
                    loop.stop()
                    loop.record(note(2, .off)) // Studio releases after stopping.
                case .load: loop.load(loop.snapshot(), persist: false)
                case .first: break
                }
                loop.play()
                loop.toggleRecord()
                time.now = 102.5
                loop.record(note(2, .move))
                loop.stop()
                XCTAssertEqual(loop.count, reset == .first ? 0 : 1, "\(reset)")
            }
        }
    }
}
