import XCTest
@testable import Instrument

final class PartnerTests: XCTestCase {
    let map = Keymap(root: 4, scale: .minor)
    let clock = FlowTransport(bpm: 96, anchor: 0)

    private func chord(_ degree: Int) -> [Hit] {
        map.chord(degree).enumerated().map {
            Hit(id: degree * 10 + $0.offset, pitch: Double($0.element), velocity: 0.58,
                pressure: 0.43, slide: 0.45, x: 0.5, layers: Scene.silk.layers, source: map, input: .chords)
        }
    }

    func testEveryPartnerPlaysItsOwnInstrumentAndCleansUpInEveryStyle() {
        for voice in FlowVoice.allCases {
            for style in FlowStyle.allCases {
                let description = "\(voice) / \(style)"
                let score = EnsembleStudy.score(voice: voice, style: style, mix: 0.60, chords: true)
                var active: Set<Int> = []
                var sounds: Set<Int> = []
                var count = 0
                for event in score where event.hit.flowPart != nil {
                    let h = event.hit
                    switch event.kind {
                    case .on:
                        count += 1
                        XCTAssertTrue(active.insert(h.id).inserted, description)
                        for layer in h.layers { sounds.insert(layer.patch) }
                        XCTAssertTrue(h.layerGains.max() > 0, description)
                    case .move: XCTAssertTrue(active.contains(h.id), description)
                    case .off: XCTAssertNotNil(active.remove(h.id), description)
                    }
                }
                XCTAssertTrue(active.isEmpty, description)
                XCTAssertGreaterThan(count, 0, description)
                if voice == .drums { XCTAssertTrue(sounds.isSubset(of: [19, 20, 21]), description) }
                if voice == .percussion { XCTAssertTrue(sounds.isSubset(of: [22, 23, 24]), description) }
                if voice == .ambient { XCTAssertEqual(sounds, [4], description) }
                XCTAssertEqual(sounds.contains(17), voice == .felt, description)
            }
        }
    }

    func testKitFollowsEnergyAndLowSwitch() {
        for hand in [true, false] {
            for style in [FlowStyle.ripple, .cascade, .sway] {
                func kit(_ fill: Double, _ low: Bool) -> [Drum] {
                    (0..<(style == .sway ? 12 : 16)).flatMap { slot in
                        Drum.pattern(hand: hand, style: style, bar: 1, slot: slot, fill: fill, low: low,
                                     height: 0.7, energy: 0.7, busy: 0.1, answering: false).map { $0.0 }
                    }
                }
                XCTAssertEqual(Set(kit(0.85, true)).count, 3)
                XCTAssertFalse(kit(0.85, false).contains(where: \.isLow))
                XCTAssertGreaterThan(kit(0.85, true).count, kit(0.20, true).count)
            }
        }
    }

    func testAnswerEndsOnReentryAndRespectsManualChord() {
        var engine = FlowEngine()
        var serial = 1001
        let settings = FlowSettings(enabled: true, style: .answer, voice: .ambient)
        _ = engine.configure(settings, map: map, transport: clock, at: 0)
        let keys = chord(3)
        _ = engine.listen(keys, at: 0)
        _ = engine.listen([], at: 0.12)
        let start = engine.advance(at: 0.329, serial: &serial).filter { $0.kind == .on }
        XCTAssertFalse(start.isEmpty)
        let allowed = Set(keys.map { Int($0.pitch) % 12 })
        XCTAssertTrue(start.allSatisfy { allowed.contains(Int($0.hit.pitch) % 12) })
        let end = engine.listen(chord(6), at: 0.45)
        XCTAssertEqual(Set(end.filter { $0.kind == .off }.map { $0.hit.id }), Set(start.map { $0.hit.id }))
    }

    func testChangeFromDrumsToAmbientPreservesPulseAndSustainsCommonPitches() {
        var engine = FlowEngine()
        var serial = 11
        var settings = FlowSettings(enabled: true, voice: .drums)
        _ = engine.configure(settings, map: map, transport: clock, at: 0)
        let keys = chord(0)
        _ = engine.listen(keys, at: 0)
        let initial = engine.advance(at: 0.006, serial: &serial)
        XCTAssertTrue(initial.contains { $0.hit.layers.first?.patch == 19 })
        settings.voice = .ambient
        let switched = engine.configure(settings, map: map, transport: clock, at: 0.09)
        XCTAssertEqual(switched.filter { $0.kind == .off }.count, initial.count)
        _ = engine.listen(keys, at: 0.09)
        let pad = engine.advance(at: 0.103, serial: &serial)
        XCTAssertFalse(pad.isEmpty)
        XCTAssertTrue(pad.allSatisfy { $0.hit.flowPart == .bed })
        XCTAssertEqual(engine.meter(at: 0.625).beat, 1, accuracy: 0.001)
        let sustained = engine.advance(at: 0.34, serial: &serial)
        XCTAssertTrue(sustained.allSatisfy { $0.kind == .move })
        XCTAssertEqual(Set(sustained.map { $0.hit.id }), Set(pad.map { $0.hit.id }))
        XCTAssertEqual(engine.stop().count, pad.count)
        XCTAssertNil(engine.delay(at: 1))
    }

    func testOldTakesAndNewMixDecodeWithTheSameNominalReturn() throws {
        var hit = chord(0)[0]
        hit.layers = [Layer(17, 0.27)]
        hit.flowPart = .line
        let roundTrip = try JSONDecoder().decode(Hit.self, from: JSONEncoder().encode(hit))
        XCTAssertEqual(roundTrip.layerGains[0] * 0.60, 0.27, accuracy: 0.00001)
        hit.flowMix = 0.5
        XCTAssertEqual(hit.layerGains[0] * 0.5, 0.27, accuracy: 0.00001)
    }
}
