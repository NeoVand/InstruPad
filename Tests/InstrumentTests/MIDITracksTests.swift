import XCTest
@testable import Instrument

final class MIDITracksTests: XCTestCase {
    private let map = Keymap(root: 0, scale: .major)
    private func event(_ beat: Double, _ kind: BeatEvent.Kind, _ pitch: Double, id: Int = 1,
                       strike: UInt8? = nil, mode: PitchMode = .guided) -> BeatEvent {
        var source = map
        source.mode = mode
        let hit = Hit(id: id, pitch: pitch, velocity: 0.8, pressure: 0.35, slide: 0.4, x: 0.3,
                      layers: [Layer(18, 0.7)], source: source, strikes: strike, input: .pad)
        return BeatEvent(beat: beat, kind: kind, hit: hit)
    }

    private func file(_ events: [BeatEvent], mix: Double = 1) -> MIDIExport {
        MIDIExport(score: MIDIScore(takes: [.init(index: 0, level: 1, events: events)], map: map,
                                    bpm: 120, beats: 4, route: .slide, chords: mix, duet: mix))
    }

    func testGuidedStepsAreEditableButMPEKeepsOneHeldChannel() throws {
        var grip = event(1.5, .move, 64)
        grip.hit.neural = NeuralTone(values: .zero, speed: 0, area: 0, deep: 0, stretchCents: 180)
        let plan = try file([event(0, .on, 60), event(0.75, .move, 62, strike: 0),
                             event(1, .move, 64, strike: 1), grip, event(2.5, .off, 64)]).prepare()
        let notes = try XCTUnwrap(plan.parts.first).notes
        XCTAssertEqual(notes.map(\.pitch), [60, 62, 64])
        XCTAssertEqual(notes.map(\.start), [0, 720, 960])
        XCTAssertEqual(notes.map(\.end), [720, 960, 2400])
        let mpe = try SMFReader(plan.data(.mpe, route: .slide))
        let messages = try XCTUnwrap(mpe.tracks.first).messages
        XCTAssertEqual(messages.filter { $0.bytes[0] & 0xf0 == 0x90 }.count, 1)
        XCTAssertTrue(messages.contains { $0.tick == 1440 && $0.bytes[0] == 0xe1 })
    }

    func testFreeGlideRejectsFleetingStepsAndKeepsSettledLandingInTracks() throws {
        let timeline = [event(0, .on, 60), event(0.25, .move, 62), event(0.27, .move, 63.07),
                        event(0.31, .move, 63.61), event(0.36, .move, 64.12),
                        event(0.55, .move, 64.18), event(0.62, .move, 64.01), event(1, .off, 64)]
        let result = try file(timeline).prepare()
        XCTAssertEqual(result.parts.first?.notes.map(\.pitch), [60, 64])
        XCTAssertEqual(result.notes.count, 1)
        XCTAssertEqual(result.notes[0].moves.count, 6)
    }

    func testArpPortamentoExportsOneTargetPerGate() throws {
        let timeline = [event(0, .on, 58), event(0.02, .move, 59), event(0.15, .move, 65.1),
                        event(0.36, .move, 69), event(0.48, .off, 69)]
        var arp = timeline
        for i in arp.indices {
            arp[i].hit.arpeggiated = true
            arp[i].hit.input = .chords
        }
        let plan = try file(arp).prepare()
        XCTAssertEqual(plan.notes.first?.hit.pitch, 58)
        XCTAssertEqual(plan.parts.first?.name, "01 Arp")
        XCTAssertEqual(plan.parts.first?.notes.map(\.pitch), [69])
    }

    func testSubTickGatesAndRepeatsKeepAttacksButNeverRunPastTheLoop() throws {
        var repeatHit = event(2, .move, 60)
        repeatHit.hit.phrase = Phrasing(link: 0, repeated: true)
        let sequence = [event(0, .on, 60), repeatHit, event(3, .move, 64, strike: 1, mode: .snap),
                        event(3.75, .off, 64), event(3.9991, .on, 65), event(3.9992, .off, 65),
                        event(4, .on, 68), event(4, .off, 68)]
        let plan = try file(sequence).prepare()
        XCTAssertEqual(plan.notes.map(\.start), [0, 1920, 2880, 3839])
        XCTAssertEqual(plan.notes.map(\.end), [1920, 2880, 3600, 3840])
        for format in MIDIFormat.allCases {
            let read = try SMFReader(plan.data(format, route: .aftertouch))
            let tied = read.tracks[0].messages.filter { $0.tick == 1920 }.map { $0.bytes[0] & 0xf0 }
            XCTAssertEqual(tied.first, 0x80)
            XCTAssertEqual(tied.last, 0x90)
            XCTAssertEqual(read.ends, [3840, 3840])
        }
    }

