import Foundation
import XCTest

@testable import Instrument

final class TakeArrangementTests: XCTestCase {
    private let map = Keymap()

    private func note(_ pitch: Int, id: Int = 1, from start: Double = 0, to end: Double = 4,
                      input: Routing = .pad, load: Double = 0.68) -> [BeatEvent] {
        let finger = PadFinger(id: id, x: 0.6, y: 0.56, pressure: load)
        let hit = Hit(id: id, pitch: Double(pitch), velocity: 0.69, pressure: 0.64, slide: 0.56, x: 0.6,
                      layers: Scene.silk.layers, source: map,
                      touch: input == .pad ? TouchDynamics(finger, curve: .linear) : nil,
                      input: input, arpeggiated: input == .keys ? true : nil)
        return [BeatEvent(beat: start, kind: .on, hit: hit), BeatEvent(beat: end, kind: .off, hit: hit)]
    }

    private func make(_ take: [BeatEvent], _ settings: FlowSettings, bars: Int = 1, bpm: Int = 120) -> [BeatEvent] {
        TakeArrangement.make(take, settings: settings, map: map, bpm: bpm, bars: bars)
    }

    private func data(_ take: [BeatEvent]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(take)
    }

    func testEveryPartnerAndStyleCanFollowALatchedTapWithClosedGates() throws {
        for voice in FlowVoice.allCases {
            for style in FlowStyle.allCases {
                let tag = "\(voice) \(style)"
                let settings = FlowSettings(style: style, voice: voice, fill: 0.89, mix: 0.47,
                                            tails: false, latch: true)
                let take = make(note(74, to: 0.04), settings, bars: 2)
                XCTAssertEqual(take.compactMap(\.partner), [voice], tag)
                try PerformanceFile.validateTakes([take], bars: 2)
                XCTAssertTrue(take.allSatisfy {
                    $0.hit.flowPart != nil && $0.hit.flowMix == 0.47 && $0.hit.source == map
                        && $0.hit.id != 1 && $0.hit.touch == nil && $0.hit.input == .chords
                }, tag)
                XCTAssertTrue(take.contains { $0.beat >= 4 && $0.kind != .off }, tag)
                if voice.isRhythm { XCTAssertTrue(take.allSatisfy { $0.hit.flowPart == .rhythm }, tag) }
                if voice == .ambient { XCTAssertEqual(take.last?.beat, 8, tag) }
                var starts = [Int: Double]()
                for event in take {
                    if event.kind == .on { starts[event.hit.id] = event.beat }
                    if event.kind == .off {
                        XCTAssertLessThan(try XCTUnwrap(starts.removeValue(forKey: event.hit.id)), event.beat, tag)
                    }
                }
                XCTAssertTrue(starts.isEmpty, tag)
            }
        }
    }

    func testHeldLegacyChordIsOneHarmonicInstructionInCurrentKey() throws {
        let key = Keymap(root: 5, scale: .majorPent)
        var chord = map.chord(0).enumerated().flatMap { i, pitch in
            note(pitch, id: i + 10, input: .chords)
        }.sorted { $0.beat < $1.beat }
        for i in chord.indices { chord[i].hit.input = nil }
        let cloud = TakeArrangement.make(chord, settings: FlowSettings(voice: .ambient),
                                         map: key, bpm: 94, bars: 1)
        XCTAssertFalse(cloud.isEmpty)
        let classes = Set(key.chord(0).map { $0 % 12 })
        XCTAssertTrue(cloud.allSatisfy {
            $0.hit.source == key && $0.hit.flowPart == .bed && classes.contains(Int($0.hit.pitch) % 12)
        })
        let partner = FlowSettings(voice: .tines, fill: 0.95)
        XCTAssertFalse(make(chord, partner).contains { $0.hit.flowPart == .bass })
        XCTAssertTrue(make(note(74), partner).contains { $0.hit.flowPart == .bass })
        XCTAssertFalse(make(note(74), FlowSettings(voice: .tines, bass: false)).contains { $0.hit.flowPart == .bass })
    }

