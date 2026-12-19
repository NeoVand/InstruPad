import AppKit
import XCTest

@testable import Instrument

final class FlowLatchTests: XCTestCase {
    private let map = Keymap()
    private let clock = FlowTransport(bpm: 120)

    private func note(_ pitch: Int, id: Int = 1, input: Routing = .pad, pressure: Double = 0.65) -> Hit {
        Hit(id: id, pitch: Double(pitch), velocity: 0.65, pressure: pressure, slide: 0.55,
            x: 0.44, layers: Scene.silk.layers, source: map, input: input)
    }

    private func chord(_ degree: Int) -> [Hit] {
        map.chord(degree).enumerated().map {
            note($0.element, id: 10 * degree + $0.offset + 3, input: .chords)
        }
    }

    func testOldSessionRestoresMixWithoutLatchAndNewSessionRoundTrips() throws {
        var settings = FlowSettings(enabled: true, style: .sway, voice: .wood, mix: 0.75, tails: false)
        let encoded = try JSONEncoder().encode(settings)
        var data = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        data.removeValue(forKey: "latch")
        let legacy = try JSONSerialization.data(withJSONObject: data)
        XCTAssertEqual(try JSONDecoder().decode(FlowSettings.self, from: legacy), settings)
        settings.latch = true
        XCTAssertEqual(try JSONDecoder().decode(FlowSettings.self, from: JSONEncoder().encode(settings)), settings)
    }

    @MainActor func testVisualPartnerKeysAreUniqueAndAvailable() {
        let symbols = FlowVoice.allCases.map(\.symbol)
        XCTAssertEqual(Set(symbols).count, symbols.count)
        for name in symbols {
            XCTAssertNotNil(NSImage(systemSymbolName: name, accessibilityDescription: nil), name)
        }
    }

    func testOneTapCarriesEveryPartnerAndStyleWithNoSyntheticInputOrHangingNotes() {
        for voice in FlowVoice.allCases {
            for style in FlowStyle.allCases {
                let label = "\(voice) / \(style)"
                var engine = FlowEngine()
                var id = 111
                var settings = FlowSettings(enabled: true, style: style, voice: voice, tails: false, latch: true)
                _ = engine.configure(settings, map: map, transport: clock, at: 0)
                XCTAssertNil(engine.delay(at: 0))
                _ = engine.listen([note(74)], at: 0)
                _ = engine.listen([], at: 0.002)
                var now = 0.002
                var active: Set<Int> = []
                var lastSound = 0.0
                var wakes = 0
                // Use the scheduler's own deadlines. No live frames arrive after lift.
                while let deadline = engine.delay(at: now), now + deadline < 10, wakes < 500 {
                    wakes += 1
                    now += deadline
                    for event in engine.advance(at: now, serial: &id) {
                        let voiceID = event.hit.id
                        switch event.kind {
                        case .on:
                            lastSound = now
                            XCTAssertTrue(active.insert(voiceID).inserted, label)
                        case .move:
                            lastSound = now
                            XCTAssertTrue(active.contains(voiceID), label)
                        case .off: XCTAssertNotNil(active.remove(voiceID), label)
                        }
                    }
                }
                XCTAssertTrue(engine.running, label)
                XCTAssertLessThan(wakes, 500, label)
                XCTAssertGreaterThan(lastSound, 7, label)
                settings.latch = false
                let releases = engine.configure(settings, map: map, transport: clock, at: 10)
                XCTAssertTrue(releases.allSatisfy { $0.kind == .off }, label)
                XCTAssertEqual(Set(releases.map { $0.hit.id }), active, label)
                XCTAssertNil(engine.delay(at: 10), label)
                XCTAssertTrue(engine.advance(at: 11, serial: &id).isEmpty, label)
            }
        }
    }

