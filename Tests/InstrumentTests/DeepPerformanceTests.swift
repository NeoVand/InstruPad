import Foundation
import XCTest

@testable import Instrument

final class DeepPerformanceTests: XCTestCase {
    func testFirstClickLeavesRoomToPlayThroughThePressureRange() throws {
        for enhanced in [false, true] {
            var hand = HandEngine()
            hand.config.settings.bodyLevel = 1
            var pad = PadExpression(enhanced: enhanced)
            let first = try XCTUnwrap(pad.update([PadFinger(id: 8, x: 0.48, y: 0.51, pressure: 0.57, timestamp: 1)]))
            let id = try XCTUnwrap(hand.frame(first, at: 1).first).hit.id
            var levels = [Float]()
            for i in 0...4 {
                let time = 1 + Double(i + 1) * 0.1
                let frame = try XCTUnwrap(pad.pressure(stage: i == 4 ? 2 : 1, value: Double(i) / 4, time: time))
                let event = try XCTUnwrap(hand.frame(frame, at: time).first)
                XCTAssertEqual(event.hit.id, id)
                XCTAssertEqual(event.kind, .move)
                let click = try XCTUnwrap(event.hit.neural?.click)
                XCTAssertEqual(click.air > 0, i == 4)
                levels.append(click.body)
            }
            XCTAssertTrue((0.38...0.51).contains(levels[0]))
            XCTAssertGreaterThan(levels.last!, 0.87)
            for i in 1..<levels.count { XCTAssertGreaterThan(levels[i], levels[i-1]) }
        }
    }

    func testTwoClicksAndReleaseStayOnOneNoteThroughTheWholePipeline() throws {
        var hand = HandEngine()
        var pad = PadExpression(enhanced: true)
        let finger = PadFinger(
            id: 3, x: 0.47, y: 0.55, pressure: 0.6, area: 0.66, timestamp: 1,
            footprint: .init(major: 15, minor: 8.6, angle: 0.43))
        let first = try XCTUnwrap(hand.frame(try XCTUnwrap(pad.update([finger])), at: 1).first)
        XCTAssertNil(first.hit.neural?.click)
        for (index, stage) in [1, 2, 1, 0].enumerated() {
            let t = 1 + 0.06 * Double(index + 1)
            let frame = try XCTUnwrap(pad.pressure(stage: stage, value: 0.55, time: t))
            let event = try XCTUnwrap(hand.frame(frame, at: t).first)
            XCTAssertEqual(event.kind, .move)
            XCTAssertEqual(first.hit.id, event.hit.id)
            XCTAssertNil(event.hit.strikes)
            let c = try XCTUnwrap(event.hit.neural?.color)
            XCTAssertEqual(c.bodyLayer > 0, stage >= 1)
            XCTAssertEqual(c.airLayer > 0, stage == 2)
            XCTAssertEqual(event.hit.soundingPitch, first.hit.pitch)
        }
        // Release after just a click must leave the regular scale guide free.
        let drag = PadFinger(
            id: 3, x: 0.62, y: 0.55, pressure: 0.7, area: 0.7, timestamp: 1.31, footprint: finger.footprint)
        let moved = try XCTUnwrap(hand.frame(try XCTUnwrap(pad.update([drag])), at: 1.31).first)
        XCTAssertNil(moved.hit.neural?.stretchCents)
        XCTAssertGreaterThan(moved.hit.pitch, first.hit.pitch)
        XCTAssertEqual(moved.hit.soundingPitch, moved.hit.pitch)
    }

