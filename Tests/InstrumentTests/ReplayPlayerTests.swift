import XCTest

@testable import Instrument

/// The looper reports what it captured. The live pipeline alone can tell
/// whether the musician has returned to the keys or the glass since then.
final class ReplayPlayerTests: XCTestCase {
    private let finger = PadFinger(id: 58, x: 0.6, y: 0.73, pressure: 0.78)
    private func instrument() throws -> Studio {
        let studio = Studio(discoveryDefaults: try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString)))
        studio.loop.onSave = {}
        studio.loop.bpm = 60
        studio.flow = FlowSettings(enabled: true, voice: .drums, latch: true)
        studio.arp = ArpSettings(enabled: true, source: .touch, rate: .quarter, hold: true, gate: 1, swing: 0)
        studio.loop.play()
        return studio
    }

    @MainActor func testOnlyARecordedHandsFreePartYieldsAtTheFirstBar() throws {
        for recorded in [(true, false), (false, true), (true, true)] {
            let s = try instrument()
            defer { s.panic() }
            s.touches([finger])
            s.touches([])
            let gate = try XCTUnwrap(s.arpVoice)
            XCTAssertTrue(s.flowTrace.meter.running)
            s.loop.onFirstReplay(recorded.0, recorded.1)
            // Flush the gesture queue without changing either routing mode.
            s.touches([])
            XCTAssertEqual(s.arpVoice?.id, recorded.1 ? nil : gate.id)
            XCTAssertEqual(s.flowTrace.meter.running, !recorded.0)
            XCTAssertTrue(s.arp.hold)
            XCTAssertTrue(s.flow.latch)
            s.touches([finger])
            XCTAssertNotNil(s.arpVoice)
            XCTAssertTrue(s.flowTrace.meter.running)
        }
    }

    @MainActor func testCurrentTouchWinsAndAnIndependentChordKeepsDuetOnly() throws {
        let s = try instrument()
        defer { s.panic() }
        s.touches([finger])
        let gate = try XCTUnwrap(s.arpVoice)
        s.loop.onFirstReplay(true, true)
        s.touches([finger])
        XCTAssertEqual(s.arpVoice?.id, gate.id)
        XCTAssertTrue(s.flowTrace.meter.running)
        let key = PlayingKeys.chords[1]
        s.playKey(key, down: true)
        s.touches([])
        s.loop.onFirstReplay(true, true)
        s.touches([])
        XCTAssertNil(s.arpVoice)
        XCTAssertTrue(s.flowTrace.meter.running)
        XCTAssertFalse(s.flowTrace.meter.latchedChord.isEmpty)
        s.playKey(key, down: false)
    }
}
