#if APP_STORE
import XCTest
@testable import Instrument

final class StoreInputTests: XCTestCase {
    @MainActor func testPerformCanToggleWithoutAnAccessibilityPrompt() {
        let studio = Studio()
        defer { studio.panic() }
        studio.fullscreen = true
        studio.performMode()
        XCTAssertTrue(studio.capturing)
        XCTAssertFalse(studio.rawActive)
        XCTAssertEqual(studio.gestureStatus, .idle)
        studio.performMode()
        XCTAssertFalse(studio.capturing)
    }

    func testMelodyFingerKeepsTheSharedClickAsOtherFingersJoin() throws {
        var pad = PadExpression(enhanced: false)
        var hand = HandEngine()
        hand.config.pressureCurve = .balanced
        let melody = PadFinger(id: 2, x: 0.72, y: 0.55, pressure: 0.3, timestamp: 1)
        let harmony = PadFinger(id: 3, x: 0.2, y: 0.32, pressure: 0.3, timestamp: 1.1)
        _ = hand.frame(try XCTUnwrap(pad.update([melody])), at: 1)
        _ = hand.frame(try XCTUnwrap(pad.update([harmony, melody])), at: 1.1)
        let resting = try XCTUnwrap(hand.active[3]?.touch)
        XCTAssertGreaterThan(resting.level, 0.05)
        for stage in [1, 2] {
            let t = 1.1 + 0.1 * Double(stage)
            let frame = try XCTUnwrap(pad.pressure(stage: stage, value: 0.55, time: t))
            _ = hand.frame(frame, at: t)
            XCTAssertEqual(hand.active[2]?.neural?.click?.stage, stage)
            XCTAssertEqual(hand.active[3]?.touch, resting)
            XCTAssertNil(hand.active[3]?.neural?.click)
        }
        _ = hand.frame(try XCTUnwrap(pad.update([])), at: 1.4)
        XCTAssertTrue(hand.active.isEmpty)
    }
}
#endif
