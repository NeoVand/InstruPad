import Foundation
import Resonator
import XCTest

@testable import Instrument

/// Advance the clock between transport callbacks, without running a timer,
/// connecting a device or opening the user's saved performance.
@MainActor final class DuetAppendTests: XCTestCase {
    private final class Clock { var now = 100.0 }

    private func withLoop(_ body: (Looper, Clock, OpaquePointer) throws -> Void) throws {
        let ptr = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(ptr) }
        let clock = Clock()
        let loop = Looper(ptr: ptr, uptime: { clock.now })
        defer { loop.stop() }
        loop.bpm = 120
        loop.bars = 1
        try body(loop, clock, ptr)
    }

    private func line(_ id: Int, part: FlowPart? = nil, start: Double = 0, end: Double = 3) -> [BeatEvent] {
        var hit = Hit(id: id, pitch: part == nil ? 62 : 50, velocity: 0.73, pressure: 0.3, slide: 0.43,
                      x: 0.5, layers: [Layer(2, 0.6)], source: Keymap(), input: .keys,
                      phrase: Phrasing(link: 0), flowPart: part, flowMix: part == nil ? nil : 0.6)
        let on = BeatEvent(beat: start, kind: .on, hit: hit)
        hit.pressure = 0.87
        return [on, BeatEvent(beat: start + (end - start) / 3, kind: .move, hit: hit),
                BeatEvent(beat: end, kind: .off, hit: hit)]
    }

    func testRejectsStaleOrInvalidDraftsWithoutDisturbingHistoryOrCallingSaveHooks() throws {
        try withLoop { loop, _, _ in
            let partner = line(2, part: .bass)
            XCTAssertFalse(loop.appendDuet(partner, revision: loop.revision))
            loop.load([partner], persist: false)
            XCTAssertFalse(loop.appendDuet(partner, revision: loop.revision), "Duet cannot accompany itself")
            loop.load([line(1), line(2)], persist: false)
            let stale = loop.revision
            loop.undo()
            let rev = loop.revision
            var saves = 0
            loop.onWillReplace = { saves += 1 }
            loop.onSave = { saves += 1 }
            XCTAssertFalse(loop.appendDuet(partner, revision: stale))
            var mixed = partner, silent = partner, unsafe = partner
            mixed[1].hit.flowPart = nil
            unsafe[0].hit.id = Int.max
            for i in silent.indices { silent[i].hit.layers[0].gain = 0 }
            for bad in [[], line(3), mixed, silent, unsafe, Array(partner.dropLast()),
                        line(4, part: .line, end: 4.1), line(5, part: .line, start: 4, end: 4)] {
                XCTAssertFalse(loop.appendDuet(bad, revision: rev))
            }
            loop.play()
            loop.toggleRecord()
            XCTAssertTrue(loop.armed)
            XCTAssertFalse(loop.appendDuet(partner, revision: rev))
            loop.stop()
            loop.toggleRecord()
            XCTAssertTrue(loop.recording)
            XCTAssertFalse(loop.appendDuet(partner, revision: rev))
            loop.stop()
            XCTAssertEqual(saves, 0)
            XCTAssertEqual(loop.revision, rev)
            XCTAssertTrue(loop.canRedo)
            XCTAssertEqual(loop.count, 1)
        }
    }

    func testCommittedTakeInheritsSoloOnlyAndCanBeUndoneAndRestored() throws {
        try withLoop { loop, _, _ in
            loop.load([line(1), line(2), line(3)], persist: false)
            loop.undo()
            loop.setTakeScene(.silk, at: 0)
            var strip = loop.instruments[0].mix
            strip.level = 0.31
            strip.solo = true
            loop.setTakeMix(strip, at: 0)
            let existing = loop.instruments
            let rev = loop.revision
            var before = [Int](), after = [Int]()
            loop.onWillReplace = { [weak loop] in before.append(loop?.count ?? -1) }
            loop.onSave = { [weak loop] in after.append(loop?.count ?? -1) }
            var partner = line(1, part: .bed)
            partner[0].partner = .ambient
            XCTAssertTrue(loop.appendDuet(partner, revision: rev))
            XCTAssertFalse(loop.appendDuet(partner, revision: rev))
            XCTAssertFalse(loop.canRedo)
            XCTAssertFalse(loop.playing)
            XCTAssertTrue(loop.sounding.isEmpty)
            XCTAssertEqual(loop.revision, rev + 1)
            XCTAssertEqual(Array(loop.instruments.prefix(2)), existing)
            var expected = PlaybackSound()
            expected.mix.solo = true
            XCTAssertEqual(loop.instruments.last, expected)
            XCTAssertEqual(loop.playerTakes, [0, 1])
            XCTAssertEqual(loop.score.filter { $0.kind == .on }.map(\.hit.pitch), [62, 50])
            XCTAssertEqual(loop.snapshot().last?.first?.hit.id, 1)
            XCTAssertEqual(loop.snapshot().last?.first?.partner, .ambient)
            try PerformanceFile.validateTakes(loop.snapshot(), bars: 1)
            loop.undo()
            XCTAssertEqual(loop.instruments, existing)
            loop.redo()
            XCTAssertEqual(loop.instruments, existing + [expected])
            XCTAssertEqual(loop.snapshot().last?.first?.partner, .ambient)
            XCTAssertEqual(before, [2, 3, 2])
            XCTAssertEqual(after, [3, 2, 3])
        }
    }

    func testChaseOnlyTheNewPartPreservingCollidingHandsAndContinuousPressure() throws {
        try withLoop { loop, clock, _ in
            loop.load([line(1), line(1)], persist: false)
            loop.play()
            let transport = loop.transport
            let ids = Set(loop.sounding.keys)
            var changes = 0
            loop.onTransport = { _ in changes += 1 }
            clock.now += 0.75
            let partner = (line(1, part: .bass) + line(2, part: .reply, end: 1.5)
                           + line(3, part: .line, start: 2, end: 3)).sorted { $0.beat < $1.beat }
            XCTAssertTrue(loop.appendDuet(partner, revision: loop.revision))
            XCTAssertEqual(loop.position, 1.5)
            XCTAssertEqual(loop.transport, transport)
            XCTAssertEqual(changes, 0)
            XCTAssertEqual(Set(loop.sounding.values.filter { $0.flowPart == nil }.map(\.id)), ids)
            XCTAssertEqual(Set(loop.sounding.values.compactMap { $0.phrase?.hand }), [1, 2, 3])
            XCTAssertEqual(loop.sounding.values.compactMap(\.flowPart), [.bass])
            XCTAssertTrue(loop.sounding.values.allSatisfy { $0.pressure == 0.87 })
            clock.now += 0.75
            XCTAssertTrue(loop.appendDuet(line(4, part: .reply, start: 3, end: 4), revision: loop.revision))
            XCTAssertEqual(Set(loop.sounding.keys), [-4], "Ended players must not be resurrected by a rebuild")
            XCTAssertEqual(loop.position, 3)
            XCTAssertEqual(changes, 0)
        }
    }

    func testPausedInsertionAndSilentSourceWaitForResumeAndUnmute() throws {
        try withLoop { loop, clock, _ in
            loop.load([line(7)], persist: false)
            var mute = TakeMix()
            mute.muted = true
            loop.setTakeMix(mute, at: 0)
            loop.play()
            clock.now += 0.625
            loop.pause()
            clock.now += 20
            XCTAssertTrue(loop.appendDuet(line(8, part: .bed), revision: loop.revision))
            XCTAssertTrue(loop.paused)
            XCTAssertEqual(loop.position, 1.25)
            XCTAssertTrue(loop.sounding.isEmpty)
            loop.play()
            XCTAssertEqual(Set(loop.sounding.keys), [-8])
            XCTAssertEqual(loop.sounding[-8]?.pressure, 0.87)
            loop.setTakeMix(TakeMix(), at: 0)
            XCTAssertEqual(loop.sounding[-7]?.pressure, 0.87)
        }
    }

    func testStillHeldLiveHandCanOpenAnOverdubAfterAddingThePartner() throws {
        try withLoop { loop, clock, _ in
            loop.load([line(1)], persist: false)
            loop.play()
            let live = line(9)
            loop.record(live[0])
            clock.now += 0.5
            loop.record(live[1])
            XCTAssertTrue(loop.appendDuet(line(9, part: .reply), revision: loop.revision))
            loop.toggleRecord()
            clock.now += 1.75
            loop.record(live[2])
            XCTAssertTrue(loop.recording)
            XCTAssertEqual(Set(loop.sounding.keys), [-1, -9])
            loop.toggleRecord()
            let overdub = try XCTUnwrap(loop.snapshot().last)
            XCTAssertEqual(loop.count, 3)
            XCTAssertEqual(overdub.map(\.kind), [.on, .off])
            XCTAssertEqual(overdub.map(\.beat), [0, 0.5])
            XCTAssertEqual(overdub.first?.hit.pressure, 0.87)
            XCTAssertTrue(overdub.allSatisfy { $0.hit.id == 9 && $0.hit.flowPart == nil })
            try PerformanceFile.validateTakes(loop.snapshot(), bars: 1)
        }
    }

    func testExternalClockWrapAndSeekKeepTheSameTransport() throws {
        try withLoop { loop, clock, _ in
            loop.load([line(4)], persist: false)
            loop.followsClock = true
            loop.follow(ClockBeat(position: 67.75, time: clock.now, bpm: 120, seek: true))
            XCTAssertTrue(loop.sounding.isEmpty)
            let transport = loop.transport
            clock.now += 0.125
            XCTAssertTrue(loop.appendDuet(line(5, part: .rhythm, end: 1), revision: loop.revision))
            XCTAssertEqual(loop.transport, transport)
            XCTAssertEqual(loop.position, 0)
            XCTAssertEqual(Set(loop.sounding.keys), [-4, -5])
            loop.follow(ClockBeat(position: 69.5, time: clock.now, bpm: 96, seek: true))
            XCTAssertEqual(Set(loop.sounding.keys), [-4])
            XCTAssertEqual(loop.sounding[-4]?.pressure, 0.87)
            XCTAssertTrue(loop.followsClock)
        }
    }

    func testInsertingAnAlreadyReleasedPartnerLeavesAudioSampleIdentical() throws {
        func render(_ ptr: OpaquePointer) -> [Float] {
            var left = [Float](repeating: 0, count: 4096)
            var right = left
            rsRender(ptr, &left, &right, 4096)
            return left + right
        }
        var reference = [Float]()
        for insert in [false, true] {
            try withLoop { loop, clock, ptr in
                loop.load([line(9)], persist: false)
                loop.play()
                _ = render(ptr)
                clock.now += 0.25
                if insert {
                    XCTAssertTrue(loop.appendDuet(line(8, part: .rhythm, end: 0.25), revision: loop.revision))
                }
                let samples = render(ptr)
                XCTAssertGreaterThan(samples.map { abs($0) }.max() ?? 0, 0.001)
                if !insert { reference = samples }
                else { XCTAssertTrue(samples.elementsEqual(reference), "A past attack or restarted lead changes the audio") }
            }
        }
    }
}
