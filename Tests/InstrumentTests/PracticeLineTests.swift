import XCTest

@testable import Instrument

final class PracticeLineTests: XCTestCase {
    private func note(_ lane: Int, id: Int = 1, map: Keymap = Keymap(), upper: Bool? = nil,
                      pressure: Double = 0.4) -> Hit {
        Hit(id: id, pitch: Double(map.pitch(lane) + (upper == true ? 12 : 0)), velocity: 0.5,
            pressure: pressure, slide: 0.5, x: map.center(lane), layers: [Layer(18, 1)],
            source: map, input: .pad, upperRow: upper)
    }

    private func event(_ beat: Double, _ kind: BeatEvent.Kind, _ hit: Hit) -> BeatEvent {
        BeatEvent(beat: beat, kind: kind, hit: hit)
    }

    private func cue(_ lane: Int, _ until: Double = 0, upper: Bool = false,
                     pressure: Double = 0.4) -> PracticeCue {
        PracticeCue(lane: lane, upper: upper, until: until, pressure: pressure)
    }

    func testOnlyPhysicalPadNotesAreTaught() {
        var keys = note(0), chord = note(1, id: 2), arp = note(2, id: 3), reply = note(3, id: 4)
        keys.input = .keys
        chord.input = .chords
        arp.arpeggiated = true
        reply.flowPart = .reply
        let other = [keys, chord, arp, reply].map { event(0, .on, $0) }
        XCTAssertTrue(PracticeLine(events: other, beats: 4).isEmpty)
        let pad = note(4, id: 5)
        let line = PracticeLine(events: other + [event(0.75, .on, pad), event(1, .off, pad)], beats: 4)
        XCTAssertFalse(line.isEmpty)
        XCTAssertEqual(line.cues(at: 0, map: Keymap(), split: true), [cue(4, 0.75)])
        XCTAssertEqual(line.cues(at: 0.75, map: Keymap(), split: true), [cue(4)])
        XCTAssertEqual(line.cues(at: 1, map: Keymap(), split: true), [])
        XCTAssertTrue(line.cues(at: .nan, map: Keymap(), split: true).isEmpty)
        XCTAssertTrue(PracticeLine(events: [event(0, .on, pad)], beats: 0).isEmpty)
    }

    func testFingerPressureAndSecondClickPullStayAnchoredUntilTheNextRealCrossing() {
        let first = note(2), next = note(5, pressure: 0.63)
        var pull = first
        pull.x = Keymap().center(7)
        pull.pressure = 0.97
        pull.neural = NeuralTone(values: .zero, speed: 0, area: 0, deep: 1, stretchCents: 260)
        let line = PracticeLine(events: [
            event(0, .on, first), event(0.25, .move, pull), event(0.75, .move, next), event(1, .off, next)
        ], beats: 4)
        XCTAssertEqual(line.cues(at: 0, map: Keymap(), split: false), [cue(2), cue(5, 0.75, pressure: 0.63)])
        XCTAssertEqual(line.cues(at: 0.5, map: Keymap(), split: false),
                       [cue(2, pressure: 0.97), cue(5, 0.25, pressure: 0.63)])
        XCTAssertEqual(line.cues(at: 0.75, map: Keymap(), split: false), [cue(5, pressure: 0.63)])
    }

    func testRepeatsStrumCrossingsAndReturnStrokeAreDistinctFromPressureSamples() {
        let map = Keymap(mode: .strum)
        let start = note(2, map: map)
        var repeatStroke = start, cross = note(3, map: map), back = start
        repeatStroke.phrase = Phrasing(link: 0, repeated: true)
        repeatStroke.strikes = 1
        cross.strikes = 1
        back.strikes = 1
        let line = PracticeLine(events: [
            event(1, .on, start), event(1.125, .move, start), event(1.25, .move, repeatStroke),
            event(1.5, .move, cross), event(1.75, .move, back), event(2, .off, back)
        ], beats: 4)
        XCTAssertEqual(line.cues(at: 1, map: map, split: false), [cue(2), cue(2, 0.25), cue(3, 0.5), cue(2, 0.75)])
        XCTAssertEqual(line.cues(at: 1.5, map: map, split: false), [cue(3), cue(2, 0.25)])
        XCTAssertEqual(line.cues(at: 1.75, map: map, split: false), [cue(2)])
        XCTAssertEqual(line.cues(at: 0, map: map, split: false), [cue(2, 1)])
    }

