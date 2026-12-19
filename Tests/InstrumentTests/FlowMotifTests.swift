import AppKit
import XCTest
@testable import Instrument

final class FlowMotifTests: XCTestCase {
    private let settings = FlowSettings(enabled: true, style: .answer, voice: .orbit,
                                        fill: 0.85, follow: false, response: .mirror)
    private let map = Keymap()
    private let transport = FlowTransport(bpm: 120, anchor: 0)

    private func hit(_ note: Int, _ id: Int, _ pressure: Double = 0.67, input: Routing = .pad) -> Hit {
        Hit(id: id, pitch: Double(note), velocity: 0.7, pressure: pressure, slide: 0.48,
            x: 0.5, layers: Scene.silk.layers, source: map, input: input)
    }

    func testEachScaleAnswersHighAndLowCallsWithAnInKeyCadence() {
        for scale in Scale.allCases {
            for root in [0, 2, 9, 11] {
                let map = Keymap(root: root, scale: scale)
                let chord = map.chord(0).map { $0 % 12 }
                for register in [-24, 36] {
                    let input = [0, 2, 1, 2].map { map.pitch($0) + register }
                    for response in [FlowResponse.echo, .mirror] {
                        let reply = FlowMotif.voice(input, response: response, map: map, harmony: chord, occupied: [])
                        XCTAssertEqual(reply.count, 4)
                        XCTAssertTrue(reply.allSatisfy {
                            (46...83).contains($0) && scale.steps.contains(($0 + 12 - root) % 12)
                        })
                        XCTAssertTrue(chord.contains((reply.last ?? -1) % 12))
                        let signs = zip(reply, reply.dropFirst()).map { ($1 - $0).signum() }
                        XCTAssertEqual(signs, response == .mirror ? [-1, 1, -1] : [1, -1, 1], "\(scale) \(root)")
                    }
                }
            }
        }
    }

    func testNaturalAnswersAreStillReachableOutsideThePartnerRegister() {
        for lead in [24, 108] {
            var music = FlowHarmony()
            music.hear(lead)
            music.harmonize(map, beat: 0, held: [], chord: [])
            let pitch = music.pick(map: map, lead: lead, held: [], ringing: [], bass: nil, position: 0.4,
                                   style: .answer, beat: 2, answering: true, final: true)
            XCTAssertNotNil(pitch)
        }
    }

    func testDetachedCallsSurviveLiftAndKeepPressureAndRhythm() throws {
        // Beat units. Feed only sensor edges, then let the scheduler wake itself.
        for pinned in [false, true] {
            var engine = FlowEngine()
            var config = settings
            config.latch = pinned
            _ = engine.configure(config, map: map, transport: transport, at: 0)
            let starts = [0.0, 0.25, 0.75, 1.0]
            let notes = [62, 66, 64, 66]
            let accents = [0.33, 0.95, 0.65, 0.80]
            var serial = 100
            var time = 0.0
            var sounds = [Hit]()
            var beats = [Double]()
            var held = Set<Int>()
            func consume(_ batch: [BeatEvent]) {
                for event in batch {
                    XCTAssertEqual(event.hit.flowPart, .reply)
                    if event.kind == .on {
                        XCTAssertTrue(held.isEmpty)
                        held.insert(event.hit.id)
                        beats.append(time * 2)
                        sounds.append(event.hit)
                    } else {
                        XCTAssertNotNil(held.remove(event.hit.id))
                    }
                }
            }
            func wait(_ end: Double) {
                var wakes = 0
                while let delay = engine.delay(at: time), time + delay <= end, wakes < 100 {
                    time += delay
                    consume(engine.advance(at: time, serial: &serial))
                    wakes += 1
                }
                XCTAssertLessThan(wakes, 100)
                time = end
            }
            for i in starts.indices {
                wait(starts[i] / 2)
                let note = hit(notes[i], i+1, accents[i])
                consume(engine.listen([note], at: time))
                // A frame with an unchanged fingertip isn't another note.
                consume(engine.listen([note], at: time + 0.03))
                wait((starts[i] + 0.17) / 2)
                consume(engine.listen([], at: time))
            }
            XCTAssertTrue(sounds.isEmpty)
            wait(1.82)
            XCTAssertEqual(sounds.count, 4)
            if sounds.count == 4 {
                XCTAssertGreaterThan(sounds[1].velocity, sounds[0].velocity)
                XCTAssertGreaterThan(sounds[1].velocity, sounds[2].velocity)
                XCTAssertEqual(zip(sounds, sounds.dropFirst()).map { Int($1.pitch - $0.pitch).signum() }, [-1, 1, -1])
                for i in starts.indices { XCTAssertEqual(beats[i] - beats[0], starts[i], accuracy: 0.003) }
            }
            consume(engine.stop())
            XCTAssertTrue(held.isEmpty)
            XCTAssertNil(engine.delay(at: time))
        }
    }

