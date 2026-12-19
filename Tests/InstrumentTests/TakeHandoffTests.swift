import Resonator
import XCTest

@testable import Instrument

/// One two-second bar on a simulated clock. Deliver a recorder event on
/// the downbeat before the timer can fire, as the gesture queue often does.
final class TakeHandoffTests: XCTestCase {
    private final class Clock {
        var now = 100.0
        var calls = [[Bool]]()
    }

    private func withLoop(_ body: (Looper, Clock) -> Void) throws {
        let ptr = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(ptr) }
        let clock = Clock()
        let loop = Looper(ptr: ptr, uptime: { clock.now })
        defer { loop.stop() }
        loop.bars = 1
        loop.bpm = 120
        loop.onFirstReplay = { clock.calls.append([$0, $1]) }
        body(loop, clock)
    }

    private func note(_ id: Int, _ kind: BeatEvent.Kind, duet: FlowPart? = nil, arp: Bool = false) -> BeatEvent {
        let hit = Hit(id: id, pitch: 62, velocity: 0.8, pressure: 0.6, slide: 0.5, x: 0.5,
                      layers: Scene.silk.layers, source: Keymap(), flowPart: duet, arpeggiated: arp)
        return BeatEvent(beat: 0, kind: kind, hit: hit)
    }

    @MainActor func testCombinedTakeNotifiesOnceBeforePlaybackAndAllowsSynchronousReleases() throws {
        try withLoop { loop, clock in
            let release = note(2, .off, arp: true)
            loop.onFirstReplay = { [weak loop] duet, arp in
                clock.calls.append([duet, arp])
                XCTAssertEqual(loop?.count, 1)
                XCTAssertEqual(loop?.sounding.isEmpty, true)
                loop?.record(release)
            }
            loop.toggleRecord()
            loop.play()
            loop.record(note(1, .on, duet: .bed))
            loop.record(note(2, .on, arp: true))
            loop.record(note(3, .on, duet: .rhythm))
            XCTAssertTrue(clock.calls.isEmpty)
            clock.now += 2
            loop.record(release)
            XCTAssertEqual(clock.calls, [[true, true]])
            XCTAssertEqual(Set(loop.sounding.keys), [-1, -2, -3])
            loop.toggleRecord()
            clock.now += 2
            loop.record(release)
            XCTAssertTrue(loop.recording)
            clock.now += 2
            loop.record(release)
            XCTAssertEqual(loop.count, 1, "No take from an orphan release")
            XCTAssertEqual(clock.calls, [[true, true]])
        }
    }

    @MainActor func testEarlyPunchOutWaitsUntilWrapAndNextOverdubHasIndependentFlags() throws {
        try withLoop { loop, clock in
            loop.toggleRecord()
            loop.play()
            loop.record(note(1, .on, duet: .line))
            clock.now += 0.5
            loop.toggleRecord()
            XCTAssertEqual(loop.snapshot().first?.last?.beat, 1)
            XCTAssertTrue(clock.calls.isEmpty)
            XCTAssertTrue(loop.playing)
            XCTAssertFalse(loop.recording)
            clock.now += 1.5
            loop.record(note(1, .off))
            XCTAssertEqual(clock.calls, [[true, false]])
            XCTAssertNotNil(loop.sounding[-1])
            loop.toggleRecord()
            clock.now += 2
            loop.record(note(2, .on, arp: true))
            XCTAssertTrue(loop.recording)
            clock.now += 2
            loop.toggleRecord() // The punch button reaches the wrap before its timer.
            XCTAssertEqual(loop.count, 2)
            XCTAssertFalse(loop.recording || loop.armed)
            XCTAssertEqual(clock.calls, [[true, false], [false, true]])
        }
    }

    @MainActor func testPlaybackArmCancellationAndOrdinaryNotesNeverHandOffGenerators() throws {
        try withLoop { loop, clock in
            loop.toggleRecord()
            loop.record(note(1, .on, duet: .reply))
            XCTAssertTrue(loop.armed)
            loop.toggleRecord()
            loop.load([[note(2, .on, arp: true)]], persist: false)
            loop.play()
            loop.toggleRecord()
            loop.record(note(3, .on, duet: .bass))
            clock.now += 2
            loop.record(note(4, .on))
            loop.record(note(4, .move, duet: .bed))
            loop.record(note(4, .off, arp: true))
            clock.now += 2
            loop.record(note(4, .off))
            XCTAssertEqual(loop.count, 2)
            XCTAssertTrue(clock.calls.isEmpty)
        }
    }

    @MainActor func testInterruptedEarlyPunchOutCannotFireDuringFuturePlayback() throws {
        enum Interrupt: CaseIterable { case stop, pause, undo, load }
        for action in Interrupt.allCases {
            try withLoop { loop, clock in
                loop.toggleRecord()
                loop.record(note(1, .on, arp: true))
                clock.now += 0.25
                loop.toggleRecord()
                switch action {
                case .stop: loop.stop()
                case .pause: loop.pause()
                case .undo:
                    loop.undo()
                    loop.redo()
                case .load: loop.load(loop.snapshot(), persist: false)
                }
                loop.play()
                loop.toggleRecord()
                clock.now += 2
                loop.record(note(1, .off))
                XCTAssertTrue(loop.recording)
                XCTAssertTrue(clock.calls.isEmpty, "\(action)")
            }
        }
    }

    @MainActor func testExternalCorrectionsKeepHandoffButSeekStartsFresh() throws {
        try withLoop { loop, clock in
            loop.followsClock = true
            loop.toggleRecord()
            loop.follow(ClockBeat(position: 0, time: clock.now, bpm: 120, seek: true))
            loop.record(note(1, .on, duet: .bed))
            clock.now += 0.253
            loop.follow(ClockBeat(position: 0.5, time: clock.now, bpm: 120, seek: false))
            clock.now += 1.8
            loop.record(note(1, .off))
            XCTAssertEqual(clock.calls, [[true, false]])
            loop.toggleRecord()
            clock.now += 2
            loop.record(note(2, .on, arp: true))
            XCTAssertTrue(loop.recording)
            loop.follow(ClockBeat(position: 0, time: clock.now, bpm: 120, seek: true))
            XCTAssertTrue(loop.recording)
            clock.now += 2
            loop.record(note(2, .off))
            XCTAssertFalse(loop.recording)
            XCTAssertEqual(clock.calls, [[true, false]])
        }
    }
}
