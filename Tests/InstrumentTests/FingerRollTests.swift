import XCTest

@testable import Instrument

final class FingerRollTests: XCTestCase {
    private func finger(_ angle: Double?, id: Int = 1, round: Bool = false) -> PadFinger {
        // Fixed contact area. Only the ellipse orientation varies.
        let shape = angle.map {
            ContactFootprint(major: round ? 8 : 10, minor: round ? 7.5 : 6, angle: $0)
        }
        return PadFinger(id: id, x: id == 1 ? 0.3 : 0.7, y: 0.47, pressure: 0.6,
                         area: 60 / 195, footprint: shape)
    }

    func testJitterHalfTurnsAndCircularPatchesStayNeutral() {
        var response = ContactResponse()
        for i in 0...100 {
            let signal = (i.isMultiple(of: 2) ? 1 : -1) * (Double.pi / 2 - 0.02)
            response.follow(finger(signal), now: Double(i) / 120, step: 1 / 120)
            XCTAssertEqual(response.roll, 0)
        }
        for i in 101...150 {
            response.follow(finger(Double(i), round: true), now: Double(i) / 120, step: 1 / 120)
            XCTAssertEqual(response.roll, 0)
        }
    }

    func testRollIsSmoothBidirectionalAndRateIndependent() {
        for hz in [60, 120, 240] {
            for sign in [-1.0, 1.0] {
                var contact = ContactResponse()
                for i in 0...hz {
                    let now = Double(i) / Double(hz)
                    let before = contact.roll
                    let sweep = unit((now - 0.1) / 0.20) - unit((now - 0.6) / 0.15)
                    contact.follow(finger(1.5 + sign * 0.42 * sweep), now: now, step: 1 / Double(hz))
                    XCTAssertLessThan(abs(contact.roll - before), 0.10)
                    if i == hz / 2 { XCTAssertEqual(contact.roll, 0.527, accuracy: 0.015) }
                }
                XCTAssertLessThan(contact.roll, 0.001)
            }
        }
    }

    func testLostAxisReleasesThenRecalibratesAtNewAngle() {
        for round in [false, true] {
            var contact = ContactResponse()
            for i in 0...90 {
                let shape = finger(i < 10 ? 0.1 : 0.7)
                contact.follow(shape, now: Double(i) / 120, step: 1 / 120)
            }
            XCTAssertGreaterThan(contact.roll, 0.55)
            for i in 91...138 {
                let lost = round ? finger(Double(i), round: true) : finger(nil)
                contact.follow(lost, now: Double(i) / 120, step: 1 / 120)
                if i == 94 { XCTAssertGreaterThan(contact.roll, 0.55) }
            }
            XCTAssertLessThan(contact.roll, 0.001)
            for i in 139...178 {
                contact.follow(finger(-0.51), now: Double(i) / 120, step: 1 / 120)
                XCTAssertLessThan(contact.roll, 0.01)
            }
        }
    }

    func testRollIsLocalToEachContactAndEndsOnLift() throws {
        var hand = HandEngine()
        hand.config.settings.coupling = 0
        for i in 0...55 {
            let moving = finger(i < 10 ? 0.2 : 0.7)
            let fixed = finger(0.4, id: 2)
            let frame = i.isMultiple(of: 2) ? [moving, fixed] : [fixed, moving]
            _ = hand.frame(frame, at: Double(i) / 120)
        }
        let baseline = try XCTUnwrap(hand.active[2]?.neural?.areaBlend)
        XCTAssertGreaterThan(try XCTUnwrap(hand.active[1]?.neural?.areaBlend), baseline + 0.25)
        _ = hand.frame([finger(0.4, id: 2)], at: 0.48)
        _ = hand.frame([finger(0.7), finger(0.4, id: 2)], at: 0.5)
        XCTAssertEqual(try XCTUnwrap(hand.active[1]?.neural?.areaBlend), baseline, accuracy: 0.001)
    }

    func testOneFingerChangesColourWithoutMovingGainPitchOrGate() throws {
        func play(_ end: Double?, mix: Double) throws -> Hit {
            var hand = HandEngine()
            hand.config.layers = Scene.undertow.layers
            hand.config.blend = .rise
            hand.config.settings.areaMix = mix
            for i in 0...50 {
                let f = finger(i < 10 && end != nil ? 0 : end)
                let event = try XCTUnwrap(hand.frame([f], at: Double(i) / 120).first)
                XCTAssertEqual(event.kind, i == 0 ? .on : .move)
                XCTAssertNil(event.hit.strikes)
                XCTAssertFalse(event.repeatAttack)
            }
            return try XCTUnwrap(hand.active[1])
        }
        let flat = try play(0, mix: 1)
        let turned = try play(0.5, mix: 1)
        let a = try XCTUnwrap(flat.neural)
        let b = try XCTUnwrap(turned.neural)
        XCTAssertNotEqual(a.color.h3, b.color.h3)
        XCTAssertEqual(a.color.energy, b.color.energy)
        XCTAssertEqual(a.color.vibrato, b.color.vibrato)
        XCTAssertEqual(flat.soundingPitch, turned.soundingPitch)
        XCTAssertEqual(flat.layerGains, turned.layerGains)
        XCTAssertEqual(flat.touch, turned.touch)
        XCTAssertEqual(try play(nil, mix: 1).neural?.values, a.values)
        XCTAssertEqual(try play(0, mix: 0).neural?.values, try play(0.5, mix: 0).neural?.values)
    }
}
