import XCTest

@testable import Instrument

final class LiveTempoTests: XCTestCase {
    private let map = Keymap()
    private let dial = FlowTransport(bpm: 96)

    private func note(_ index: Int, chord: Bool = false) -> Hit {
        Hit(id: index + 1, pitch: Double(map.pitch(index % 7)), velocity: 0.65, pressure: 0.73,
            slide: 0.65, x: 0.5, layers: Scene.silk.layers, source: map, input: chord ? .chords : .keys)
    }

    private func learned() throws -> FlowEngine {
        var duet = FlowEngine()
        var settings = FlowSettings(enabled: true)
        _ = duet.configure(settings, map: map, transport: dial, at: 0)
        for i in 0..<10 {
            _ = duet.listen([note(i)], at: 1 + Double(i) * 0.531)
        }
        let before = duet.meter(at: 5.81)
        XCTAssertNil(before.grid, "Do not modulate the whole instrument on every uncertain tap")
        XCTAssertGreaterThan(before.bpm, 105)
        settings.latch = true
        _ = duet.configure(settings, map: map, transport: dial, at: 5.81)
        _ = duet.listen([], at: 5.90)
        let grid = try XCTUnwrap(duet.latchedBeat)
        XCTAssertEqual(grid.meter(at: 5.81).beat, before.beat, accuracy: 1e-7)
        XCTAssertGreaterThan(abs(grid.bpm - grid.bpm.rounded()), 0.001)
        return duet
    }

    func testStableOriginAcrossHeldNotesAndDialEdit() throws {
        var duet = try learned()
        let grid = try XCTUnwrap(duet.latchedBeat)
        var hand = HandEngine()
        hand.config.settings.lfoSource = .sync
        let touch = PadFinger(id: 1, x: 0.57, y: 0.5, pressure: 0.76)
        for i in 1...120 {
            let time = 6 + Double(i) / 120
            _ = duet.listen([note(i)], at: time)
            XCTAssertEqual(grid, duet.meter(at: time).grid)
            _ = hand.frame([touch], at: time, duet: grid.meter(at: time))
        }
        let wave = try XCTUnwrap(hand.active[1]?.neural?.articulation?.lfo)
        XCTAssertEqual(Double(wave.hz), grid.bpm / 60, accuracy: 1e-6)
        let later = grid.origin + 4_096.25 * 60 / grid.bpm
        XCTAssertEqual(duet.meter(at: later).beat, 4_096.25, accuracy: 1e-7)
        _ = duet.configure(duet.settings, map: map, transport: dial, at: later, setTempo: true)
        let adjusted = try XCTUnwrap(duet.latchedBeat)
        XCTAssertEqual(adjusted.bpm, 96)
        XCTAssertEqual(adjusted.meter(at: later).beat, 4_096.25, accuracy: 1e-7)
        _ = duet.stop()
        XCTAssertNil(duet.latchedBeat)
    }

