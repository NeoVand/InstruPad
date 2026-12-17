import XCTest

@testable import Instrument

final class HarmonyTests: XCTestCase {
    func testGuidedLanesHoldAtEdgesAndReleaseIntoRuns() {
        let map = Keymap()
        XCTAssertEqual(map.mode, .guided)
        var guide = NoteGuide(origin: map.center(2), map: map)
        func lane(_ position: Double, _ time: Double) -> Double {
            guide.update(x: position / Double(map.count), map: map, free: false, time: time)
        }
        XCTAssertEqual(lane(3.09, 1.00), Double(map.pitch(2)))
        XCTAssertEqual(lane(2.92, 1.02), Double(map.pitch(2)))
        XCTAssertEqual(lane(3.20, 1.04), Double(map.pitch(3)))
        XCTAssertEqual(lane(2.90, 1.06), Double(map.pitch(3)))
        XCTAssertEqual(lane(4.08, 1.09), Double(map.pitch(4)))
        XCTAssertEqual(lane(5.08, 1.50), Double(map.pitch(4)))
        XCTAssertEqual(lane(3.79, 1.55), Double(map.pitch(3)))
        XCTAssertEqual(lane(3.79, 8.00), Double(map.pitch(3)))
    }

    func testGuidedSwipesRunThroughEveryNoteOfEveryScale() {
        for scale in Scale.allCases {
            let map = Keymap(scale: scale)
            var guide = NoteGuide(origin: 0, map: map)
            var pitches: [Double] = []
            for i in 0...300 {
                let note = guide.update(x: Double(i) / 300, map: map, free: false, time: Double(i) / 120)
                if pitches.last != note { pitches.append(note) }
            }
            XCTAssertEqual(pitches, (0..<map.count).map { Double(map.pitch($0)) })
        }
    }

    func testBendOverrideAndExpressiveModes() {
        let map = Keymap()
        let origin = map.center(0)
        let x = origin + 0.25 / Double(map.count)
        var guide = NoteGuide(origin: origin, map: map)
        let start = Double(map.pitch(0))
        XCTAssertEqual(guide.update(x: x, map: map, free: true, time: 1), start + 0.5, accuracy: 1e-7)
        XCTAssertEqual(guide.update(x: x, map: map, free: false, time: 2), start)
        var glide = map
        glide.mode = .glide
        let bent = guide.update(x: x, map: glide, free: false, time: 3)
        XCTAssertGreaterThan(bent, start)
        XCTAssertLessThan(bent, start + 0.5)
        glide.mode = .snap
        XCTAssertEqual(
            guide.update(x: 1.01 / Double(map.count), map: glide, free: false, time: 4),
            Double(map.pitch(1)))
    }

    func testAllSevenChordsAreInKeyAndWellSpaced() {
        for scale in Scale.allCases {
            for root in 0...11 {
                let map = Keymap(root: root, scale: scale)
                var last: [Int] = []
                var shapes = Set<Set<Int>>()
                for i in [0, 3, 4, 5, 1, 6, 2] {
                    let chord = map.chord(i, after: last)
                    XCTAssertTrue((3...4).contains(chord.count))
                    XCTAssertTrue(chord.allSatisfy { (0...127).contains($0) })
                    XCTAssertTrue(zip(chord, chord.dropFirst()).allSatisfy { $1 - $0 >= 2 })
                    let tones = Set(chord.map { ($0 - root) % 12 })
                    XCTAssertEqual(chord.count, tones.count)
                    XCTAssertTrue(tones.isSubset(of: scale.steps))
                    XCTAssertTrue(tones.contains((map.pitch(i) - root) % 12))
                    shapes.insert(tones)
                    last = chord
                }
                XCTAssertEqual(shapes.count, 7, "\(scale)")
            }
        }
    }

    func testVoiceLeadingReducesTotalMotionAcrossAProgression() {
        let map = Keymap(root: 0, scale: .major)
        var previous = map.chord(0)
        var fixed = previous
        var ledMovement = 0
        var fixedMovement = 0
        for index in [3, 4, 5, 1, 6, 2, 0] {
            let led = map.chord(index, after: previous)
            let plain = map.chord(index)
            ledMovement += zip(led, previous).map { abs($0 - $1) }.reduce(0, +)
            fixedMovement += zip(plain, fixed).map { abs($0 - $1) }.reduce(0, +)
            previous = led
            fixed = plain
        }
        XCTAssertLessThan(ledMovement, fixedMovement)
    }

    func testLoopAdaptationPreservesDegreeAndRecordedOctave() {
        let recorded = Keymap(root: 0, octave: 1, scale: .major)
        var target = recorded
        target.octave = -1
        XCTAssertEqual(target.adapt(64.25, from: recorded), 64.25)
        target.root = 2
        target.scale = .minor
        XCTAssertEqual(target.adapt(64, from: recorded), 65)
        XCTAssertEqual(target.adapt(52, from: recorded), 53)
        target.mode = .free
        XCTAssertEqual(target.adapt(64.25, from: recorded), 65.5)
        target.scale = .majorPent
        XCTAssertEqual(target.adapt(67, from: recorded), 69)
    }

    func testLoopAdaptationKeepsScaleAndContourAcrossDifferentSizes() {
        for source in Scale.allCases {
            for scale in Scale.allCases {
                let recorded = Keymap(root: 0, scale: source)
                let target = Keymap(root: 11, scale: scale)
                let result = (0...source.steps.count).map { target.adapt(Double(recorded.pitch($0)), from: recorded) }
                XCTAssertEqual(result, result.sorted())
                for (degree, pitch) in result.enumerated() {
                    XCTAssertEqual(pitch, pitch.rounded())
                    XCTAssertTrue(scale.steps.contains((Int(pitch) - target.root) % 12))
                    if source.steps.count == scale.steps.count {
                        XCTAssertEqual(pitch, Double(target.pitch(degree)))
                    }
                }
            }
        }
    }
}
