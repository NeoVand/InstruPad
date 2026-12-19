import Foundation
import XCTest

@testable import Instrument

final class FlowTests: XCTestCase {
    private let map = Keymap()
    private let fixed = FlowTransport(bpm: 120)
    private func hit(
        _ pitch: Int, id: Int = 1, force: Double = 0.60, y: Double = 0.58,
        input: Routing = .pad
    ) -> Hit {
        Hit(
            id: id, pitch: Double(pitch), velocity: 0.66, pressure: force, slide: y, x: 0.5,
            layers: Scene.undertow.layers, source: map, input: input)
    }

    private func play(
        _ settings: FlowSettings, map: Keymap = Keymap(), hold: Double = 8,
        input: (Double) -> [Hit]
    ) -> [BeatEvent] {
        var f = FlowEngine()
        var serial = 101
        var result: [BeatEvent] = []
        _ = f.configure(settings, map: map, transport: fixed, at: 0)
        for tick in 0...Int((hold + 3) * 48) {
            let b = Double(tick) / 48
            let t = b / 2
            let notes = b < hold ? input(b) : []
            var events = f.listen(notes, at: t)
            events += f.advance(at: t, serial: &serial)
            for var event in events {
                event.beat = b
                result.append(event)
            }
        }
        XCTAssertFalse(f.running)
        XCTAssertNil(f.delay(at: 999))
        var ids = Set<Int>()
        for event in result {
            XCTAssertNotNil(event.hit.flowPart)
            if event.kind == .on { XCTAssertTrue(ids.insert(event.hit.id).inserted) }
            if event.kind == .off { XCTAssertNotNil(ids.remove(event.hit.id)) }
        }
        XCTAssertTrue(ids.isEmpty)
        return result.filter { $0.kind == .on }
    }

    func testDisabledSilentAndDoesNotStartWithoutInput() {
        XCTAssertTrue(play(FlowSettings()) { _ in [self.hit(64)] }.isEmpty)
        for settings in [
            FlowSettings(enabled: true), FlowSettings(enabled: true, fill: 0),
            FlowSettings(enabled: true, mix: 0),
        ] {
            XCTAssertTrue(play(settings) { _ in [] }.isEmpty)
            XCTAssertTrue(play(settings) { _ in [self.hit(64, force: 0)] }.isEmpty)
        }
        XCTAssertTrue(play(FlowSettings(enabled: true, fill: 0)) { _ in [self.hit(64)] }.isEmpty)
    }

    func testEveryScaleAndStyleStaysInKeyAndEndsNaturally() {
        for scale in Scale.allCases {
            for style in FlowStyle.allCases {
                let m = Keymap(root: 11, scale: scale)
                let notes = play(FlowSettings(enabled: true, style: style), map: m) { beat in
                    [self.hit(m.pitch(beat > 4 ? 8 : 5))]
                }
                XCTAssertFalse(notes.isEmpty, "\(scale) / \(style)")
                for e in notes {
                    let pitch = Int(e.hit.pitch)
                    XCTAssertTrue((29...91).contains(pitch))
                    XCTAssertTrue(scale.steps.contains((pitch + 12 - m.root) % 12), "\(scale) / \(style) / \(pitch)")
                    XCTAssertGreaterThan(e.beat, 0.0)
                    XCTAssertLessThan(e.beat, 10.5)
                }
            }
        }
    }

    func testActivityMakesRoomForFastPlayingAndPressureBuildsGradually() {
        let rich = FlowSettings(enabled: true, style: .cascade, fill: 0.92, follow: false, tails: false)
        var sparse = rich
        sparse.fill = 0.23
        let high = play(rich) { _ in [self.hit(71, force: 0.93, y: 0.82)] }
        let low = play(rich) { _ in [self.hit(71, force: 0.14, y: 0.19)] }
        let light = play(sparse) { _ in [self.hit(71, force: 0.93, y: 0.82)] }
        let run = play(rich) { b in [self.hit(self.map.pitch(Int(4 * b) % 5 + 5))] }
        XCTAssertGreaterThan(high.count, low.count)
        XCTAssertGreaterThan(high.count, light.count * 2)
        XCTAssertGreaterThan(high.count, run.count * 2)
        XCTAssertGreaterThan(high.first!.hit.layers[0].gain, low.first!.hit.layers[0].gain)
        XCTAssertGreaterThan(Set(high.map { $0.hit.pitch }).count, 5)
        XCTAssertFalse(high.contains { $0.hit.flowPart == .reply })
    }

