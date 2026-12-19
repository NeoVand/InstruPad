import CoreMIDI
import XCTest
@testable import Instrument

/// In-memory UMPs and a deterministic monotonic clock. No MIDI client, port,
/// physical hardware, live session, or audio device is opened by these tests.
final class MIDIClockTests: XCTestCase {
    func testSystemMessagesRoundTripAcrossPacketsAndIgnoreChannelTraffic() {
        var list = MIDIEventList()
        let expected: [ClockMessage] = [.start, .tick, .stop, .position(259), .resume, .tick]
        let events = withUnsafeMutablePointer(to: &list) { ptr -> [ClockMessage.Event] in
            let first = MIDIEventListInit(ptr, ._1_0)
            let messages = [UInt32(0x20903c7f), 0x10fe0000] + expected.prefix(3).map(\.word)
            let second = MIDIEventListAdd(ptr, MemoryLayout<MIDIEventList>.size, first, 0, messages.count, messages)
            let rest = expected.suffix(3).map(\.word)
            _ = MIDIEventListAdd(ptr, MemoryLayout<MIDIEventList>.size, second, mach_absolute_time(), rest.count, rest)
            return ClockMessage.decode(UnsafePointer(ptr))
        }
        XCTAssertEqual(events.map(\.message), expected)
        for event in events {
            XCTAssertEqual(event.time, ProcessInfo.processInfo.systemUptime, accuracy: 0.15)
        }
    }

    func testSenderHas24PulsesPerQuarterAndNeverRestartsDuringTempoChanges() throws {
        var sender = ClockSender()
        XCTAssertEqual(sender.change(FlowTransport(bpm: 120, anchor: 10), at: 10), [.start, .tick])
        for i in 1..<24 {
            let due = try XCTUnwrap(sender.deadline)
            XCTAssertEqual(due, 10 + Double(i) / 48, accuracy: 1e-8)
            XCTAssertEqual(sender.advance(at: due), [.tick])
        }
        XCTAssertEqual(try XCTUnwrap(sender.deadline), 10.5, accuracy: 1e-8)
        XCTAssertEqual(sender.change(FlowTransport(bpm: 60, anchor: 9.5), at: 10.5), [.tick])
        XCTAssertEqual(try XCTUnwrap(sender.deadline), 10.5 + 1.0 / 24, accuracy: 1e-8)
        XCTAssertEqual(sender.change(FlowTransport(), at: 10.6), [.stop])
        XCTAssertNil(sender.deadline)
        XCTAssertTrue(sender.change(FlowTransport(), at: 11).isEmpty)
    }

    func testSenderJoinsAnExistingLoopAndSkipsStaleDeadlines() throws {
        var sender = ClockSender()
        XCTAssertEqual(sender.change(FlowTransport(bpm: 120, anchor: 10), at: 10.32), [.position(3), .resume])
        XCTAssertEqual(try XCTUnwrap(sender.deadline), 10.375, accuracy: 1e-8)
        XCTAssertEqual(sender.advance(at: 10.375), [.tick])
        XCTAssertEqual(sender.advance(at: 11.32), [.stop, .position(11), .resume])
        XCTAssertEqual(try XCTUnwrap(sender.deadline), 11.375, accuracy: 1e-8)
    }

    func testIdleClocksNeverPlayAndStartUsesTheNextTick() throws {
        var receiver = ClockFollower()
        let interval = 60.0 / (123 * 24)
        for i in 0..<48 {
            XCTAssertNil(receiver.accept(.tick, at: 10 + Double(i) * interval, fallback: 96))
        }
        XCTAssertFalse(receiver.playing)
        let t = 10 + 48 * interval
        XCTAssertNil(receiver.accept(.start, at: t - 0.001, fallback: 96))
        guard case .beat(let first) = receiver.accept(.tick, at: t, fallback: 96) else {
            return XCTFail("Missing first beat")
        }
        XCTAssertEqual(first.position, 0)
        XCTAssertEqual(first.bpm, 123, accuracy: 1e-7)
        XCTAssertTrue(first.seek)
        for i in 1..<24 { _ = receiver.accept(.tick, at: t + Double(i) * interval, fallback: 96) }
        XCTAssertEqual(receiver.accept(.stop, at: t + 23.4 * interval, fallback: 96), .stop)
        XCTAssertNil(receiver.accept(.tick, at: t + 24 * interval, fallback: 96))
        XCTAssertNil(receiver.accept(.resume, at: t + 24.8 * interval, fallback: 96))
        guard case .beat(let continued) = receiver.accept(.tick, at: t + 25 * interval, fallback: 96) else {
            return XCTFail("Continue failed")
        }
        XCTAssertEqual(continued.position, 1)
        XCTAssertTrue(continued.seek)
    }