    func testLiftOverNumberRowAndYieldImmediatelyToNextMelody() throws {
        var engine = FlowEngine()
        _ = engine.configure(settings, map: map, transport: transport, at: 0)
        let pitches = map.chord(0)
        let chord = pitches.enumerated().map { hit($0.element, 30 + $0.offset, input: .chords) }
        var serial = 50
        for i in 0...2 {
            _ = engine.listen(chord + [hit(map.pitch(5 + i), i+1)], at: Double(i) * 0.25)
        }
        _ = engine.listen(chord, at: 0.63)
        var now = 0.63
        var first: Hit?
        for _ in 0..<10 {
            now += try XCTUnwrap(engine.delay(at: now))
            let notes = engine.advance(at: now, serial: &serial)
            if let event = notes.first(where: { $0.kind == .on }) { first = event.hit; break }
        }
        let answer = try XCTUnwrap(first)
        XCTAssertEqual(answer.flowPart, .reply)
        XCTAssertTrue(pitches.allSatisfy { FlowHarmony.clear(Int(answer.pitch), of: $0) })
        let returned = engine.listen(chord + [hit(71, 25)], at: now + 0.02)
        XCTAssertTrue(returned.contains { $0.kind == .off && $0.hit.id == answer.id })
        for i in 1...240 {
            let events = engine.advance(at: now + 0.02 + Double(i) / 240, serial: &serial)
            XCTAssertFalse(events.contains { $0.hit.flowPart == .reply })
        }
    }

    func testStaleDeadlineAndSettingChangeDoNotReplayThePlan() {
        var engine = FlowEngine()
        _ = engine.configure(settings, map: map, transport: transport, at: 0)
        var serial = 100
        for i in 0..<4 {
            _ = engine.listen([hit(map.pitch(5+i), i+1)], at: Double(i) * 0.25)
        }
        _ = engine.listen([], at: 0.88)
        let late = engine.advance(at: 1.85, serial: &serial)
        XCTAssertLessThanOrEqual(late.filter { $0.kind == .on }.count, 1)
        var dry = settings
        dry.tails = false
        _ = engine.configure(dry, map: map, transport: transport, at: 1.9)
        XCTAssertNil(engine.delay(at: 1.9))
        XCTAssertTrue(engine.advance(at: 1.97, serial: &serial).isEmpty)
        XCTAssertTrue(engine.stop().isEmpty)
    }

    func testTightTempoHighFillAndWetStaccatoCannotRunPastTail() throws {
        for bpm in [20, 60, 120, 240, 300] {
            var motif = FlowMotif()
            var config = settings
            config.fill = 1
            for i in 0..<5 {
                motif.hear(hit(52 + 2*i, i), at: Double(i) * 1.18, repeatAttack: false, map: map)
            }
            let end = 4.83
            motif.answer(at: end, bpm: Double(bpm), settings: config, map: map,
                         harmony: [2, 6, 9], occupied: [])
            var prior = end
            for _ in 0..<5 {
                let next = try XCTUnwrap(motif.next)
                let note = try XCTUnwrap(motif.take(at: next, bpm: Double(bpm)))
                XCTAssertGreaterThan((next - prior) * 60 / Double(bpm), 0.069)
                XCTAssertGreaterThan(note.gate, 0.1)
                XCTAssertLessThan(note.beat + note.gate, end + 2.5)
                prior = next
            }
            XCTAssertNil(motif.next)
        }
    }

    @MainActor func testOlderSessionsAndLiveControlRespectTheSelectedPartner() throws {
        let data = try JSONEncoder().encode(settings)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old["response"] = nil
        let original = try JSONDecoder().decode(FlowSettings.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertEqual(original.response, .natural)
        XCTAssertEqual(try JSONDecoder().decode(FlowSettings.self, from: data), settings)
        for mode in FlowResponse.allCases { XCTAssertNotNil(NSImage(systemSymbolName: mode.symbol, accessibilityDescription: nil)) }
        let studio = Studio()
        studio.loop.onSave = {}
        studio.flow = settings
        let selector = LiveControls.Parameter.bassOrReply
        XCTAssertEqual(selector.macroTitle?(studio), "Reply")
        selector.adjust(studio, -1)
        XCTAssertEqual(studio.flow.response, .echo)
        studio.flow.voice = .drums
        XCTAssertEqual(selector.macroTitle?(studio), "Bass")
        selector.adjust(studio, -1)
        XCTAssertFalse(studio.flow.bass)
        XCTAssertEqual(studio.flow.response, .echo)
        studio.arp.rate = .eighthTriplet
        let before = studio.arp.swing
        LiveControls.Parameter.swing.adjust(studio, 1)
        XCTAssertEqual(studio.arp.swing, before)
    }
}