    @MainActor func testLiveDelayAndSynthFollowLatchButAnExportKeepsTheLoopClock() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        let duet = try learned()
        let meter = duet.meter(at: 7.1)
        s.scene.delayBeats = 0.75
        s.flow = duet.settings
        func deliver() {
            s.player.onFrame?([.init(time: meter.time, events: [], meter: meter)], [:])
        }
        deliver()
        XCTAssertEqual(s.liveBPM, meter.bpm)
        XCTAssertEqual(s.performanceTempo, Int(meter.bpm.rounded()))
        XCTAssertEqual(s.parameters.bpm, Float(meter.bpm))
        XCTAssertEqual(s.parameters.delaySeconds, Float(45 / meter.bpm), accuracy: 0.00001)
        XCTAssertEqual(s.exportParameters.delaySeconds, Float(45.0 / 96))
        XCTAssertEqual(s.exportParameters.bpm, 96)
        XCTAssertEqual(try PerformanceFile(s).bpm, 96)
        s.tempo(96)
        XCTAssertEqual(s.parameters.bpm, 96)
        s.touches([])
        deliver()
        XCTAssertEqual(s.liveBPM, meter.bpm)
        s.loop.toggleRecord()
        XCTAssertEqual(s.loop.bpm, 96)
        s.playKey(PlayingKeys.notes[3], down: true)
        XCTAssertTrue(s.loop.recording)
        XCTAssertEqual(s.loop.bpm, Int(meter.bpm.rounded()))
        XCTAssertEqual(s.liveBPM, meter.bpm.rounded())
        deliver() // A queued meter must never displace a playing loop.
        XCTAssertEqual(s.parameters.bpm, s.exportParameters.bpm)
        s.playKey(PlayingKeys.notes[3], down: false)
        s.loop.stop()
        s.midiClock.onFollow(true)
        deliver()
        XCTAssertEqual(s.liveBPM, Double(s.loop.bpm))
        s.midiClock.onBeat(.init(position: 2, time: ProcessInfo.processInfo.systemUptime, bpm: 24, seek: true))
        XCTAssertEqual(s.parameters.bpm, 24)
        XCTAssertEqual(s.parameters.delaySeconds, 1.5)
        s.midiClock.onStop()
        s.midiClock.onFollow(false)
    }

    @MainActor func testArmedPlayCapturesALatchedChordWithoutNeedingAnotherTouch() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        s.flow = FlowSettings(enabled: true, voice: .ambient, follow: false, latch: true)
        let key = PlayingKeys.chords[2]
        s.playKey(key, down: true)
        s.playKey(key, down: false)
        let chord = s.flowTrace.meter.latchedChord
        XCTAssertFalse(chord.isEmpty)
        XCTAssertNotNil(s.flowTrace.meter.grid)
        s.loop.toggleRecord()
        s.loop.play()
        s.touches([])
        XCTAssertEqual(s.flowTrace.meter.latchedChord, chord)
        XCTAssertNil(s.flowTrace.meter.grid, "During a take the real transport owns the clock")
        let deadline = Date().addingTimeInterval(1)
        while s.flowTrace.meter.sustained.isEmpty && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.005))
        }
        XCTAssertFalse(s.flowTrace.meter.sustained.isEmpty)
        s.loop.stop()
        s.touches([])
        XCTAssertFalse(s.flowTrace.meter.running)
        let track = try XCTUnwrap(s.loop.snapshot().first)
        let attacks = track.filter { $0.kind == .on }
        XCTAssertFalse(attacks.isEmpty)
        XCTAssertTrue(attacks.allSatisfy { $0.hit.flowPart == .bed })
        XCTAssertEqual(Set(attacks.map(\.hit.id)), Set(track.filter { $0.kind == .off }.map(\.hit.id)))
        s.loop.play()
        s.touches([])
        XCTAssertFalse(s.flowTrace.meter.running)
    }

    func testTakingOverReleasesPreRollVoicesAndUsesTheNewOrigin() throws {
        var duet = FlowEngine()
        var id = 200
        let settings = FlowSettings(enabled: true, voice: .drums, fill: 1, latch: true)
        _ = duet.configure(settings, map: map, transport: dial, at: 0)
        _ = duet.listen([note(3)], at: 2)
        _ = duet.listen([], at: 2.001)
        let old = duet.advance(at: 2.004, serial: &id)
        XCTAssertFalse(old.isEmpty)
        let clock = FlowTransport(bpm: 104, anchor: 2.05)
        let ends = duet.enterTake(clock, at: 2.052)
        XCTAssertTrue(ends.allSatisfy { $0.kind == .off })
        XCTAssertEqual(Set(ends.map(\.hit.id)), Set(old.map(\.hit.id)))
        _ = duet.configure(settings, map: map, transport: clock, at: 2.052)
        let start = duet.advance(at: 2.056, serial: &id)
        XCTAssertTrue(start.contains { $0.kind == .on && $0.hit.flowPart == .rhythm })
        XCTAssertEqual(duet.meter(at: 2.05).beat, 0, accuracy: 0.0001)
        XCTAssertNil(duet.latchedBeat)
        _ = duet.configure(settings, map: map, transport: dial, at: 3)
        XCTAssertFalse(duet.running)
    }
}
