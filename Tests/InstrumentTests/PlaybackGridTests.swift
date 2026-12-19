import AVFoundation
import Resonator
import XCTest

@testable import Instrument

/// Probe the actual render queue with an audible, dotted-quarter pan ramp.
/// Four beats is deliberately not a whole number of modulation cycles.
final class PlaybackGridTests: XCTestCase {
    private final class Clock { var now = 100.0 }

    private func note(_ kind: BeatEvent.Kind = .on, at beat: Double = 0) -> BeatEvent {
        var layer = Layer(SynthEngine.simple.rawValue, 0.75)
        layer.design = SynthDesign(name: "Ramp", wave: .ramp, target: .pan, depth: 1, rate: .dotted, clock: .grid)
        let hit = Hit(id: 7, pitch: 62, velocity: 0.8, pressure: 0.7, slide: 0.5, x: 0.5,
                      layers: [layer], source: Keymap(), input: .pad)
        return BeatEvent(beat: beat, kind: kind, hit: hit)
    }

    private func withLoop(_ body: (Looper, Clock, OpaquePointer) throws -> Void) throws {
        let ptr = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(ptr) }
        let clock = Clock()
        let loop = Looper(ptr: ptr, uptime: { clock.now })
        defer { loop.stop() }
        loop.bars = 1
        loop.bpm = 120
        loop.onTransport = { transport in
            var controls = rsDefaults()
            controls.bpm = Float(transport.bpm)
            rsSet(ptr, controls)
            // Simulate a final queued command from a free-running player.
            // Transport must establish its own phase after this handoff.
            rsGrid(ptr, 0.8125)
        }
        try body(loop, clock, ptr)
    }

    @discardableResult private func render(_ ptr: OpaquePointer, count: Int = 4096) -> [Float] {
        var left = [Float](repeating: 0, count: count)
        var right = left
        rsRender(ptr, &left, &right, Int32(count))
        return left
    }

    private func check(_ ptr: OpaquePointer, beat: Double, bpm: Int = 120, replay: Bool = false,
                       file: StaticString = #filePath, line: UInt = #line) throws {
        let reference = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(reference) }
        var controls = rsDefaults()
        controls.bpm = Float(bpm)
        rsSet(reference, controls)
        rsGrid(reference, beat)
        var attack = note()
        attack.hit.id = -7
        Instrument.perform(attack, on: reference)
        if !replay { Instrument.perform(attack, on: ptr) }
        let expected = render(reference)
        let actual = render(ptr)
        XCTAssertGreaterThan(rsPeak(reference), 0.001, file: file, line: line)
        let error = zip(actual, expected).map { abs($0 - $1) }.max() ?? .infinity
        XCTAssertLessThan(error, 0.00001, "Grid at beat \(beat)", file: file, line: line)
    }

    @MainActor func testFirstTakeDeclaresArmTransitionsAndStartsAtBeatZero() throws {
        try withLoop { loop, _, ptr in
            var actions = [Bool]()
            loop.onArm = { actions.append($0) }
            loop.startTempo = { 112 }
            loop.toggleRecord()
            loop.toggleRecord()
            loop.stop()
            loop.toggleRecord()
            loop.record(note())
            XCTAssertEqual(actions, [true, false, true, false])
            try check(ptr, beat: 0, bpm: 112)
        }
    }

    @MainActor func testContinueAndSeekChaseHeldSoundAtLoopOffset() throws {
        for alreadyPlaying in [false, true] {
            try withLoop { loop, time, ptr in
                loop.load([[note(at: 0.125), note(.off, at: 2)]], persist: false)
                loop.followsClock = true
                if alreadyPlaying {
                    loop.follow(ClockBeat(position: 0, time: time.now, bpm: 120, seek: true))
                }
                loop.follow(ClockBeat(position: 16.25, time: time.now, bpm: 120, seek: true))
                try check(ptr, beat: 0.25, replay: true)
            }
        }
    }

    @MainActor func testPausedCueOwnsThePhaseWhenPlaybackResumes() throws {
        try withLoop { loop, time, ptr in
            loop.load([[note(at: 0.125), note(.off, at: 2)]], persist: false)
            loop.play()
            time.now += 0.25
            loop.pause()
            time.now += 36
            loop.play()
            try check(ptr, beat: 0.5, replay: true)
        }
    }

    @MainActor func testFirstReplayRewindsDottedModulationIncludingLateTimer() throws {
        for lag in [0.0, 0.125] {
            try withLoop { loop, time, ptr in
                loop.toggleRecord()
                loop.record(note())
                time.now += 2 + lag
                rsGrid(ptr, 4 + 2 * lag)
                loop.record(note(.off))
                try check(ptr, beat: 2 * lag, replay: true)
            }
        }
    }

    @MainActor func testManualTempoEditPreservesBeatBetweenTimerCallbacks() throws {
        try withLoop { loop, time, ptr in
            loop.play()
            time.now += 0.25
            loop.bpm = 90
            XCTAssertEqual(loop.position, 0.5)
            try check(ptr, beat: 0.5, bpm: 90)
        }
    }

    @MainActor func testClockCorrectionAccountsForDeliveryTimeAndRejectsJitter() throws {
        try withLoop { loop, time, ptr in
            loop.follow(ClockBeat(position: 0, time: time.now, bpm: 120, seek: true))
            time.now += 2.375
            loop.follow(ClockBeat(position: 4.5, time: time.now - 0.125, bpm: 90, seek: false))
            try check(ptr, beat: 0.6875, bpm: 90)
        }
        try withLoop { loop, time, ptr in
            loop.follow(ClockBeat(position: 0, time: time.now, bpm: 120, seek: true))
            time.now += 0.13
            rsGrid(ptr, 0.25)
            loop.follow(ClockBeat(position: 0.25, time: 100.1255, bpm: 120, seek: false))
            XCTAssertEqual(loop.transport.anchor, 100)
            try check(ptr, beat: 0.25)
        }
    }

    func testWAVSecondPassRewindsPhaseWithoutClearingWarmup() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let start = note(), end = note(.off, at: 1)
        var controls = rsDefaults()
        controls.bpm = 96 // Simulate stale live settings at export.
        try Bounce.write([start, end], beats: 4, bpm: 120, parameters: controls, to: url)
        let file = try AVAudioFile(forReading: url)
        XCTAssertEqual(file.length, 96_000)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096))
        try file.read(into: buffer, frameCount: 4096)
        let channel = try XCTUnwrap(buffer.floatChannelData)[0]
        let actual = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        XCTAssertEqual(actual.count, 4096)

        let reference = Synth(rate: 48_000)
        controls.bpm = 120
        rsSet(reference.ptr, controls)
        Instrument.perform(start, on: reference.ptr)
        render(reference.ptr, count: 24_000)
        Instrument.perform(end, on: reference.ptr)
        render(reference.ptr, count: 72_000)
        rsGrid(reference.ptr, 0)
        Instrument.perform(start, on: reference.ptr)
        let latency = Int(rsLatencyFrames(reference.ptr))
        let expected = render(reference.ptr, count: 4096 + latency)
        let error = zip(actual, expected.dropFirst(latency)).map { abs($0 - $1) }.max() ?? .infinity
        XCTAssertLessThan(error, 0.00001)
    }
}
