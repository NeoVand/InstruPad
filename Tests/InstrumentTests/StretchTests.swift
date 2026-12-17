import Foundation
import XCTest

@testable import Instrument

final class StretchTests: XCTestCase {
    func testSharedClickBendsOnlyTheFingerThatLeanedIn() throws {
        var hand = HandEngine()
        let resting = PadFinger(id: 1, x: 0.2, y: 0.4, pressure: 0.82)
        var thumb = resting
        thumb.pressureStage = 2
        thumb.deepPress = 1
        _ = hand.frame([resting, finger(0.5, load: 0.36, stage: 0)], at: 1)
        let note = try XCTUnwrap(hand.active[4])
        _ = hand.frame([finger(0.5), thumb], at: 1.03)
        XCTAssertNil(hand.active[1]?.neural?.stretchCents)
        XCTAssertEqual(hand.active[4]?.neural?.stretchCents, 0)
        _ = hand.frame([thumb, finger(0.62)], at: 1.10)
        XCTAssertEqual(hand.active[4]?.neural?.stretchCents, 0)
        for n in 1...24 {
            _ = hand.frame([thumb, finger(0.62)], at: 1.10 + Double(n) / 120)
        }
        let bent = try XCTUnwrap(hand.active[4])
        XCTAssertEqual(bent.id, note.id)
        XCTAssertEqual(bent.pitch, note.pitch)
        XCTAssertNil(bent.strikes)
        XCTAssertGreaterThan(bent.soundingPitch - note.pitch, 1)
        // Lifting the original owner must not silently reassign a held click.
        _ = hand.frame([thumb], at: 1.33)
        XCTAssertNil(hand.active[1]?.neural?.stretchCents)
        _ = hand.frame([resting], at: 1.38)
        _ = hand.frame([thumb], at: 1.40)
        XCTAssertEqual(hand.active[1]?.neural?.stretchCents, 0)
    }

    func testNextClickOnAnotherFingerDoesNotRearmALightenedBend() throws {
        var hand = HandEngine()
        _ = hand.frame([finger(0.5)], at: 1)
        _ = hand.frame([finger(0.61)], at: 1.08)
        _ = hand.frame([finger(0.61)], at: 1.26)
        _ = hand.frame([finger(0.61, load: 0.40, stage: 0)], at: 1.32)
        XCTAssertGreaterThan(try XCTUnwrap(hand.active[4]?.neural?.stretchCents), 0)
        let second = PadFinger(id: 9, x: 0.85, y: 0.45, pressure: 0.94, deepPress: 1, pressureStage: 2)
        _ = hand.frame([finger(0.5, load: 0.39), second], at: 1.4)
        XCTAssertEqual(hand.active[9]?.neural?.stretchCents, 0)
        XCTAssertNil(hand.active[4]?.neural?.stretchCents)
        _ = hand.frame([finger(0.59, load: 0.45), second], at: 1.52)
        _ = hand.frame([finger(0.64, load: 0.49), second], at: 1.65)
        XCTAssertNil(hand.active[4]?.neural?.stretchCents)
    }

    private func finger(
        _ x: Double, load: Double = 0.76, area: Double = 0.4, stage: Int = 2
    ) -> PadFinger {
        PadFinger(
            id: 4, x: x, y: 0.53, pressure: load, area: area, deepPress: stage >= 2 ? 1 : 0.3, pressureStage: stage)
    }

    func testReleasingBeforeThePullCancelsTheAnchor() {
        var tracker = StretchTracker()
        XCTAssertEqual(tracker.update(finger(0.4, stage: 1), at: 0, limit: 200, eligible: true), 0)
        XCTAssertFalse(tracker.locked)
        XCTAssertEqual(tracker.update(finger(0.4), at: 0.1, limit: 200, eligible: false), 0)
        XCTAssertFalse(tracker.locked)
        XCTAssertEqual(tracker.update(finger(0.4), at: 0.2, limit: 0, eligible: true), 0)
        XCTAssertFalse(tracker.locked)
        XCTAssertEqual(tracker.update(finger(0.5), at: 0.3, limit: 200, eligible: true), 0)
        XCTAssertTrue(tracker.locked)
        XCTAssertEqual(tracker.update(finger(0.54), at: 0.31, limit: 200, eligible: true), 0)
        XCTAssertEqual(tracker.update(finger(0.55, stage: 1), at: 0.33, limit: 200, eligible: true), 0)
        XCTAssertFalse(tracker.locked)
        XCTAssertEqual(tracker.update(finger(0.68, stage: 1), at: 0.50, limit: 200, eligible: true), 0)
    }

