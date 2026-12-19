import XCTest
import Resonator
@testable import Instrument

final class StrumTests: XCTestCase {
    let map = Keymap(mode: .strum)

    private func finger(_ lane: Int, y: Double = 0.7, id: Int = 4, pressure: Double = 0.72) -> PadFinger {
        PadFinger(id: id, x: map.center(lane), y: y, pressure: pressure)
    }

    private func hand(_ mode: PitchMode = .strum, chord: [Int] = []) -> HandEngine {
        var hand = HandEngine()
        hand.config.map = map
        hand.config.map.mode = mode
        hand.config.layers = Scene.silk.layers
        _ = hand.setKeys(chord.map { pitch in
            Hit(id: pitch, pitch: Double(pitch), velocity: 0.65, pressure: 0.4,
                slide: 0.4, x: 0.5, layers: [], input: .chords)
        })
        return hand
    }

    func testSweepKeepsOneFingerAndEachStringBecomesAMIDINote() throws {
        for reverse in [false, true] {
            var brush = hand()
            var events = [BeatEvent]()
            let lanes = (0..<map.count).map { reverse ? map.count - $0 - 1 : $0 }
            for (i, lane) in lanes.enumerated() {
                let input = finger(lane)
                let e = try XCTUnwrap(brush.frame([input], at: Double(i) * 0.052).first)
                XCTAssertTrue(e.startsNote)
                XCTAssertEqual(e.hit.pitch, Double(map.pitch(lane)))
                XCTAssertEqual(e.hit.ring == nil, i == 0)
                XCTAssertFalse(e.repeatAttack)
                events.append(e)
            }
            events += brush.frame([], at: 0.7)
            XCTAssertEqual(Set(events.map(\.hit.id)).count, 1)
            for i in events.indices { events[i].beat = Double(i) * 0.10 }
            let score = MIDIScore(takes: [.init(index: 0, level: 1, events: events)],
                                  map: map, bpm: 120, beats: 4, route: .aftertouch, chords: 1, duet: 1)
            let plan = try MIDIExport(score: score).prepare()
            for format in MIDIFormat.allCases {
                let file = try SMFReader(plan.data(format, route: .aftertouch))
                let gates = file.tracks.flatMap(\.messages).map(\.bytes).filter { $0[0] & 0xf0 == 0x90 }
                XCTAssertEqual(gates.map { Int($0[1]) }, lanes.map { map.pitch($0) })
                XCTAssertTrue(gates.allSatisfy { $0[2] > 0 })
            }
        }
    }

    func testSpeedShapesThePickAndHeightShapesTheDamperAtTheSameLoad() throws {
        func crossing(_ seconds: Double, _ y: Double, split: Bool = false) throws -> Hit {
            var brush = hand()
            brush.config.splitOctaves = split
            _ = brush.frame([finger(3, y: y)], at: 0)
            return try XCTUnwrap(brush.frame([finger(4, y: y)], at: seconds).first?.hit)
        }
        let slow = try crossing(0.41, 0.86), fast = try crossing(0.033, 0.86)
        let short = try crossing(0.41, 0.11)
        XCTAssertEqual(slow.touch, fast.touch)
        XCTAssertEqual(slow.touch, short.touch)
        XCTAssertGreaterThan(fast.velocity - slow.velocity, 0.15)
        XCTAssertGreaterThan(try XCTUnwrap(slow.ring) - XCTUnwrap(short.ring), 0.44)
        let high = try crossing(0.10, 0.94, split: true)
        let low = try crossing(0.10, 0.44, split: true)
        XCTAssertEqual(high.pitch - low.pitch, 12)
        XCTAssertEqual(high.ring, low.ring)
    }

    func testChordLetsOnlyItsTonesRingAndSettlingRestoresTheMelody() throws {
        // D, E and F♯ under a held D major chord.
        var brush = hand(chord: [38, 57, 66])
        let d = try XCTUnwrap(brush.frame([finger(0)], at: 0).first?.hit)
        let e = try XCTUnwrap(brush.frame([finger(1)], at: 0.07).first?.hit)
        let f = try XCTUnwrap(brush.frame([finger(2)], at: 0.14).first?.hit)
        XCTAssertGreaterThan(try XCTUnwrap(e.ring), 0.70)
        XCTAssertLessThan(try XCTUnwrap(f.ring), 0.15)
        XCTAssertLessThan(e.layerGains[0], f.layerGains[0] * 0.55)
        XCTAssertLessThan(e.velocity, f.velocity * 0.55)
        let returning = try XCTUnwrap(brush.frame([finger(1)], at: 0.21).first)
        XCTAssertTrue(returning.startsNote)
        let settled = try XCTUnwrap(brush.frame([finger(1)], at: 0.42).first)
        XCTAssertEqual(settled.hit.layerGains, d.layerGains)
        XCTAssertNil(settled.hit.ring)
        XCTAssertFalse(settled.startsNote)
        _ = brush.setKeys([])
        let changed = try XCTUnwrap(brush.frame([finger(1)], at: 0.44).first)
        XCTAssertFalse(changed.startsNote)
        XCTAssertNil(changed.hit.ring)
    }

