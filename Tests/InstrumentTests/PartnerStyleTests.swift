import XCTest

@testable import Instrument

final class PartnerStyleTests: XCTestCase {
    private func line(_ voice: FlowVoice, fill: Double, chord: Bool = false) -> [BeatEvent] {
        var engine = FlowEngine()
        let map = Keymap(root: 0, scale: .major)
        let settings = FlowSettings(enabled: true, voice: voice, fill: fill, mix: 0.72, follow: false, latch: true)
        let clock = FlowTransport(bpm: 120, anchor: 0)
        _ = engine.configure(settings, map: map, transport: clock, at: 0)
        var serial = 1000
        var player = Hit(id: 1, pitch: 79, velocity: 0.8, pressure: 0.66, slide: 0.56,
                         x: 0.78, layers: Scene.silk.layers, source: map, input: .keys)
        var hand = [player]
        if chord {
            player.input = .chords
            for pitch in [48, 52, 55] {
                player.id = pitch
                player.pitch = Double(pitch)
                hand.append(player)
            }
        }
        _ = engine.listen(hand, at: 0)
        var notes = [BeatEvent]()
        var held = [Int: Hit]()
        for tick in 0...3199 {
            let beat = Double(tick) / 200
            for var event in engine.advance(at: beat * 0.5, serial: &serial) {
                if event.kind == .off { held[event.hit.id] = nil }
                guard event.kind == .on else { continue }
                let pitch = Int(event.hit.pitch)
                XCTAssertTrue(map.scale.steps.contains(pitch % 12))
                if chord {
                    XCTAssertTrue([0, 4, 7].contains(pitch % 12))
                    XCTAssertNotEqual(event.hit.flowPart, .bass)
                }
                let occupied = hand + Array(held.values)
                XCTAssertTrue(occupied.allSatisfy { FlowHarmony.clear(pitch, of: Int($0.pitch)) },
                              "\(voice) beat \(beat) pitch \(pitch)")
                held[event.hit.id] = event.hit
                if event.hit.flowPart == .line {
                    event.beat = beat
                    notes.append(event)
                }
            }
        }
        return notes
    }

    func testSameHandProducesDifferentMusicalPhrasesWithoutChangingItsChord() {
        var lines = Set<[Int]>()
        var rhythms = Set<[Int]>()
        for voice in FlowVoice.allCases where !voice.isRhythm && voice != .ambient {
            let notes = line(voice, fill: 0.62)
            XCTAssertTrue(notes.count >= 4, voice.rawValue)
            let times = notes.map { Int(($0.beat * 2).rounded()) }
            let pitches = notes.map { Int($0.hit.pitch) }
            lines.insert(pitches)
            rhythms.insert(times)
            let held = line(voice, fill: 0.86, chord: true)
            XCTAssertFalse(held.isEmpty, voice.rawValue)
        }
        XCTAssertGreaterThanOrEqual(lines.count, 7)
        XCTAssertGreaterThanOrEqual(rhythms.count, 6)
    }

    func testBellsLeaveTheLowRegisterAndBowsHaveRoomToBreathe() throws {
        let crystal = line(.crystal, fill: 0.67)
        let felt = line(.felt, fill: 0.67)
        let chamber = line(.chamber, fill: 0.67)
        func mean(_ notes: [BeatEvent]) -> Double {
            notes.reduce(0.0) { $0 + $1.hit.pitch } / Double(max(1, notes.count))
        }
        XCTAssertGreaterThan(mean(crystal), mean(felt) + 3)
        XCTAssertLessThan(chamber.count, felt.count)
        XCTAssertTrue(chamber.contains { $0.hit.flowPart == .line })
    }
}
