import XCTest

@testable import Instrument

final class AftertouchTests: XCTestCase {
    func testPressureAndAftertouchSeparateEvenAboveFullVolume() throws {
        var hand = HandEngine()
        hand.config.pressureCurve = .init(light: 0, full: 0.7, sensitivity: 0.65)
        var lead = PadFinger(id: 1, x: 0.2, y: 0.8, pressure: 0.34)
        let bass = PadFinger(id: 2, x: 0.6, y: 0.4, pressure: 0.46)
        _ = hand.frame([lead, bass], at: 0)
        let initial = try XCTUnwrap(hand.active[1])
        let resting = try XCTUnwrap(hand.active[2]).mpeExpression(route: .aftertouch)
        var travel = Set<Int>()
        for i in 1...170 {
            lead.pressure = min(0.90, 0.34 + Double(i) / 240)
            let events = hand.frame([lead, bass], at: Double(i) / 120)
            XCTAssertTrue(events.allSatisfy { $0.kind == .move && $0.hit.strikes == nil })
            let note = try XCTUnwrap(hand.active[1])
            let other = try XCTUnwrap(hand.active[2]).mpeExpression(route: .aftertouch)
            XCTAssertEqual(note.id, initial.id)
            XCTAssertEqual(note.velocity, initial.velocity)
            XCTAssertEqual(note.soundingPitch, initial.pitch)
            XCTAssertEqual(other.pressure, resting.pressure)
            XCTAssertEqual(other.timbre, 0)
            let expression = note.mpeExpression(route: .aftertouch)
            XCTAssertEqual(expression.timbre, Double(try XCTUnwrap(note.neural?.color.aftertouch)))
            XCTAssertEqual(note.mpeExpression(route: .slide).timbre, lead.y)
            if lead.pressure <= 0.50 { XCTAssertEqual(expression.timbre, 0) }
            if lead.pressure > 0.70 {
                XCTAssertEqual(expression.pressure, 1, accuracy: 1e-6)
                travel.insert(Int((expression.timbre * 127).rounded()))
            }
        }
        XCTAssertGreaterThan(travel.count, 26)
        XCTAssertTrue(travel.contains(127))
    }

    func testTwoFingersCanLeanAtOnceAndEaseOffIndependently() throws {
        var hand = HandEngine()
        hand.config.settings.enabled = false
        for i in 0...100 {
            let a = PadFinger(id: 1, x: 0.1, y: 0.2, pressure: i < 50 ? 0.90 : 0.33)
            let b = PadFinger(id: 2, x: 0.9, y: 0.2, pressure: 0.68)
            _ = hand.frame([a, b], at: Double(i) / 120)
            let aDepth = try XCTUnwrap(hand.active[1]?.neural?.aftertouch)
            let bDepth = try XCTUnwrap(hand.active[2]?.neural?.aftertouch)
            if i == 0 { XCTAssertEqual(aDepth, 0) }
            if i == 1 { XCTAssertTrue((0.20...0.40).contains(aDepth)) }
            if i == 45 || i == 100 {
                XCTAssertEqual(aDepth, i == 45 ? 1 : 0, accuracy: 0.001)
                XCTAssertEqual(bDepth, 0.5, accuracy: 0.001)
            }
        }
        _ = hand.frame([], at: 1)
        _ = hand.frame([PadFinger(id: 2, x: 0.9, y: 0.2, pressure: 0.94)], at: 1.01)
        XCTAssertEqual(hand.active[2]?.neural?.aftertouch, 0)
    }

    func testSharedPressureOnlyReachesOneAftertouchEnvelope() throws {
        var pad = PadExpression(enhanced: true)
        var hand = HandEngine()
        let a = PadFinger(id: 1, x: 0.1, y: 0.2, pressure: 0.42)
        let b = PadFinger(id: 2, x: 0.8, y: 0.5, pressure: 0.46)
        _ = hand.frame(try XCTUnwrap(pad.update([a, b])), at: 0)
        let stage = try XCTUnwrap(pad.pressure(stage: 2, value: 0, time: 0.1))
        for i in 1...45 { _ = hand.frame(stage, at: Double(i) / 120) }
        XCTAssertEqual(hand.active[1]?.neural?.aftertouch, 0)
        XCTAssertEqual(hand.active[2]?.neural?.aftertouch, 1)
    }

    func testLowTravelCalibrationAndStoredTakes() throws {
        var hand = HandEngine()
        hand.config.settings.aftertouch.start = 0.26
        hand.config.settings.aftertouch.peak = 0.39
        hand.config.settings.aftertouch.depth = 0.72
        let f = PadFinger(id: 3, x: 0.6, y: 0.55, pressure: 0.40)
        for i in 0...40 { _ = hand.frame([f], at: Double(i) / 120) }
        let hit = try XCTUnwrap(hand.active[3])
        let data = try PropertyListEncoder().encode(hit)
        hand.config.settings.aftertouch.depth = 0
        for i in 41...95 { _ = hand.frame([f], at: Double(i) / 120) }
        XCTAssertEqual(hand.active[3]?.neural?.aftertouch, 0)
        let stored = try PropertyListDecoder().decode(Hit.self, from: data)
        XCTAssertEqual(stored.neural?.color.aftertouch, 0.72)
        var legacy = try XCTUnwrap(hit.neural)
        legacy.aftertouch = nil
        let old = try JSONDecoder().decode(NeuralTone.self, from: JSONEncoder().encode(legacy))
        XCTAssertEqual(old.color.aftertouch, 0)
        let settings = try JSONDecoder().decode(NeuralSettings.self, from: JSONEncoder().encode(NeuralSettings()))
        XCTAssertEqual(settings.aftertouch, AftertouchCurve())
    }

    func testResponseIndependentOfFrameRateAndRepeatedTimestamps() {
        func values(_ fps: Int) -> [Float] {
            var tracker = AftertouchTracker(at: 0)
            var result = [Float]()
            for i in 1...fps {
                let t = Double(i) / Double(fps)
                let v = tracker.follow(t <= 0.5 ? 0.8 : 0, at: t)
                XCTAssertEqual(tracker.follow(0.45, at: t), v)
                if i.isMultiple(of: fps / 60) { result.append(v) }
            }
            return result
        }
        XCTAssertEqual(values(60), values(120))
        XCTAssertEqual(values(120), values(240))
    }
}