    func testPassingNotesCannotDislodgeTheChordButNumberKeysCan() {
        var engine = FlowEngine()
        var id = 101
        let settings = FlowSettings(enabled: true, style: .cascade, fill: 0.94, latch: true)
        _ = engine.configure(settings, map: map, transport: clock, at: 0)
        var counts = [0, 0]
        for tick in 0..<1200 {
            let time = Double(tick) / 120
            let half = tick < 600 ? 0 : 1
            let degree = half == 0 ? 0 : 4
            if tick % 600 == 0 {
                _ = engine.listen(chord(degree), at: time)
            } else if tick % 600 == 12 || tick % 47 == 11 {
                _ = engine.listen([], at: time)
            } else if tick % 47 == 0 {
                _ = engine.listen([note(map.pitch(tick % 9), id: tick, pressure: 0.0001)], at: time)
            }
            XCTAssertEqual(engine.meter(at: time).latchedChord, map.chord(degree))
            for event in engine.advance(at: time, serial: &id) where event.kind == .on {
                counts[half] += 1
                let pitch = Int(event.hit.pitch)
                XCTAssertTrue(map.chord(degree).contains { ($0 - pitch) % 12 == 0 })
                XCTAssertGreaterThan(event.hit.layers[0].gain, 0.05)
            }
        }
        XCTAssertTrue(counts.allSatisfy { $0 > 6 })
        _ = engine.stop()
        XCTAssertTrue(engine.meter(at: 10).latchedChord.isEmpty)
        XCTAssertNil(engine.delay(at: 10))
    }

    func testLatchCapturesTheLearnedTempoAndPhaseUntilExplicitTempoEdit() {
        var engine = FlowEngine()
        var settings = FlowSettings(enabled: true)
        let seed = FlowTransport(bpm: 96)
        _ = engine.configure(settings, map: map, transport: seed, at: 0)
        for i in 0...9 { _ = engine.listen([note(66, id: i)], at: Double(i) * 0.5) }
        _ = engine.listen([], at: 4.58)
        let before = engine.meter(at: 4.75)
        XCTAssertEqual(before.bpm, 120, accuracy: 1)
        settings.latch = true
        _ = engine.configure(settings, map: map, transport: seed, at: 4.75)
        for i in 0...10 {
            let time = 5 + Double(i) * 0.625
            _ = engine.listen([note(70, id: i + 10)], at: time)
            _ = engine.listen([], at: time + 0.20)
            XCTAssertEqual(engine.meter(at: time).bpm, before.bpm)
        }
        let position = engine.meter(at: 12).beat
        XCTAssertEqual(position, before.beat + 7.25 * before.bpm / 60, accuracy: 1e-6)
        _ = engine.configure(settings, map: map, transport: .init(bpm: 60), at: 12)
        XCTAssertEqual(engine.meter(at: 13).beat, position + 1, accuracy: 1e-6)
        _ = engine.stop()
    }

    func testChangingPartnerInAGapPreservesTimeAndShowsLongAmbientNotes() {
        var engine = FlowEngine()
        var settings = FlowSettings(enabled: true, voice: .drums, latch: true)
        var id = 101
        _ = engine.configure(settings, map: map, transport: clock, at: 0)
        _ = engine.listen(chord(3), at: 0)
        let drums = engine.advance(at: 0.004, serial: &id)
        XCTAssertFalse(drums.isEmpty)
        _ = engine.listen([], at: 0.05)
        settings.voice = .ambient
        let releases = engine.configure(settings, map: map, transport: clock, at: 0.10)
        XCTAssertEqual(Set(releases.map { $0.hit.id }), Set(drums.map { $0.hit.id }))
        var trace = FlowTrace()
        let bed = engine.advance(at: 0.111, serial: &id)
        for event in bed { trace.add(event.hit, at: 0.111) }
        trace.meter = engine.meter(at: 3)
        XCTAssertFalse(trace.meter.sustained.isEmpty)
        XCTAssertEqual(trace.meter.beat, 6, accuracy: 0.0001)
        XCTAssertEqual(trace.visible(at: 3, span: 2).map { Int($0.pitch) }, trace.meter.sustained)
        XCTAssertEqual(trace.marks.count, bed.count)
        _ = engine.stop()
        trace.meter = engine.meter(at: 3)
        XCTAssertTrue(trace.visible(at: 3, span: 2).isEmpty)
    }

    @MainActor func testBypassAndPanicReleaseALatchedPerformanceWithoutLeavingKeysDown() {
        let s = Studio()
        s.loop.onSave = {}
        s.toggleLatch()
        XCTAssertTrue(s.flow.enabled && s.flow.latch && s.showingDuet)
        for panic in [true, false] {
            s.playKey(PlayingKeys.chords[1], down: true)
            s.playKey(PlayingKeys.chords[1], down: false)
            XCTAssertTrue(s.hits.isEmpty)
            XCTAssertTrue(s.flowTrace.meter.running)
            if panic { s.panic() } else { s.toggleDuet() }
            XCTAssertFalse(s.flowTrace.meter.running)
        }
    }
}