    func testChordTakesControlOfHarmonyAndReplacesAutomaticBass() {
        let tones = map.chord(4)
        let chord = tones.enumerated().map { hit($0.element, id: $0.offset + 4, input: .chords) }
        let notes = play(FlowSettings(enabled: true, style: .cascade, fill: 1, tails: false)) { _ in
            chord + [self.hit(74)]
        }
        XCTAssertFalse(notes.isEmpty)
        XCTAssertTrue(notes.allSatisfy { $0.hit.flowPart == .line })
        XCTAssertTrue(notes.allSatisfy { e in tones.contains { $0 % 12 == Int(e.hit.pitch) % 12 } })
    }

    func testDefaultRippleHasRoomAcrossTheChordAndMelodyRows() {
        for number in 1...7 {
            let tones = map.chord(number - 1)
            let keys = tones.enumerated().map { hit($0.element, id: $0.offset + 4, input: .chords) }
            for lane in 0..<map.count {
                let melody = map.pitch(lane)
                let human = keys + [hit(melody, force: 0.58, y: 0.53, input: .keys)]
                let notes = play(FlowSettings(enabled: true), hold: 4) { _ in human }
                    .filter { $0.beat < 4 }
                XCTAssertFalse(notes.isEmpty, "Chord \(number) with \(Keymap.keys[lane])")
                for e in notes {
                    let pitch = Int(e.hit.pitch)
                    XCTAssertEqual(e.hit.flowPart, .line)
                    XCTAssertTrue(tones.contains { $0 % 12 == pitch % 12 })
                    XCTAssertTrue((tones + [melody]).allSatisfy { abs($0 - pitch) >= 3 })
                }
            }
        }
    }

    func testDetachedTapsAndLaneCrossingsTeachTempoWithoutAfterLift() {
        for slide in [true, false] {
            var f = FlowEngine()
            _ = f.configure(FlowSettings(enabled: true, tails: false), map: map, transport: .init(), at: 0)
            for i in 0..<12 {
                let t = Double(i) * 0.5
                _ = f.listen([hit(map.pitch(4 + i % 4), id: slide ? 1 : i + 1)], at: t)
                if !slide { _ = f.listen([], at: t + 0.10) }
            }
            XCTAssertEqual(f.meter(at: 5.6).bpm, 120, accuracy: 1)
            XCTAssertGreaterThan(f.meter(at: 5.6).confidence, 0.85)
        }
    }

    func testAnticipatesAnEntranceButFillsAfterAMissedBeat() {
        var rhythm = FlowRhythm()
        for beat in [0, 0.75, 1.01, 1.76, 2.02, 2.77, 3.0] { rhythm.hear(at: beat) }
        XCTAssertTrue(rhythm.reserved(3.75))
        XCTAssertFalse(rhythm.reserved(3.5))
        XCTAssertFalse(rhythm.reserved(4.0))
        rhythm.hear(at: 7.0)
        XCTAssertFalse(rhythm.reserved(7.75))
    }

    func testReplyYieldsToPlayerAndLateTicksNeverBurst() throws {
        var f = FlowEngine()
        var id = 101
        _ = f.configure(FlowSettings(enabled: true, style: .answer), map: map, transport: fixed, at: 0)
        XCTAssertTrue(f.listen([hit(64)], at: 0).isEmpty)
        XCTAssertTrue(f.advance(at: 0.25, serial: &id).isEmpty)
        _ = f.listen([], at: 0.33)
        let reply = try XCTUnwrap(f.advance(at: 0.5, serial: &id).first)
        XCTAssertEqual(reply.hit.flowPart, .reply)
        let stop = try XCTUnwrap(f.listen([hit(71)], at: 0.53).first)
        XCTAssertEqual(stop.hit.id, reply.hit.id)
        XCTAssertEqual(stop.kind, .off)
        XCTAssertTrue(f.advance(at: 2.63, serial: &id).isEmpty)
        XCTAssertLessThanOrEqual(f.advance(at: 4.5, serial: &id).count, 1)
        XCTAssertTrue(f.advance(at: 4.5, serial: &id).isEmpty)
        _ = f.stop()
        XCTAssertNil(f.delay(at: 4.6))
    }

