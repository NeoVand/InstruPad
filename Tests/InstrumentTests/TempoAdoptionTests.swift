import Resonator
import XCTest

@testable import Instrument

/// No device, MIDI endpoint or saved session. Advance the monotonic clock
/// synchronously, without depending on when a run-loop timer happens to fire.
final class TempoAdoptionTests: XCTestCase {
    private final class Time { var now = 100.0 }

    private func withLoop(_ test: (Looper, Time, OpaquePointer) throws -> Void) throws {
        let synth = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(synth) }
        let time = Time()
        let loop = Looper(ptr: synth, uptime: { time.now })
        defer { loop.stop() }
        loop.bars = 1
        loop.startTempo = {
            XCTFail("Only the first local recording start should ask for tempo")
            return 118
        }
        try test(loop, time, synth)
    }

    private func note(_ kind: BeatEvent.Kind) -> BeatEvent {
        let hit = Hit(id: 7, pitch: 62, velocity: 0.8, pressure: 0.6, slide: 0.5, x: 0.5,
                      layers: Scene.silk.layers, source: Keymap(), input: .pad)
        return BeatEvent(beat: 0, kind: kind, hit: hit)
    }

    @MainActor func testFirstAttackSamplesLatestTempoAndPublishesOneTimestampedMIDIStart() throws {
        try withLoop { loop, time, _ in
            var pulse = 105, reads = 0
            loop.startTempo = { reads += 1; return pulse }
            var snapshots = [FlowTransport]()
            var messages = [ClockMessage]()
            var sender = ClockSender()
            loop.onTransport = { clock in
                snapshots.append(clock)
                messages += sender.change(clock, at: time.now)
            }
            loop.toggleRecord()
            XCTAssertEqual(reads, 0)
            XCTAssertEqual(loop.bpm, 96)
            pulse = 120
            let landing = time.now
            time.now += 0.01 // A sensor frame reached the main thread 10 ms late.
            loop.record(note(.on), at: landing)
            XCTAssertEqual(reads, 1)
            XCTAssertEqual(snapshots, [FlowTransport(bpm: 120, anchor: landing)])
            XCTAssertEqual(loop.position, 0.02, accuracy: 1e-8)
            XCTAssertEqual(messages, [.start, .tick])
            XCTAssertEqual(try XCTUnwrap(sender.deadline), landing + 1.0 / 48, accuracy: 1e-8)
            time.now = landing + 0.5
            pulse = 140
            loop.record(note(.off))
            loop.stop()
            XCTAssertEqual(reads, 1)
            XCTAssertEqual(loop.snapshot().first?.map(\.beat), [0, 1])
            XCTAssertEqual(messages, [.start, .tick, .stop])
            loop.bpm = 80
            XCTAssertEqual(snapshots.last, FlowTransport(bpm: 80), "Subsequent dial edits still publish")
        }
    }

    @MainActor func testArmedPlaySoundsMetronomeAndClosesTheBarOnAdoptedGrid() throws {
        try withLoop { loop, time, synth in
            loop.startTempo = { 120 }
            loop.metronome = true
            loop.toggleRecord()
            loop.play()
            XCTAssertTrue(loop.recording)
            XCTAssertEqual(loop.transport, FlowTransport(bpm: 120, anchor: time.now))
            var left = [Float](repeating: 0, count: 2048)
            var right = left
            rsRender(synth, &left, &right, 2048)
            XCTAssertGreaterThan(rsPeak(synth), 0, "The first click must sound before any notes arrive")
            loop.record(note(.on))
            time.now += 2
            loop.record(note(.off))
            XCTAssertTrue(loop.playing)
            XCTAssertFalse(loop.recording)
            XCTAssertEqual(loop.snapshot().first?.map(\.beat), [0, 4])
            XCTAssertEqual(loop.position, 0)
            XCTAssertNotNil(loop.sounding[-7])
        }
    }

    @MainActor func testReleasingLatchBeforeFirstAttackKeepsDialTempo() throws {
        try withLoop { loop, _, _ in
            var learned: Int? = 118
            loop.startTempo = { learned }
            loop.toggleRecord()
            learned = nil
            loop.record(note(.on))
            XCTAssertTrue(loop.recording)
            XCTAssertEqual(loop.bpm, 96)
        }
    }

    @MainActor func testCancellingArmingPlainPlayResumeAndPunchInLeaveDialAlone() throws {
        try withLoop { loop, time, _ in
            loop.toggleRecord()
            var reply = note(.on)
            reply.hit.flowPart = .reply
            loop.record(reply)
            loop.record(note(.move))
            XCTAssertTrue(loop.armed)
            loop.toggleRecord()
            loop.toggleRecord()
            loop.stop()
            loop.play()
            time.now += 0.625
            loop.pause()
            loop.play()
            XCTAssertEqual(loop.position, 1)
            loop.toggleRecord()
            time.now += 1.875
            loop.record(note(.on))
            XCTAssertTrue(loop.recording)
            XCTAssertEqual(loop.bpm, 96)
        }
    }

    @MainActor func testOverdubsAndUndoneLastTakeKeepProjectTempo() throws {
        try withLoop { loop, _, _ in
            loop.bpm = 87
            loop.load([[note(.on), note(.off)]], persist: false)
            loop.toggleRecord()
            XCTAssertTrue(loop.recording)
            loop.stop()
            loop.undo()
            XCTAssertTrue(loop.canRedo)
            loop.toggleRecord()
            XCTAssertFalse(loop.canRedo)
            loop.record(note(.on))
            XCTAssertTrue(loop.recording)
            XCTAssertEqual(loop.bpm, 87)
        }
    }

    @MainActor func testArmedFollowUsesRemoteTempoAndSongPositionEvenOnSeek() throws {
        try withLoop { loop, time, _ in
            loop.followsClock = true
            loop.toggleRecord()
            loop.record(note(.on))
            loop.play()
            XCTAssertTrue(loop.armed)
            XCTAssertEqual(loop.bpm, 96)
            loop.follow(ClockBeat(position: 8.25, time: time.now, bpm: 120, seek: true))
            XCTAssertTrue(loop.recording)
            XCTAssertEqual(loop.transport, FlowTransport(bpm: 120, anchor: time.now - 4.125))
            loop.follow(ClockBeat(position: 0, time: time.now, bpm: 90, seek: true))
            XCTAssertTrue(loop.recording)
            XCTAssertEqual(loop.transport, FlowTransport(bpm: 90, anchor: time.now))
        }
    }

    @MainActor func testRepeatAndArpeggiatedFirstNotesAlsoAdoptPulse() throws {
        try withLoop { loop, _, _ in
            loop.startTempo = { 118 }
            var repeatMove = note(.move), step = note(.on)
            repeatMove.hit.phrase = Phrasing(link: 0, repeated: true)
            step.hit.arpeggiated = true
            for event in [repeatMove, step] {
                loop.load([], persist: false)
                loop.bpm = 96
                loop.toggleRecord()
                loop.record(event)
                XCTAssertTrue(loop.recording)
                XCTAssertEqual(loop.bpm, 118)
                loop.stop()
                XCTAssertEqual(loop.snapshot().first?.first?.kind, .on)
            }
        }
    }
}