    func testEchoAndMirrorKeepThePlayedRhythmAndCalibratedAccents() throws {
        let starts = [0.0, 0.25, 0.75, 1]
        let call = starts.indices.flatMap { i in
            note([62, 66, 64, 66][i], id: i+1, from: starts[i], to: starts[i] + 0.17,
                 load: [0.33, 0.95, 0.65, 0.80][i])
        }
        for response in [FlowResponse.echo, .mirror] {
            let settings = FlowSettings(style: .answer, voice: .orbit, fill: 0.85, response: response)
            let reply = make(call, settings).filter { $0.kind == .on }
            XCTAssertEqual(reply.count, 4)
            guard reply.count == 4 else { continue }
            XCTAssertTrue(reply.allSatisfy { $0.hit.flowPart == .reply && $0.beat > 1.17 })
            for i in starts.indices {
                XCTAssertEqual(reply[i].beat - reply[0].beat, starts[i], accuracy: 0.001)
            }
            let shape = zip(reply, reply.dropFirst()).map { Int($1.hit.pitch - $0.hit.pitch).signum() }
            XCTAssertEqual(shape, response == .echo ? [1, -1, 1] : [-1, 1, -1])
            XCTAssertGreaterThan(reply[1].hit.velocity, reply[0].hit.velocity)
            XCTAssertGreaterThan(reply[1].hit.velocity, reply[2].hit.velocity)
        }
    }

    func testRecordedPartnersAreInvisibleEvenOnTheSameBeatAsAnArpStep() throws {
        let human = note(69, input: .keys)
        let partner = FlowSettings(style: .cascade, voice: .drums)
        let expected = make(human, partner)
        XCTAssertFalse(expected.isEmpty)
        var old = make(human, FlowSettings(voice: .chamber))
        guard !old.isEmpty else { return XCTFail("Expected an existing Chamber part") }
        old[0].beat = 0
        let both = (old + human).sorted { $0.beat < $1.beat }
        XCTAssertTrue(make(old, partner).isEmpty)
        XCTAssertEqual(try data(make(both, partner)), try data(expected))
        var live = partner
        live.enabled = true
        live.follow = false
        XCTAssertEqual(try data(make(human, live)), try data(expected))
    }

    func testARecordedNumberRowArpeggioIsASingleCall() throws {
        let keys = [62, 66, 69].enumerated().flatMap { i, pitch in
            note(pitch, id: i + 1, from: 0.5 * Double(i), to: 0.5 * Double(i) + 0.34, input: .keys)
        }
        var arp = keys
        for i in arp.indices { arp[i].hit.input = .chords }
        let settings = FlowSettings(style: .answer, voice: .tines, fill: 0.90, response: .echo)
        let answer = make(arp, settings)
        XCTAssertEqual(answer.filter { $0.kind == .on && $0.hit.flowPart == .reply }.count, 3)
        XCTAssertEqual(try data(answer), try data(make(keys, settings)))
    }

    func testChangingTouchPressureOpensAHeldAmbientBedWithoutAnotherAttack() throws {
        let soft = note(69, load: 0.05)
        var rise = note(69, from: 1, load: 0.89)[0]
        rise.kind = .move
        let partner = FlowSettings(voice: .ambient)
        let bed = make([soft[0], rise, soft[1]], partner)
        let attack = try XCTUnwrap(bed.first)
        let brighter = try XCTUnwrap(bed.first {
            $0.kind == .move && $0.hit.id == attack.hit.id && $0.beat > 1
        })
        XCTAssertGreaterThan(brighter.hit.layerGains.max(), attack.hit.layerGains.max() * 2)
        XCTAssertEqual(bed.filter { $0.kind == .on && $0.hit.id == attack.hit.id }.count, 1)
        XCTAssertEqual(bed.last?.beat, 4)
    }

    func testSparseInputsAndInvalidTimingNeverInventAFill() throws {
        let partner = FlowSettings()
        XCTAssertTrue(make([], partner).isEmpty)
        XCTAssertTrue(make(note(69), FlowSettings(fill: 0)).isEmpty)
        XCTAssertTrue(make(note(69), FlowSettings(mix: 0)).isEmpty)
        XCTAssertTrue(make(note(69, to: 0.01), FlowSettings(tails: false)).isEmpty)
        XCTAssertTrue(make(note(69, from: 3.9999), partner).isEmpty)
        XCTAssertTrue(make(note(69, from: .nan), partner).isEmpty)
        XCTAssertTrue(make(note(69), partner, bpm: 0).isEmpty)
        XCTAssertTrue(make(note(69), partner, bars: Int.max).isEmpty)
        let long = FlowSettings(style: .cascade, voice: .percussion, fill: 1, latch: true)
        for bpm in [20, 300] {
            let take = make(note(62, to: 0.05), long, bars: 16, bpm: bpm)
            try PerformanceFile.validateTakes([take], bars: 16)
            XCTAssertTrue(take.contains { $0.beat > 63 })
            XCTAssertLessThan(take.count, 2_000)
        }
    }
}