    func testGlideOnlyPreviewsTheNextScaleLaneOnce() {
        let map = Keymap(mode: .glide)
        let start = note(0, map: map)
        var events = [event(0, .on, start)]
        for i in 1...100 {
            var moved = start
            moved.pitch += Double(i) / 50
            events.append(event(Double(i) / 100, .move, moved))
        }
        let line = PracticeLine(events: events, beats: 4)
        XCTAssertEqual(line.cues(at: 0, map: map, split: false), [cue(0), cue(1, 0.51)])
        XCTAssertEqual(line.cues(at: 0.75, map: map, split: false), [cue(1)])
    }

    func testSplitKeepsThePlayedRegisterAndRevoicingFollowsTheLooper() {
        let map = Keymap()
        let low = note(6, upper: false), high = note(1, id: 2, upper: true)
        XCTAssertEqual(low.pitch, high.pitch)
        let line = PracticeLine(events: [
            event(0, .on, low), event(0, .on, high),
            event(0.5, .off, low), event(1, .off, high)
        ], beats: 4)
        XCTAssertEqual(line.cues(at: 0, map: map, split: true), [cue(6), cue(1, upper: true)])
        XCTAssertEqual(line.cues(at: 0, map: map, split: false), [cue(6)])
        let wider = Keymap(root: 7, scale: .major)
        XCTAssertEqual(line.cues(at: 0, map: wider, split: true), [cue(8), cue(1, upper: true)])
        XCTAssertEqual(line.cues(at: 0.75, map: wider, split: false), [cue(8)])
        XCTAssertTrue(line.cues(at: 0.75, map: Keymap(octave: 2), split: true).isEmpty)
        XCTAssertEqual(line.cues(at: 0.75, map: Keymap(octave: -1), split: true), [cue(6, upper: true)])
    }

    func testShortTapsWrapAndArbitrarySeeksStayAligned() {
        let a = note(1), b = note(3), c = note(5)
        let line = PracticeLine(events: [
            event(0, .on, a), event(0.012, .off, a), event(0.5, .on, b), event(0.5, .off, b),
            event(3.5, .on, c), event(4, .off, c)
        ], beats: 4)
        func read(_ t: Double) -> [PracticeCue] { line.cues(at: t, map: Keymap(), split: false) }
        XCTAssertEqual(read(3.75), [cue(5), cue(1, 0.25), cue(3, 0.75)])
        XCTAssertEqual(read(-0.25), read(3.75))
        XCTAssertEqual(read(4), [cue(1), cue(3, 0.5)])
        XCTAssertEqual(read(0.005).first, cue(1))
        XCTAssertEqual(read(0.012), [cue(3, 0.5 - 0.012)])
        XCTAssertEqual(read(0.51), [cue(3)])
        XCTAssertTrue(read(0.625).isEmpty)
        XCTAssertEqual(read(400.5), read(0.5))
        XCTAssertEqual(read(3.5), [cue(5), cue(1, 0.5), cue(3, 1)])
    }

    func testDenseTakesPrioritizeAllLiveFingersAndBoundUpcomingHints() {
        var events = [BeatEvent]()
        for i in 0..<10 { events.append(event(0, .on, note(i, id: i + 1))) }
        for i in 1...2_048 {
            let tap = note(i % 11, id: 1)
            events.append(event(Double(i) / 256, .move, tap))
        }
        for i in 0..<10 { events.append(event(9, .off, note(i, id: i + 1))) }
        for i in 0..<200 {
            let tap = note(i % 11, id: 100 + i)
            let beat = 10 + Double(i) / 64
            events.append(event(beat, .on, tap))
            events.append(event(beat + 1.0 / 128, .off, tap))
        }
        let line = PracticeLine(events: events, beats: 16)
        let first = line.cues(at: 0, map: Keymap(), split: false)
        XCTAssertEqual(first.count, 12)
        XCTAssertEqual(first.filter { $0.until == 0 }.map(\.lane), Array(0..<10))
        XCTAssertEqual(first.last?.until, 2.0 / 256)
        let late = line.cues(at: 10 + 199.0 / 64, map: Keymap(), split: false)
        XCTAssertEqual(late, [cue(199 % 11)])
        XCTAssertEqual(line.cues(at: 0, map: Keymap(), split: false), first)
    }
}
