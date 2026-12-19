import XCTest

@testable import Instrument

/// Exercise the real Studio and gesture queue through the clock callbacks.
/// No MIDI ports, audio device, saved loop or physical trackpad are used.
final class MIDISeekTests: XCTestCase {
    private let finger = PadFinger(id: 31, x: 0.49, y: 0.55, pressure: 0.84)
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    private func instrument(source: ArpSource = .touch) throws -> Studio {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
        let studio = Studio(discoveryDefaults: defaults)
        studio.loop.onSave = {}
        studio.arp = ArpSettings(enabled: true, source: source, rate: .quarter, hold: true, gate: 1, swing: 0)
        studio.flow = FlowSettings(enabled: true, voice: .ambient, latch: true)
        return studio
    }

    private func seek(_ studio: Studio, to beat: Double) {
        // A slow clock leaves a generous margin to inspect a single gate.
        studio.midiClock.onBeat(ClockBeat(position: beat, time: now, bpm: 24, seek: true))
    }

    private func waitForBed(_ studio: Studio) {
        let limit = now + 1
        while studio.flowTrace.meter.sustained.isEmpty && now < limit {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.005))
        }
        XCTAssertFalse(studio.flowTrace.meter.sustained.isEmpty)
    }

    @MainActor func testBackwardSeekReleasesAndReanchorsBothPlayersWhileF8KeepsGatesOpen() throws {
        let s = try instrument()
        defer { s.panic() }
        var output = [BeatEvent]()
        let mirror = s.player.onFrame
        s.player.onFrame = { changes, contacts in
            for change in changes where !change.contactsOnly { output += change.events }
            mirror?(changes, contacts)
        }
        s.midiClock.onFollow(true)
        let key = PlayingKeys.notes[1]
        s.playKey(key, down: true)
        let directID = try XCTUnwrap(s.hits[.key(key, 0)]?.id)
        s.touches([finger])
        s.loop.toggleRecord()
        seek(s, to: 68)
        waitForBed(s)
        let arpID = try XCTUnwrap(s.arpVoice?.id)
        let bedIDs = Set(output.filter { $0.hit.flowPart == .bed && $0.kind == .on }.map(\.hit.id))
        XCTAssertFalse(bedIDs.isEmpty)
        XCTAssertGreaterThanOrEqual(s.flowTrace.meter.beat, 68)
        output.removeAll()

        // A 3 ms phase correction exceeds Looper's jitter threshold. It
        // must reach the engines but must not start a new musical phrase.
        let anchor = try XCTUnwrap(s.loop.transport.anchor)
        let stamp = now
        s.midiClock.onBeat(ClockBeat(position: (stamp - anchor + 0.003) / 2.5,
                                    time: stamp, bpm: 24, seek: false))
        s.touches([finger])
        XCTAssertEqual(s.arpVoice?.id, arpID)
        XCTAssertFalse(output.contains { $0.kind == .on || $0.kind == .off })

        seek(s, to: 0)
        s.touches([finger])
        let restarted = try XCTUnwrap(s.arpVoice?.id)
        XCTAssertNotEqual(restarted, arpID)
        XCTAssertEqual(s.arpStep, 0)
        XCTAssertLessThan(s.flowTrace.meter.beat, 1)
        waitForBed(s)
        let released = output.filter { $0.kind == .off }.map(\.hit.id)
        XCTAssertEqual(Set(released), bedIDs.union([arpID]))
        XCTAssertEqual(released.count, bedIDs.count + 1)
        XCTAssertTrue(output.contains { $0.hit.flowPart == .bed && $0.kind == .on })
        XCTAssertFalse(output.contains { $0.hit.id == directID })
        XCTAssertEqual(s.hits[.key(key, 0)]?.id, directID)
        XCTAssertEqual(s.loop.count, 1)
        let first = try XCTUnwrap(s.loop.snapshot().first)
        XCTAssertEqual(Set(first.filter { $0.kind == .off }.map(\.hit.id)), bedIDs.union([arpID]))

        // Start at the same position is still an explicit seek.
        seek(s, to: 0)
        s.touches([finger])
        XCTAssertNotEqual(try XCTUnwrap(s.arpVoice?.id), restarted)
    }

    @MainActor func testWaitingForStartSurvivesContactFramesEditsAndBothStopPaths() throws {
        let s = try instrument()
        defer { s.panic() }
        s.midiClock.onFollow(true)
        s.touches([finger])
        XCTAssertNil(s.arpVoice)
        XCTAssertFalse(s.flowTrace.meter.running)
        for remote in [true, false] {
            seek(s, to: 4)
            s.touches([finger])
            XCTAssertNotNil(s.arpVoice)
            XCTAssertTrue(s.flowTrace.meter.running)
            if remote {
                s.midiClock.onStop() // MIDI Stop and clock timeout share this callback
            } else {
                s.loop.stop()
            }
            s.touches([finger])
            XCTAssertFalse(s.loop.playing)
            XCTAssertNil(s.arpVoice)
            XCTAssertFalse(s.flowTrace.meter.running)
            s.arp.octaves = remote ? 1 : 2
            s.flow.fill = remote ? 0.8 : 0.4
            let key = PlayingKeys.notes[0]
            s.playKey(key, down: true)
            XCTAssertNotNil(s.hits[.key(key, 0)])
            s.playKey(key, down: false)
            s.touches([finger])
            XCTAssertNil(s.arpStep)
            XCTAssertTrue(s.arpScore.isEmpty)
            XCTAssertFalse(s.flowTrace.meter.running)
        }
        s.midiClock.onFollow(false)
        s.touches([finger])
        XCTAssertNotNil(s.arpVoice)
        XCTAssertTrue(s.flowTrace.meter.running)
    }

    @MainActor func testEnteringFollowWithLiveChordPreservesDirectPadAndDropsStaleLatchOnSeek() throws {
        let s = try instrument(source: .chords)
        defer { s.panic() }
        s.loop.play()
        s.touches([finger])
        let directID = try XCTUnwrap(s.hits[.finger(finger.id)]?.id)
        let key = PlayingKeys.chords[0]
        s.playKey(key, down: true)
        XCTAssertNotNil(s.arpVoice)
        s.midiClock.onFollow(true)
        s.touches([finger])
        XCTAssertNil(s.arpVoice)
        XCTAssertFalse(s.flowTrace.meter.running)
        XCTAssertEqual(s.hits[.finger(finger.id)]?.id, directID)
        seek(s, to: 72)
        s.touches([finger])
        XCTAssertEqual(s.hits[.finger(finger.id)]?.id, directID)
        s.playKey(key, down: false)
        s.touches([])
        XCTAssertNotNil(s.arpVoice)
        XCTAssertTrue(s.flowTrace.meter.running)
        seek(s, to: 0)
        s.touches([])
        XCTAssertNil(s.arpStep)
        XCTAssertNil(s.arpVoice)
        XCTAssertFalse(s.flowTrace.meter.running)
    }
}
