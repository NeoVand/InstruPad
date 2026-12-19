import XCTest

@testable import Instrument

final class ChordAlignmentTests: XCTestCase {
    func testChordFingersFollowLitKeysThroughLegatoAndRelease() throws {
        let s = Studio()
        defer { s.panic() }
        s.keymap = Keymap(root: 0, scale: .majorPent)
        s.splitOctaves = true
        let a = PlayingKeys.chords[0], b = PlayingKeys.chords[5]
        var original = Set<Int>()
        for (code, down, count) in [(a, true, 3), (b, true, 4), (b, false, 3), (a, false, 0)] {
            s.playKey(code, down: down)
            let hits = Array(s.hits.values)
            XCTAssertEqual(hits.count, count)
            if code == a && down { original = Set(hits.map(\.id)) }
            if code == b { XCTAssertFalse(original.isDisjoint(with: hits.map(\.id))) }
            for hit in hits {
                let lane = try XCTUnwrap(s.keymap.chordLane(for: Int(hit.pitch)))
                XCTAssertEqual(hit.x, s.keymap.center(lane))
                XCTAssertTrue((0.31...0.42).contains(hit.displayY(split: true)))
            }
            let fingers = Set(hits.map { s.keymap.index($0.x) })
            let lower = LaneSignal.read(s.keymap, hits, upperRow: false)
            XCTAssertEqual(Set(lower.indices.filter { lower[$0].on }), fingers)
            XCTAssertEqual(lower.compactMap(\.activePitch).sorted(), hits.map { Int($0.pitch) }.sorted())
            XCTAssertTrue(LaneSignal.read(s.keymap, hits, upperRow: true).allSatisfy { !$0.on })
            XCTAssertTrue(lower.allSatisfy { $0.bend == 0 })
        }
    }

    @MainActor func testHeldChordAndLightRailFollowTheVisibleOctaveWithoutRetuning() {
        let s = Studio()
        defer { s.panic() }
        s.keymap = Keymap(root: 0, scale: .lydian)
        s.playKey(PlayingKeys.chords[0], down: true)
        let pitches = s.hits.values.map(\.soundingPitch).sorted()
        let lights = ConsoleLights()
        for octave in [-2, -1, 0, 1, 2] {
            s.keymap.octave = octave
            let notes = s.surfaceNotes
            let lanes = LaneSignal.read(s.keymap, notes)
            let lit = lanes.indices.filter { lanes[$0].on }.map(s.keymap.center)
            XCTAssertEqual(notes.map(\.soundingPitch).sorted(), pitches)
            XCTAssertEqual(notes.map(\.x).sorted(), lit)
            lights.sample(s, at: Double(octave + 3))
            XCTAssertEqual(lights.points.map(\.x).sorted(), lit)
        }
    }

    func testEachVoicedToneLightsOnlyItsNearestMatchingOctave() {
        for scale in Scale.allCases {
            for root in 0..<12 {
                let map = Keymap(root: root, scale: scale)
                var chord: [Int] = []
                for i in PlayingKeys.chords.indices {
                    chord = map.chord(i, after: chord)
                    for pitch in chord {
                        let matches = (0..<map.count).filter { map.pitch($0) % 12 == pitch % 12 }
                        let expected = matches.min { abs(map.pitch($0) - pitch) < abs(map.pitch($1) - pitch) }
                        let hit = Hit(id: 1, pitch: Double(pitch), velocity: 0.6, pressure: 0.43,
                            slide: 0.36, x: 0.99, layers: [], input: .chords)
                        let lanes = LaneSignal.read(map, [hit])
                        XCTAssertEqual(map.chordLane(for: pitch), expected)
                        XCTAssertEqual(hit.projected(on: map)?.x, expected.map(map.center))
                        XCTAssertEqual(lanes.indices.filter { lanes[$0].on }, expected.map { [$0] } ?? [])
                        if let expected { XCTAssertEqual(lanes[expected].labelPitch, pitch) }
                        // The missing twelfth chromatic degree must never light a different note.
                        if expected == nil { XCTAssertEqual(scale, .chromatic) }
                    }
                }
            }
        }
    }

    func testPadSharingAFoldedBassLaneKeepsItsOwnOctaveRegardlessOfOrder() {
        let map = Keymap(root: 0, scale: .major)
        let bass = Hit(id: 1, pitch: 36, velocity: 0.6, pressure: 0.43, slide: 0.36,
            x: map.center(0), layers: [], input: .chords)
        let pad = Hit(id: 2, pitch: 48, velocity: 0.5, pressure: 0.6, slide: 0.4,
            x: map.center(0), layers: [], input: .pad)
        XCTAssertEqual(LaneSignal.read(map, [bass])[0].labelPitch, 36)
        for hits in [[pad, bass], [bass, pad], [pad], []] {
            let lane = LaneSignal.read(map, hits)[0]
            XCTAssertEqual(lane.labelPitch, 48)
            XCTAssertEqual(lane.on, !hits.isEmpty)
        }
    }

    func testLegacyTakeUsesRevoicedPitchWithoutMovingPhysicalTouches() throws {
        let source = Keymap(root: 0, scale: .majorPent)
        let map = Keymap(root: 2, scale: .major)
        // A pre-fix G3 recorded at the G4 column, without explicit input metadata.
        let old = Hit(id: 2, pitch: 55, velocity: 0.6, pressure: 0.43,
            slide: 0.42, x: source.center(8), layers: [], source: source)
        let s = Studio()
        s.loop.load([[BeatEvent(beat: 0, kind: .on, hit: old), BeatEvent(beat: 1, kind: .off, hit: old)]], persist: false)
        s.loop.revoice(map)
        var replay = try XCTUnwrap(s.loop.score.first?.hit)
        let visual = try XCTUnwrap(replay.projected(on: map))
        XCTAssertEqual(visual.x, map.center(4))
        XCTAssertEqual(visual.soundingPitch, 57)
        XCTAssertEqual(visual.slide, old.slide)
        XCTAssertEqual(s.loop.snapshot().first?.first?.hit.x, old.x)
        replay.input = .pad
        replay.x = 0.27
        XCTAssertEqual(replay.projected(on: map)?.x, 0.27)
    }
}