    func testEngagedPullCanRelaxAndReturnToCenterThenRequiresANewClick() {
        var tracker = StretchTracker()
        func move(_ x: Double, _ t: Double, stage: Int = 2, load: Double = 0.76) -> Double {
            tracker.update(finger(x, load: load, stage: stage), at: t, limit: 200, eligible: true)
        }
        XCTAssertEqual(move(0.5, 0), 0)
        XCTAssertEqual(move(0.61, 0.1), 0)
        let pressed = move(0.61, 0.35)
        let relaxed = move(0.61, 0.55, stage: 1, load: 0.42)
        XCTAssertGreaterThan(relaxed, 50)
        XCTAssertGreaterThan(pressed, relaxed + 20)
        XCTAssertTrue(tracker.locked)
        XCTAssertEqual(move(0.5, 0.7, stage: 1), 0)
        XCTAssertFalse(tracker.locked)
        XCTAssertEqual(move(0.4, 0.8, stage: 1), 0)
        XCTAssertEqual(move(0.4, 0.9), 0)
        XCTAssertEqual(move(0.27, 1), 0)
        XCTAssertLessThan(move(0.27, 1.2), -100)
        XCTAssertEqual(tracker.update(finger(0.27), at: 1.3, limit: 200, eligible: false), 0)
        XCTAssertFalse(tracker.locked)
    }

    func testDeepClickIgnoresSmallMotionQuickShakesAndSingleFrameSpikes() {
        for rate in [60, 120, 240] {
            var tracker = StretchTracker()
            for i in 0...rate * 3 {
                let t = Double(i) / Double(rate)
                let offset: Double
                if t <= 1 {
                    offset = 0.025 * sin(4 * .pi * t)
                } else if t <= 2 {
                    offset = 0.042 * sin(18 * .pi * t)
                } else {
                    offset = i % 6 == 2 ? 0.2 : 0
                }
                let value = tracker.update(finger(0.5 + offset), at: t, limit: 200, eligible: true)
                XCTAssertEqual(value, 0, "Unexpected bend at \(t) s, \(rate) Hz")
                XCTAssertTrue(tracker.locked)
            }
        }
    }

    func testFastAndSlowPullsAcrossSensorCadences() {
        for rate in [60, 120, 240] {
            var fast = StretchTracker()
            var slow = StretchTracker()
            var last = 0.0
            for i in 0...rate {
                let t = Double(i) / Double(rate)
                let abrupt = fast.update(finger(i == 0 ? 0.5 : 0.70), at: t, limit: 200, eligible: true)
                let steady = slow.update(finger(0.5 + 0.20 * t), at: t, limit: 200, eligible: true)
                XCTAssertLessThanOrEqual(abrupt - last, 200 / (0.160 * Double(rate)) + 1e-6)
                if t <= 0.048 { XCTAssertEqual(abrupt, 0) }
                if t == 0.10 { XCTAssertEqual(abrupt, 65, accuracy: 4) }
                if t == 0.25 {
                    XCTAssertGreaterThan(abrupt, 195)
                    XCTAssertGreaterThan(steady, 5)
                    XCTAssertLessThan(steady, 18)
                }
                if t == 0.5 { XCTAssertEqual(steady, 85, accuracy: 10) }
                if t == 1 { XCTAssertGreaterThan(steady, 198) }
                last = abrupt
            }
        }
    }

    func testBendRejectsJitterAndHasSymmetricBoundedTravel() {
        var right = StretchTracker()
        var left = StretchTracker()
        var previous = 0.0
        for i in 0...200 {
            let x = Double(i) / 1000
            let time = Double(i) / 120
            let a = right.update(finger(0.5 + x), at: time, limit: 200, eligible: true)
            let b = left.update(finger(0.5 - x), at: time, limit: 200, eligible: true)
            if i <= 25 { XCTAssertEqual(a, 0) }
            XCTAssertEqual(a, -b, accuracy: 0.00001)
            XCTAssertGreaterThanOrEqual(a, previous)
            XCTAssertLessThanOrEqual(a, 200)
            previous = a
        }
        XCTAssertGreaterThan(previous, 190)
        XCTAssertEqual(right.update(finger(0.5), at: 2, limit: 200, eligible: true), 0)
    }

    func testGainLearnsNonlinearPressureAndAreaExtension() {
        func gain(_ load: Double, area: Double = 0) -> Double {
            StretchTracker.predict(click: 0.75, load: load, deep: 0.8, areaChange: area, travel: 0.32)
        }
        let middle = gain(0.75) - gain(0.50)
        XCTAssertGreaterThan(middle, 2 * (gain(0.35) - gain(0.10)))
        XCTAssertGreaterThan(gain(0.7, area: 0.25), gain(0.7, area: -0.25) + 0.05)
        for i in 1...100 {
            XCTAssertGreaterThanOrEqual(gain(Double(i) / 100), gain(Double(i - 1) / 100))
        }
    }

    func testRuntimeMatchesTrainingReference() throws {
        struct Report: Decodable {
            let referenceInput: [Double]
            let referenceGain: Double
        }
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tools/Neural/stretch_validation.json")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let report = try decoder.decode(Report.self, from: Data(contentsOf: url))
        let v = report.referenceInput
        guard v.count == 5 else { return XCTFail("Incorrect number of stretch features") }
        let prediction = StretchTracker.predict(
            click: (1 - v[0]) / 2, load: (1 + v[1]) / 2, deep: (1 + v[2]) / 2,
            areaChange: v[3] / 2, travel: (1 + v[4]) / 2)
        XCTAssertEqual(prediction, report.referenceGain, accuracy: 1e-8)
    }
}