    func testOriginalChordAttackOrderSurvivesReversedReleases() throws {
        let plan = try file([event(0, .on, 60, id: 7), event(0, .on, 67, id: 2),
                             event(0.5, .off, 67, id: 2), event(2, .off, 60, id: 7)]).prepare()
        XCTAssertEqual(plan.notes.map(\.hit.pitch), [60, 67])
        XCTAssertEqual(plan.notes.map(\.end), [1920, 480])
    }

    func testCoincidentAndOverlappingUnisonsKeepTheLastRelease() throws {
        var second = event(0, .on, 60, id: 2)
        second.hit.velocity = 1
        let plan = try file([event(0, .on, 60), second, event(1, .on, 60, id: 3),
                             event(2, .off, 60, id: 3), event(3, .off, 60, id: 2), event(3.5, .off, 60)]).prepare()
        let notes = try XCTUnwrap(plan.parts.first).notes
        XCTAssertEqual(notes.map(\.start), [0, 960])
        XCTAssertEqual(notes.map(\.end), [960, 3360])
        XCTAssertEqual(notes.first?.velocity, 127)
        XCTAssertEqual(plan.notes.count, 3)
    }

    func testLiftOnlyTheLeadOutOfAMixedTakeWithoutStealingItsExpression() throws {
        var timeline = [event(0, .on, 72), event(0.25, .on, 48, id: 2), event(0.5, .on, 36, id: 3),
                        event(0.6, .off, 36, id: 3), event(1, .move, 72.35),
                        event(1.5, .off, 48, id: 2), event(2, .off, 72)]
        for i in timeline.indices {
            if timeline[i].hit.id == 2 { timeline[i].hit.input = .chords }
            if timeline[i].hit.id == 3 { timeline[i].hit.flowPart = .rhythm }
        }
        let plan = try file(timeline).prepare()
        let original = try plan.data(.tracks, route: .slide)
        let selection = MIDISelection(route: .slide)
        let initial = selection.included(in: plan)
        XCTAssertEqual(initial, [.melody, .chords, .drums])
        selection.format = .mpe
        selection.toggle(.chords, in: plan)
        selection.toggle(.melody, in: plan)
        selection.toggle(.drums, in: plan)
        XCTAssertEqual(selection.included(in: plan), [.melody])
        let lead = plan.selecting(selection.included(in: plan))
        let midi = try SMFReader(lead.data(.mpe, route: .slide))
        let events = midi.tracks[0].messages
        XCTAssertEqual(events.filter { $0.bytes[0] & 0xf0 == 0x90 }.map { $0.bytes[1] }, [72])
        XCTAssertTrue(events.contains { $0.tick == 960 && $0.bytes[0] & 0xf0 == 0xe0 })
        selection.format = .tracks
        XCTAssertEqual(selection.included(in: plan), [.melody, .drums])
        selection.toggle(.melody, in: plan)
        let drums = plan.selecting(selection.included(in: plan))
        let kit = try SMFReader(drums.data(.tracks, route: .slide))
        XCTAssertEqual(kit.tracks.map(\.name), ["01 Drums"])
        XCTAssertThrowsError(try plan.selecting([]).data(.tracks, route: .slide))
        XCTAssertEqual(original, try plan.data(.tracks, route: .slide))
    }

    func testSilentReturnsAndDrumOnlySelectionNeverSaveAnEmptyFile() throws {
        var drum = [event(0, .on, 38), event(0.5, .off, 38)]
        for i in drum.indices {
            drum[i].hit.flowPart = .rhythm
            drum[i].hit.layers = [Layer(Drum.snare.rawValue, 0.55)]
        }
        let plan = try file(drum).prepare()
        XCTAssertTrue(plan.drums)
        XCTAssertFalse(plan.melodic)
        XCTAssertThrowsError(try plan.data(.mpe, route: .aftertouch))
        XCTAssertThrowsError(try file(drum, mix: 0).data(.tracks))
        var chords = drum
        for i in chords.indices {
            chords[i].hit.input = .chords
            chords[i].hit.flowPart = nil
        }
        XCTAssertThrowsError(try file(chords, mix: 0).data(.mpe))
        XCTAssertThrowsError(try file([]).data(.tracks))
    }
}