    func testLoopTempoEditHoldsPhaseAndNeverArmsFromAnAnswer() throws {
        var f = FlowEngine()
        var id = 101
        let s = FlowSettings(enabled: true)
        _ = f.configure(s, map: map, transport: .init(bpm: 120, anchor: 0), at: 0)
        _ = f.listen([hit(66)], at: 0)
        let generated = try XCTUnwrap(f.advance(at: 0.25, serial: &id).first)
        let studio = Studio()
        studio.loop.onSave = {}
        studio.loop.toggleRecord()
        studio.loop.record(generated)
        XCTAssertFalse(studio.loop.recording)
        XCTAssertTrue(studio.loop.armed)
        studio.loop.stop()
        XCTAssertTrue(f.configure(s, map: map, transport: .init(bpm: 60, anchor: -0.25), at: 0.25).isEmpty)
        XCTAssertEqual(try XCTUnwrap(f.delay(at: 0.25)), 0.5, accuracy: 0.0001)
        let stop = f.configure(FlowSettings(), map: map, transport: fixed, at: 0.30)
        XCTAssertEqual(stop.first?.hit.id, generated.hit.id)
        XCTAssertNil(f.delay(at: 0.3))
    }

    @MainActor func testLiveClockRecordsBothPartsAndPanicCancelsReplies() throws {
        let s = Studio()
        s.loop.onSave = {}
        s.tempo(180)
        s.toggleDuet()
        s.loop.toggleRecord()
        s.touches([PadFinger(id: 1, x: 0.63, y: 0.6, pressure: 0.8)])
        XCTAssertTrue(s.loop.recording)
        XCTAssertEqual(s.hits.count, 1)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.52))
        s.touches([])
        // A reply waits through a normal staccato gap and starts on the next eighth.
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.42))
        XCTAssertTrue(s.hits.isEmpty)
        s.panic()
        let result = s.loop.snapshot().flatMap { $0 }
        let fills = result.filter { $0.hit.flowPart != nil }
        XCTAssertTrue(fills.contains { $0.hit.flowPart == .reply })
        XCTAssertTrue(fills.contains { $0.hit.flowPart == .bass })
        XCTAssertEqual(
            Set(fills.filter { $0.kind == .on }.map { $0.hit.id }),
            Set(fills.filter { $0.kind == .off }.map { $0.hit.id }))
        XCTAssertTrue(
            Set(fills.map { $0.hit.id }).isDisjoint(with: result.filter { $0.hit.flowPart == nil }.map { $0.hit.id }))
        XCTAssertFalse(s.flowTrace.meter.running)
        XCTAssertFalse(s.loop.playing)
        XCTAssertEqual(s.loop.count, 1)
        let captured = s.flowTrace.marks.count
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.24))
        XCTAssertEqual(s.flowTrace.marks.count, captured)
    }

    @MainActor func testKeysDriveTheSameSchedulerAndBypassIsImmediate() throws {
        let s = Studio()
        s.loop.onSave = {}
        s.tempo(160)
        let key = PlayingKeys.notes[7]
        s.playKey(key, down: true)
        s.toggleDuet()
        XCTAssertTrue(s.showingDuet)
        XCTAssertTrue(s.flowTrace.meter.running)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.48))
        XCTAssertTrue(s.flowTrace.marks.contains { $0.part != nil })
        s.toggleDuet()
        XCTAssertFalse(s.flowTrace.meter.running)
        XCTAssertEqual(s.hits.count, 1)
        s.playKey(key, down: false)
        XCTAssertTrue(s.hits.isEmpty)
        XCTAssertEqual(s.loop.count, 0)
    }

    @MainActor func testDenseInputDoesNotStarveTheClockOrInventFingers() {
        let s = Studio()
        s.loop.onSave = {}
        s.tempo(144)
        s.flow = FlowSettings(enabled: true, style: .cascade, fill: 1, follow: false)
        let start = ProcessInfo.processInfo.systemUptime
        for tick in 0..<120 {
            let time = Double(tick) / 120
            let frame = (0..<10).map { i in
                PadFinger(
                    id: i + 1, x: s.keymap.center(i) + 0.004 * sin(time * 27),
                    y: 0.66, pressure: 0.76, timestamp: start + time)
            }
            s.player.submit(frame)
            RunLoop.main.run(
                until: Date(
                    timeIntervalSinceNow: max(0, start + time + 1 / 120 - ProcessInfo.processInfo.systemUptime)))
        }
        s.touches([])
        XCTAssertTrue(s.flowTrace.marks.contains { $0.part != nil })
        XCTAssertTrue(s.hits.isEmpty)
        print("Duet, ten simulated fingers at 120 Hz, p95 gesture processing in ms:", s.player.p95 ?? -1)
        s.panic()
    }

    func testStudyHasIdenticalHumanPerformanceAndRecallableAccompaniment() throws {
        let both = Bounce.duetStudy()
        let bare = Bounce.duetStudy(bypass: true)
        let lead = both.filter { $0.hit.flowPart == nil }
        XCTAssertEqual(lead.map(\.hit.pitch), bare.map(\.hit.pitch))
        XCTAssertEqual(lead.map(\.beat), bare.map(\.beat))
        let fills = both.filter { $0.hit.flowPart != nil }
        let starts = fills.filter { $0.kind == .on }
        XCTAssertGreaterThan(starts.count, 24)
        XCTAssertEqual(starts.count * 2, fills.count)
        let archived = try PropertyListEncoder().encode(fills)
        let restored = try PropertyListDecoder().decode([BeatEvent].self, from: archived)
        XCTAssertEqual(restored.map(\.hit.flowPart), fills.map(\.hit.flowPart))
        let studio = Studio()
        studio.loop.onSave = {}
        studio.loop.load([both], persist: false)
        studio.loop.play()
        studio.select(.seaGlass)
        let after = studio.loop.score.filter { $0.hit.flowPart != nil }
        XCTAssertEqual(after.map(\.hit.layers), fills.map(\.hit.layers))
        studio.loop.stop()
        print("Duet study:", starts.count, "notes added to", lead.filter { $0.kind == .on }.count, "touches")
    }

    func testShortStaccatoIsNotARequestForAReplyOnEveryUpbeat() {
        let stream: (Double) -> [Hit] = { b in
            let index = Int(b)
            return b - Double(index) < 0.20 ? [self.hit(self.map.pitch(5 + index % 3), id: index)] : []
        }
        let notes = play(FlowSettings(enabled: true, follow: false), input: stream)
        XCTAssertFalse(notes.isEmpty)
        XCTAssertFalse(notes.contains { $0.hit.flowPart == .reply && $0.beat < 8 })
        let bridges = notes.filter { $0.hit.flowPart == .line }
        XCTAssertTrue((1...3).contains(bridges.count))
        for note in bridges {
            XCTAssertGreaterThan(note.beat, 3)
            XCTAssertGreaterThan(abs(note.beat - note.beat.rounded()), 0.33)
        }
        let quiet = play(FlowSettings(enabled: true, fill: 0.01, follow: false), input: stream)
        XCTAssertTrue(quiet.isEmpty)
    }

    func testHoldsHarmonicGroundAndGivesTheBassSpace() {
        for style in [FlowStyle.ripple, .cascade, .sway] {
            for lane in 0..<map.count {
                let settings = FlowSettings(enabled: true, style: style, fill: 1, follow: false, tails: false)
                let lead = map.pitch(lane)
                let notes = play(settings) { _ in [self.hit(lead, force: 0.85)] }
                let bass = notes.filter { $0.hit.flowPart == .bass }
                XCTAssertFalse(bass.isEmpty)
                let bars = bass.map { Int($0.beat / 4) }
                XCTAssertEqual(Set(bars).count, bars.count)
                for event in notes where event.hit.flowPart == .line {
                    if let root = bass.last(where: { $0.beat <= event.beat && event.beat - $0.beat < 3.8 }) {
                        let distance = Int(event.hit.pitch - root.hit.pitch)
                        XCTAssertGreaterThanOrEqual(
                            distance, 7, "\(style) bass \(root.hit.pitch), line \(event.hit.pitch)")
                    }
                    XCTAssertGreaterThanOrEqual(abs(Int(event.hit.pitch) - lead), 3)
                }
            }
        }
    }

    func testDuetDoesNotCutEveryPhraseIntoTicks() {
        let study = Bounce.duetStudy(piano: true, follow: true)
        var active = [Int: BeatEvent]()
        var longNotes = 0
        for event in study where event.hit.flowPart != nil {
            if event.kind == .on {
                let pitch = Int(event.hit.pitch)
                for note in active.values {
                    let delta = abs(pitch - Int(note.hit.pitch))
                    XCTAssertGreaterThanOrEqual(delta, 3)
                    XCTAssertFalse([1, 6, 11].contains(delta % 12))
                }
                active[event.hit.id] = event
            } else if let start = active.removeValue(forKey: event.hit.id), event.beat - start.beat >= 1 {
                longNotes += 1
            }
        }
        XCTAssertTrue(active.isEmpty)
        XCTAssertGreaterThan(longNotes, 8)
    }
}
