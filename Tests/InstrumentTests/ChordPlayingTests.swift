import XCTest

@testable import Instrument

final class ChordPlayingTests: XCTestCase {
    func testLegatoRetainsCommonTonesAcrossTriadAndExtensionAndRecordsTheTrim() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        s.select(.silk)
        s.loop.toggleRecord()
        let first = PlayingKeys.chords[0], second = PlayingKeys.chords[5]
        s.playKey(first, down: true)
        let triad = Dictionary(uniqueKeysWithValues: s.hits.values.map { ($0.pitch, $0.id) })
        XCTAssertEqual(triad.count, 3)
        XCTAssertTrue(s.hits.values.allSatisfy { $0.chordLevel == 1 })

        s.playKey(second, down: true)
        let extended = Dictionary(uniqueKeysWithValues: s.hits.values.map { ($0.pitch, $0.id) })
        XCTAssertEqual(extended.count, 4)
        let common = Set(extended.keys).intersection(triad.keys)
        XCTAssertFalse(common.isEmpty)
        for pitch in common { XCTAssertEqual(extended[pitch], triad[pitch]) }
        XCTAssertTrue(s.hits.values.allSatisfy { $0.chordLevel == sqrt(0.75) })
        s.scene.layers[1].gain = 0.28
        XCTAssertTrue(s.hits.values.allSatisfy { $0.layers[1].gain == 0.28 && $0.chordLevel == sqrt(0.75) })

        s.playKey(second, down: false)
        XCTAssertEqual(Set(s.hits.values.map(\.pitch)), Set(triad.keys))
        XCTAssertTrue(s.hits.values.allSatisfy { $0.chordLevel == 1 })
        s.playKey(first, down: false)
        s.loop.stop()
        let take = try XCTUnwrap(s.loop.snapshot().first)
        for pitch in common {
            let events = take.filter { $0.hit.pitch == pitch }
            XCTAssertEqual(events.filter { $0.kind == .on }.count, 1)
            XCTAssertEqual(events.filter { $0.kind == .off }.count, 1)
            let changes = events.filter { $0.kind == .move && $0.previous == nil }
            XCTAssertEqual(changes.compactMap { $0.hit.chordLevel }, [sqrt(0.75), 1])
        }
    }

    func testStalePointerReleaseDoesNotInterfereWithANewerChord() {
        let s = Studio()
        let a = PlayingKeys.chords[0], b = PlayingKeys.chords[2]
        s.playKey(a, down: true, pointer: true)
        s.playKey(b, down: true)
        let sounding = Set(s.hits.values.map(\.id))
        s.playKey(a, down: false, pointer: true)
        XCTAssertEqual(Set(s.hits.values.map(\.id)), sounding)
        s.playKey(b, down: false)
        XCTAssertTrue(s.hits.isEmpty)
        s.playKey(a, down: true)
        s.panic()
        s.playKey(b, down: true)
        s.playKey(b, down: false)
        XCTAssertTrue(s.hits.isEmpty)
    }

    func testSilentChordCanSteerDepthAndBeMixedInWithoutReplacingThePlayer() throws {
        let s = Studio()
        defer { s.panic() }
        var scene = Scene.silk
        for i in scene.layers.indices { scene.layers[i].route = .melody }
        s.select(scene)
        s.touches([PadFinger(id: 1, x: 0.5, y: 0.5, pressure: 0.74, deepPress: 1, pressureStage: 2)])
        let player = try XCTUnwrap(s.hits[.finger(1)])
        let key = PlayingKeys.chords[1]
        s.playKey(key, down: true)
        let silent = s.hits.values.filter { $0.input == .chords }
        XCTAssertEqual(silent.count, 4)
        XCTAssertTrue(silent.allSatisfy { $0.layerGains == .zero })
        let pair = try XCTUnwrap(s.hits[.finger(1)]?.neural?.click?.harmony)
        let allowed = Set(silent.map { Int($0.pitch) % 12 })
        XCTAssertTrue(allowed.contains(pair.bow % 12))
        XCTAssertTrue(allowed.contains(pair.wind % 12))
        s.scene.layers[1].route = .chords
        let active = s.hits.values.filter { $0.input == .chords }
        XCTAssertEqual(Set(active.map(\.id)), Set(silent.map(\.id)))
        XCTAssertTrue(active.allSatisfy { $0.layerGains[1] > 0 })
        XCTAssertEqual(s.hits[.finger(1)]?.id, player.id)
    }

    func testPedalHoldsOneChordAndKeepsMelodyAndMixerIndependent() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        s.select(.silk)
        s.loop.toggleRecord()
        s.sustain = true
        let melody = PlayingKeys.notes[3], first = PlayingKeys.chords[0], second = PlayingKeys.chords[1]
        s.playKey(melody, down: true)
        s.playKey(melody, down: false)
        s.playKey(first, down: true)
        let oldIDs = Set(s.hits.values.map(\.id))
        s.playKey(first, down: false)
        s.scene.layers[1].gain = 0.21
        s.playKey(second, down: true)
        s.playKey(second, down: false)
        s.sustain = false
        s.loop.stop()
        let take = try XCTUnwrap(s.loop.snapshot().first)
        let edited = take.filter { $0.kind == .move && $0.hit.layers[1].gain == 0.21 }
        XCTAssertEqual(Set(edited.filter { $0.hit.input == .chords }.map { $0.hit.id }), oldIDs)
        let entering = try XCTUnwrap(take.firstIndex {
            $0.kind == .on && $0.hit.input == .chords && !oldIDs.contains($0.hit.id)
        })
        let released = take.prefix(entering).filter { $0.kind == .off }
        XCTAssertEqual(Set(released.map { $0.hit.id }), oldIDs)
        XCTAssertEqual(take.filter { $0.kind == .on }.count, take.filter { $0.kind == .off }.count)
    }

    func testPedaledTouchFollowsFaderWithoutAttackingReplacementPatch() throws {
        var hand = HandEngine()
        hand.config.pedal = true
        hand.config.layers = [Layer(0, 0.85)]
        let start = hand.frame([PadFinger(id: 1, x: 0.2, y: 0.4, pressure: 0.6)], at: 1)
        let id = try XCTUnwrap(start.first?.hit.id)
        _ = hand.frame([], at: 1.1)
        var next = hand.config
        next.layers[0].gain = 0.12
        let edit = try XCTUnwrap(hand.remix(next).first)
        XCTAssertEqual(edit.kind, .move)
        XCTAssertEqual(edit.hit.id, id)
        XCTAssertEqual(edit.hit.layers[0].gain, 0.12)
        next.layers[0].patch = 1
        let replacement = try XCTUnwrap(hand.remix(next).first)
        XCTAssertFalse(replacement.hit.layers[0].enabled)
        XCTAssertEqual(hand.lift().first?.hit.id, id)
    }
}