    func testPositionAndClockLossRequireExplicitRestart() {
        var receiver = ClockFollower()
        _ = receiver.accept(.position(23), at: 1, fallback: 96)
        _ = receiver.accept(.resume, at: 1.01, fallback: 96)
        XCTAssertEqual(receiver.accept(.tick, at: 1.02, fallback: 96),
                       .beat(ClockBeat(position: 5.75, time: 1.02, bpm: 96, seek: true)))
        XCTAssertNil(receiver.expire(at: 1.25))
        XCTAssertEqual(receiver.expire(at: 1.56), .lost)
        XCTAssertNil(receiver.expire(at: 1.7))
        XCTAssertNil(receiver.accept(.tick, at: 1.8, fallback: 96))
        XCTAssertFalse(receiver.playing)
        _ = receiver.accept(.start, at: 1.81, fallback: 96)
        guard case .beat(let next) = receiver.accept(.tick, at: 1.82, fallback: 96) else {
            return XCTFail("Start failed")
        }
        XCTAssertEqual(next.position, 0)
    }

    func testFollowingArmsUntilRemoteDownbeatWithOrWithoutExistingTakes() {
        for overdub in [false, true] {
            let s = Studio()
            s.loop.onSave = {}
            defer { s.panic() }
            let key = PlayingKeys.notes[0]
            if overdub {
                s.loop.toggleRecord()
                s.playKey(key, down: true)
                s.playKey(key, down: false)
                s.loop.stop()
            }
            let takeCount = overdub ? 1 : 0
            s.midiClock.onFollow(true)
            s.loop.toggleRecord()
            s.playKey(key, down: true)
            s.playKey(key, down: false)
            s.loop.play()
            XCTAssertTrue(s.loop.armed)
            XCTAssertFalse(s.loop.playing)
            XCTAssertFalse(s.loop.recording)
            XCTAssertEqual(s.loop.count, takeCount)
            let beat = ClockBeat(position: 0, time: ProcessInfo.processInfo.systemUptime, bpm: 120, seek: true)
            s.midiClock.onBeat(beat)
            XCTAssertTrue(s.loop.playing)
            XCTAssertTrue(s.loop.recording)
            XCTAssertFalse(s.loop.armed)
            s.playKey(key, down: true)
            s.playKey(key, down: false)
            s.midiClock.onStop()
            XCTAssertEqual(s.loop.count, takeCount + 1)
            XCTAssertEqual(s.loop.snapshot().last?.map(\.kind), [.on, .off])
            s.midiClock.onFollow(false)
            s.loop.play()
            XCTAssertTrue(s.loop.playing)
        }
    }

    func testJitterAndTempoChangeDoNotSeek() {
        var receiver = ClockFollower()
        _ = receiver.accept(.start, at: 0, fallback: 96)
        var last = ClockBeat(position: 0, time: 0, bpm: 0, seek: false)
        for pulse in 0...96 {
            let time = pulse < 48 ? Double(pulse) / 48 : 1 + Double(pulse - 48) / 36
            let jitter = pulse.isMultiple(of: 2) ? 0.0003 : -0.0003
            if case .beat(let beat) = receiver.accept(.tick, at: time + jitter, fallback: 96) {
                XCTAssertEqual(beat.seek, pulse == 0)
                if pulse == 48 { XCTAssertEqual(beat.bpm, 120, accuracy: 0.1) }
                last = beat
            }
        }
        XCTAssertEqual(last.bpm, 90, accuracy: 0.1)
        XCTAssertEqual(last.position, 4)
    }

    func testRepositionChasesOnlySustainedNotesAndLeavesLiveMelodyAlone() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        XCTAssertEqual(s.midiClock.route, .off)
        func note(_ id: Int, beat: Double, kind: BeatEvent.Kind, pressure: Double = 0.45) -> BeatEvent {
            let hit = Hit(id: id, pitch: 50, velocity: 0.7, pressure: pressure, slide: 0.4,
                          x: 0.3, layers: s.scene.layers, source: s.keymap, input: .keys)
            return BeatEvent(beat: beat, kind: kind, hit: hit)
        }
        s.loop.load([[note(1, beat: 0, kind: .on), note(1, beat: 0.3, kind: .off),
                      note(2, beat: 0.5, kind: .on), note(2, beat: 1, kind: .move, pressure: 0.76),
                      note(2, beat: 2, kind: .off), note(3, beat: 3, kind: .on), note(3, beat: 4, kind: .off)]],
                    persist: false)
        let position = Double(s.loop.beats) * 5 + 1.25
        let start = ProcessInfo.processInfo.systemUptime
        s.midiClock.onBeat(ClockBeat(position: position, time: start, bpm: 124, seek: true))
        XCTAssertTrue(s.loop.playing)
        XCTAssertEqual(s.loop.bpm, 124)
        XCTAssertEqual(Set(s.loop.sounding.keys), [-2])
        XCTAssertEqual(s.loop.sounding[-2]?.pressure, 0.76)
        XCTAssertEqual(s.loop.position, 1.25, accuracy: 0.08)
        s.midiClock.onBeat(ClockBeat(position: position, time: start + 0.002, bpm: 124, seek: false))
        XCTAssertEqual(Set(s.loop.sounding.keys), [-2])
        s.playKey(PlayingKeys.notes[0], down: true)
        s.midiClock.onStop()
        XCTAssertFalse(s.loop.playing)
        XCTAssertTrue(s.loop.sounding.isEmpty)
        XCTAssertEqual(s.hits.count, 1)
        XCTAssertEqual(s.loop.count, 1)
    }
}