    func testDeepPullRecordsAndReplaysWithoutRetriggering() throws {
        var hand = HandEngine()
        var pad = PadExpression(enhanced: true)
        func move(_ x: Double, at t: Double) throws -> BeatEvent {
            let finger = PadFinger(
                id: 3, x: x, y: 0.55, pressure: 0.7, area: 0.7, timestamp: t,
                footprint: .init(major: 15, minor: 8.6, angle: 0.43))
            return try XCTUnwrap(hand.frame(try XCTUnwrap(pad.update([finger])), at: t).first)
        }
        let first = try move(0.47, at: 1)
        for stage in 1...2 {
            let time = 1 + Double(stage) * 0.05
            _ = hand.frame(try XCTUnwrap(pad.pressure(stage: stage, value: 0.6, time: time)), at: time)
        }
        var bent = first
        for i in 1...36 {
            bent = try move(0.47 + 0.12 * Double(i) / 36, at: 1.10 + Double(i) / 120)
            XCTAssertEqual(bent.kind, .move)
            XCTAssertEqual(bent.hit.id, first.hit.id)
            XCTAssertNil(bent.hit.strikes)
            if i < 12 { XCTAssertEqual(bent.hit.soundingPitch, first.hit.pitch) }
        }
        XCTAssertEqual(first.hit.pitch, bent.hit.pitch)
        XCTAssertGreaterThan(bent.hit.soundingPitch, first.hit.pitch + 1)
        let bytes = try PropertyListEncoder().encode(bent)
        let replay = try PropertyListDecoder().decode(BeatEvent.self, from: bytes)
        XCTAssertEqual(replay.hit.soundingPitch, bent.hit.soundingPitch)
        XCTAssertEqual(replay.hit.neural, bent.hit.neural)
        _ = hand.frame(try XCTUnwrap(pad.update([])), at: 1.42)
        let fresh = try move(0.59, at: 1.44)
        XCTAssertNil(fresh.hit.neural?.stretchCents)
    }

    func testClickHasOneOwnerAndWorksWithoutNeuralColour() throws {
        for enabled in [true, false] {
            var hand = HandEngine()
            hand.config.settings.enabled = enabled
            let a = PadFinger(id: 1, x: 0.2, y: 0.3, pressure: 0.3)
            let b = PadFinger(id: 2, x: 0.8, y: 0.9, pressure: 0.68)
            _ = hand.frame([a, b], at: 0)
            var first = a
            var second = b
            first.pressure = 0.66
            first.pressureStage = 1
            second.pressureStage = 1
            _ = hand.frame([second, first], at: 0.035)
            XCTAssertEqual(hand.active[1]?.neural?.click?.stage, 1)
            XCTAssertNil(hand.active[2]?.neural?.click)
            first.pressureStage = 2
            second.pressureStage = 2
            _ = hand.frame([first, second], at: 0.15)
            let snapshot = try JSONEncoder().encode(hand.active[1])
            let replay = try JSONDecoder().decode(Hit.self, from: snapshot)
            XCTAssertGreaterThan(try XCTUnwrap(replay.neural?.color.airLayer), 0.1)
            XCTAssertGreaterThan(try XCTUnwrap(replay.neural?.color.bodyLayer), 0.1)
            XCTAssertEqual(replay.neural?.stretchCents != nil, enabled)
            XCTAssertNil(hand.active[2]?.neural?.click)
            _ = hand.frame([second], at: 0.2)
            XCTAssertNil(hand.active[2]?.neural?.click)
        }
    }

    func testReferencePhrase() throws {
        var events = [BeatEvent]()
        var hand = HandEngine()
        hand.config.layers = Scene.undertow.layers
        for n in 0...960 {
            let t = Double(n) / 120
            let local = t.truncatingRemainder(dividingBy: 4)
            let stage = local < 1 || local >= 3.35 ? 0 : local < 2 || local > 3.0 ? 1 : 2
            let roll = unit(local - 0.22)
            let x = t < 4 ? 0.5 : 0.686 + 0.126 * sin(.pi * unit(local - 2))
            let f = PadFinger(
                id: 1, x: x, y: 0.49, pressure: 0.65, area: 0.20 + roll * 0.50,
                deepPress: stage == 2 ? 1 : Double(stage) * 0.3,
                timestamp: t, pressureStage: stage,
                footprint: .init(major: 8 + roll * 7, minor: 5 + roll * 4, angle: 1.1))
            for var e in hand.frame(local < 3.55 && t < 7.55 ? [f] : [], at: t) {
                e.beat = t
                events.append(e)
            }
        }
        XCTAssertEqual(events.filter { $0.kind == .on }.count, 2)
        XCTAssertEqual(events.filter { $0.kind == .off }.count, 2)
        XCTAssertTrue(events.contains { ($0.hit.neural?.stretchCents ?? 0) > 90 })
        if ProcessInfo.processInfo.environment["PAD_PREVIEW"] == "1" {
            let url = URL(fileURLWithPath: ".build/TouchStudy.wav")
            var parameters = Scene.undertow.parameters(bpm: 60, volume: 0.68)
            parameters.delay = 0
            parameters.reverb = 0.13
            try Bounce.write(events, beats: 8, bpm: 60, parameters: parameters, to: url)
        }
    }
}