    func testLandingCalibrationOtherFingersAndHoldStayIndependent() throws {
        var brush = hand(), guided = hand(.guided)
        let left = finger(1, id: 99, pressure: 0.05)
        let right = finger(3)
        let landing = brush.frame([left, right], at: 0)
        let prior = guided.frame([left, right], at: 0)
        XCTAssertEqual(landing.map(\.hit.velocity), prior.map(\.hit.velocity))
        XCTAssertEqual(landing.map(\.hit.layerGains), prior.map(\.hit.layerGains))
        XCTAssertLessThan(landing[0].hit.velocity, 0.02)
        let stroke = brush.frame([finger(4), left], at: 0.09)
        XCTAssertTrue(stroke[0].startsNote)
        XCTAssertFalse(stroke[1].startsNote)
        brush.config.pitchHeld = true
        let locked = brush.frame([left, finger(7)], at: 0.18)
        XCTAssertTrue(locked.allSatisfy { !$0.startsNote && $0.hit.ring == nil })
        brush.config.pitchHeld = false
        brush.config.free = true
        let free = brush.frame([left, finger(8)], at: 0.27)
        XCTAssertTrue(free.allSatisfy { !$0.startsNote && $0.hit.ring == nil && $0.hit.stringGain == nil })
        XCTAssertEqual(brush.reset().count, 2)
        XCTAssertNil(brush.frame([right], at: 0.3).first?.hit.ring)
    }

    @MainActor func testChangePickMidPhraseKeepsTheFingerChordAndPreviousMode() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        s.keymap.mode = .snap
        let key = PlayingKeys.chords[0]
        XCTAssertTrue(s.playKey(key, down: true))
        let chord = Set(s.hits.values.map(\.id))
        XCTAssertEqual(chord.count, 3)
        s.contact(.mouse, x: map.center(2), y: 0.75, pressure: 0.72)
        let voice = try XCTUnwrap(s.hits[.mouse])
        s.toggleStrum()
        XCTAssertEqual(s.keymap.mode, .strum)
        XCTAssertTrue(chord.isSubset(of: Set(s.hits.values.map(\.id))))
        XCTAssertEqual(s.hits[.mouse]?.id, voice.id)
        XCTAssertNil(s.hits[.mouse]?.strikes)
        s.contact(.mouse, x: map.center(3), y: 0.75, pressure: 0.72)
        XCTAssertNotNil(s.hits[.mouse]?.ring)
        s.toggleStrum()
        XCTAssertEqual(s.keymap.mode, .snap)
        XCTAssertNil(s.hits[.mouse]?.ring)
        XCTAssertNil(s.hits[.mouse]?.stringGain)
        XCTAssertEqual(s.hits[.mouse]?.id, voice.id)
        XCTAssertTrue(s.playKey(key, down: false))
        XCTAssertEqual(s.hits.count, 1)
    }

    func testLightsRememberCrossingsBetweenFramesAndShowTheOutgoingDamper() throws {
        var brush = hand(chord: [38, 57, 66])
        var lights = StringLights()
        for i in 0...2 {
            let time = Double(i) * 0.061
            let event = try XCTUnwrap(brush.frame([finger(i)], at: time).first)
            lights.receive(event, at: time)
        }
        let d = try XCTUnwrap(lights.pulses[map.pitch(0)])
        let e = try XCTUnwrap(lights.pulses[map.pitch(1)])
        XCTAssertGreaterThan(d.decay, e.decay * 4)
        XCTAssertGreaterThan(d.strength(0.25), e.strength(0.25))
        let f = try XCTUnwrap(lights.pulses[map.pitch(2)])
        let stationary = try XCTUnwrap(brush.frame([finger(2)], at: 0.225).first)
        lights.receive(stationary, at: 0.225)
        XCTAssertEqual(lights.pulses[map.pitch(2)]?.start, f.start)
        var arp = stationary
        arp.kind = .on
        arp.hit.arpeggiated = true
        lights.receive(arp, at: 0.23)
        XCTAssertEqual(lights.pulses[map.pitch(2)]?.start, f.start)
        brush.config.splitOctaves = true
        let upper = try XCTUnwrap(brush.frame([finger(2)], at: 0.26).first)
        lights.receive(upper, at: 0.26)
        XCTAssertEqual(lights.pulses[map.pitch(2) + 268]?.start, 0.26)
        XCTAssertEqual(lights.pulses[map.pitch(2)]?.id, -1)
    }

    @MainActor func testFirstCrossingAfterArmBeginsTakeWithANewGate() throws {
        let synth = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(synth) }
        var time = 100.0
        let loop = Looper(ptr: synth, uptime: { time })
        loop.bpm = 120
        loop.bars = 1
        var brush = hand()
        _ = brush.frame([finger(2)], at: time)
        loop.toggleRecord()
        defer { loop.stop() }
        time += 0.01
        loop.record(try XCTUnwrap(brush.frame([finger(2)], at: time).first))
        XCTAssertTrue(loop.armed)
        for i in 3...5 {
            time += 0.125
            loop.record(try XCTUnwrap(brush.frame([finger(i)], at: time).first))
        }
        time += 0.125
        loop.record(try XCTUnwrap(brush.frame([], at: time).first))
        loop.toggleRecord()
        let recorded = try XCTUnwrap(loop.snapshot().first)
        XCTAssertEqual(recorded.map(\.kind), [.on, .move, .move, .off])
        XCTAssertNil(recorded[0].hit.ring)
        XCTAssertNotNil(recorded[1].hit.ring)
        XCTAssertEqual(loop.noteEdges.map(\.kind), [.on, .on, .on, .off])
        XCTAssertEqual(loop.noteEdges.map(\.beat), [0, 0.25, 0.5, 0.75])
    }
}
