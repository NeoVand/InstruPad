import Foundation
import XCTest

@testable import Instrument

final class FootprintTests: XCTestCase {
    private func contact(_ id: Int, _ major: Double, _ minor: Double, _ angle: Double) -> PadFinger {
        PadFinger(
            id: id, x: id == 1 ? 0.25 : 0.75, y: 0.6, pressure: 0.56, area: unit(major * minor / 195),
            footprint: ContactFootprint(major: major, minor: minor, angle: angle))
    }

    func testHalfTurnWrapAndDropoutDoNotRotateTheFinger() throws {
        var response = ContactResponse()
        let a = contact(1, 16, 8, .pi * 0.495)
        let b = contact(1, 16, 8, -.pi * 0.495)
        response.follow(a, now: 0, step: 0.01)
        let amount = response.amount
        response.follow(b, now: 0.016, step: 0.016)
        let shape = try XCTUnwrap(response.footprint)
        XCTAssertGreaterThan(abs(shape.angle), 1.53)
        XCTAssertEqual(shape.major * shape.minor, 128, accuracy: 0.001)
        XCTAssertEqual(response.amount, amount, accuracy: 0.001)
        var lost = b
        lost.footprint = nil
        response.follow(lost, now: 0.027, step: 0.011)
        XCTAssertNotNil(response.footprint)
        response.follow(lost, now: 0.13, step: 0.103)
        XCTAssertNil(response.footprint)
    }

    func testOneFingerCanBlendWhileOthersStayAtTheTip() throws {
        var hand = HandEngine()
        hand.config.settings.coupling = 0
        let narrow = contact(1, 7, 5, 0.1)
        let wide = contact(1, 17, 13, 0.7)
        let steady = contact(2, 7, 5, 1.3)
        _ = hand.frame([narrow, steady], at: 0)
        for i in 1...40 { _ = hand.frame([steady, wide], at: Double(i) / 120) }
        let note = try XCTUnwrap(hand.active[1])
        XCTAssertEqual(try XCTUnwrap(note.neural?.areaBlend), 0.8, accuracy: 0.01)
        XCTAssertLessThan(try XCTUnwrap(hand.active[2]?.neural?.areaBlend), 0.02)
        XCTAssertEqual(note.touch?.level, hand.active[2]?.touch?.level)
        XCTAssertEqual(note.soundingPitch, note.pitch)
        _ = hand.frame([steady], at: 0.36)
        _ = hand.frame([narrow, steady], at: 0.37)
        XCTAssertLessThan(try XCTUnwrap(hand.active[1]?.neural?.areaBlend), 0.02)
        XCTAssertEqual(try XCTUnwrap(hand.active[1]?.neural?.footprint?.angle), 0.1, accuracy: 0.001)
    }

    func testAreaChangesTheProfileAndMPEColourButNotGainOrBend() throws {
        let f = contact(1, 19, 12, 1)
        func response(_ target: TouchProfile) throws -> Hit {
            var hand = HandEngine()
            hand.config.settings.areaMix = 1
            hand.config.settings.areaProfile = target
            return try XCTUnwrap(hand.frame([f], at: 0).first?.hit)
        }
        let glass = try response(.glass)
        let breath = try response(.breath)
        XCTAssertNotEqual(glass.neural?.color.h3, breath.neural?.color.h3)
        XCTAssertEqual(glass.neural?.color.energy, breath.neural?.color.energy)
        XCTAssertEqual(glass.soundingPitch, breath.soundingPitch)
        XCTAssertEqual(glass.mpeExpression(useModel: true).pressure, breath.mpeExpression(useModel: true).pressure)
        XCTAssertNotEqual(glass.mpeExpression(useModel: true).timbre, breath.mpeExpression(useModel: true).timbre)
    }
}
