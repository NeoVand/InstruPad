import XCTest

@testable import Instrument

final class ExpressionStudyTests: XCTestCase {
    private let beatsPerSecond = 84.0 / 60
    private let map = Keymap()

    func testStudyIsRepeatableAndEveryGestureStaysInOneLane() throws {
        let score = Bounce.expressionStudy()
        let repeatTake = Bounce.expressionStudy()
        XCTAssertEqual(score.map(\.beat), repeatTake.map(\.beat))
        XCTAssertEqual(score.map(\.hit.pitch), repeatTake.map(\.hit.pitch))
        XCTAssertEqual(score.map(\.hit.pressure), repeatTake.map(\.hit.pressure))
        XCTAssertEqual(score.first?.beat, 0)
        let finalBeat = try XCTUnwrap(score.last?.beat)
        XCTAssertTrue((15..<16).contains(finalBeat))
        XCTAssertTrue((10...14).contains(finalBeat / beatsPerSecond))

        var live = [Int: Int]()
        var maximum = 0
        var beat = 0.0
        for event in score {
            XCTAssertGreaterThanOrEqual(event.beat, beat)
            beat = event.beat
            let hit = event.hit
            let lane = map.index(hit.x)
            XCTAssertEqual(hit.pitch, Double(map.pitch(lane)))
            XCTAssertLessThan(abs(hit.x - map.center(lane)), 0.25 / Double(map.count))
            XCTAssertEqual(hit.layers.filter(\.enabled).map(\.patch), [16])
            XCTAssertEqual(hit.neural?.color.mix, 1)
            XCTAssertTrue([hit.x, hit.slide, hit.pressure].allSatisfy { (0...1).contains($0) })
            switch event.kind {
            case .on: XCTAssertNil(live.updateValue(lane, forKey: hit.id))
            case .move: XCTAssertEqual(live[hit.id], lane)
            case .off: XCTAssertEqual(live.removeValue(forKey: hit.id), lane)
            }
            maximum = max(maximum, live.count)
        }
        XCTAssertTrue(live.isEmpty)
        XCTAssertTrue((2...4).contains(maximum))
    }

    func testOpeningPressIsStationaryAndHeldAtFullLoadForTwoSeconds() throws {
        let first = Bounce.expressionStudy().filter { $0.beat < 4.45 }
        XCTAssertEqual(Set(first.map(\.hit.id)).count, 1)
        XCTAssertEqual(Set(first.map(\.hit.x)).count, 1)
        XCTAssertEqual(Set(first.map(\.hit.slide)).count, 1)
        XCTAssertLessThan(try XCTUnwrap(first.first?.hit.pressure), 0.2)
        let full = first.filter { $0.hit.pressure >= 0.99 }
        let start = try XCTUnwrap(full.first?.beat)
        let end = try XCTUnwrap(full.last?.beat)
        XCTAssertGreaterThan(start, 1)
        XCTAssertGreaterThanOrEqual((end - start) / beatsPerSecond, 2)
        for (a, b) in zip(first, first.dropFirst()) {
            XCTAssertLessThanOrEqual((b.beat - a.beat) / beatsPerSecond, 1.0 / 120)
            if b.beat <= start { XCTAssertGreaterThanOrEqual(b.hit.pressure, a.hit.pressure) }
        }
    }

    func testShakingSpeedsUpAndPressureRhythmIsIndependentOfPosition() {
        let score = Bounce.expressionStudy()
        func crossings(_ values: [Double], threshold: Double) -> Int {
            zip(values, values.dropFirst()).filter { $0 < threshold && $1 >= threshold }.count
        }
        let shake = score.filter { (6.0..<8.34).contains($0.beat) }
        let early = shake.filter { $0.beat < 7.17 }.map(\.hit.x)
        let late = shake.filter { $0.beat >= 7.17 }.map(\.hit.x)
        let middle = map.center(9)
        XCTAssertEqual(Set(shake.map(\.hit.pressure)).count, 1)
        XCTAssertEqual(Set(shake.map(\.hit.slide)).count, 1)
        XCTAssertGreaterThanOrEqual(crossings(early, threshold: middle), 2)
        XCTAssertGreaterThan(crossings(late, threshold: middle), crossings(early, threshold: middle))
        let pulses = score.filter { (9.98..<12.47).contains($0.beat) }
        XCTAssertEqual(Set(pulses.map(\.hit.x)).count, 1)
        XCTAssertEqual(Set(pulses.map(\.hit.slide)).count, 1)
        XCTAssertEqual(crossings(pulses.map(\.hit.pressure), threshold: 0.6), 5)
        let ending = score.filter { (13.51..<15.50).contains($0.beat) && $0.hit.pitch == 62 }
        XCTAssertGreaterThanOrEqual(crossings(ending.map(\.hit.slide), threshold: 0.46), 7)
    }
}
