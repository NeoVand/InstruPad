import XCTest
@testable import Instrument

final class StrumPracticeTests: XCTestCase {
    func testChordAndDamperComparisonsArePlayableOnEveryScale() throws {
        for scale in Scale.allCases {
            let map = Keymap(root: 5, scale: scale, mode: .glide)
            for number in [0, 1, 4, 5] {
                let open = StrumPractice(chord: number, open: true).score(map)
                let closed = StrumPractice(chord: number, open: false).score(map)
                XCTAssertEqual(open.map(\.beat), closed.map(\.beat))
                XCTAssertEqual(open.map(\.hit.pitch), closed.map(\.hit.pitch))
                XCTAssertEqual(open.map(\.hit.pressure), closed.map(\.hit.pressure))
                var held = Set<Int>()
                for event in open {
                    XCTAssertGreaterThan(event.hit.id, 120_000_000)
                    if event.kind == .off { XCTAssertNotNil(held.remove(event.hit.id)) }
                    if event.kind == .on { XCTAssertTrue(held.insert(event.hit.id).inserted) }
                    if event.kind == .move { XCTAssertTrue(held.contains(event.hit.id)) }
                }
                XCTAssertTrue(held.isEmpty)
                let rings = open.compactMap(\.hit.ring)
                XCTAssertEqual(rings.count, 14)
                XCTAssertTrue(zip(rings, closed.compactMap(\.hit.ring)).allSatisfy { $0 > $1 })
                let keys = open.filter { $0.kind == .on && $0.hit.input == .chords }
                XCTAssertEqual(keys.map { Int($0.hit.pitch) }, number == 0 ? [] : map.chord(number - 1))
            }
        }
    }

    @MainActor func testHearingTheHarpLeavesTheSessionAndPitchModeAlone() throws {
        let studio = Studio()
        studio.loop.onSave = {}
        defer { studio.panic() }
        let map = studio.keymap
        let scene = studio.scene
        studio.listenToLesson(StrumPractice().score(map))
        XCTAssertTrue(studio.lessonAudio.playing)
        XCTAssertNotNil(studio.lessonAudio.contact)
        XCTAssertTrue(studio.hits.isEmpty)
        XCTAssertEqual(studio.keymap, map)
        XCTAssertEqual(studio.scene, scene)
        XCTAssertEqual(studio.loop.count, 0)
        studio.lessonAudio.stop()
        XCTAssertFalse(studio.lessonAudio.playing)
        XCTAssertNil(studio.lessonAudio.contact)
    }
}
