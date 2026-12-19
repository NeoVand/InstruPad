import XCTest

@testable import Instrument

final class HapticGuideTests: XCTestCase {
    // Exercise the real contact recognizer without calling the haptic performer.
    private var hand = HandEngine()
    private var guide = HapticGuide()
    private let clicks = ClickFeedback()
    private var map: Keymap { hand.config.map }

    private func move(
        _ cells: [Double], _ time: Double, mode: HapticMode = .notes, y: Double = 0.4,
        stage: Int = 0, lag: Double = 0, arp: Bool = false
    ) -> HapticGuide.Cue? {
        let fingers = cells.enumerated().map { i, cell in
            PadFinger(id: i, x: (cell + 0.5) / Double(map.count), y: y,
                      pressure: 0.6, area: 0.3, pressureStage: stage)
        }
        let events = hand.frame(fingers, at: time)
        let changes = [HandPipeline.Change(time: time, events: events, contactsOnly: arp)]
        clicks.consume(changes, active: hand.active)
        return guide.consume(changes, active: hand.active, map: map, mode: mode,
                             clicks: clicks, now: time + lag)
    }

    func testSilentLandingAndDistinctRootInEachRegister() {
        XCTAssertNil(move([3], 0))
        XCTAssertEqual(move([4], 0.10), .note)
        XCTAssertEqual(move([5], 0.20), .root)
        XCTAssertNil(move([5], 0.30))
        XCTAssertNil(move([], 0.35))
        XCTAssertNil(move([5], 0.45, mode: .roots))
        XCTAssertNil(move([6], 0.55, mode: .roots))
        XCTAssertEqual(move([10], 0.70, mode: .roots), .root)
        XCTAssertNil(move([0], 0.86, mode: .off))
    }

    func testChordProducesOneCueAndBacklogsNeverCatchUp() {
        XCTAssertNil(move([1, 3], 0))
        XCTAssertEqual(move([2, 5], 0.10), .root)
        XCTAssertNil(move([3, 6], 0.13))
        XCTAssertNil(move([3, 6], 0.25))
        XCTAssertNil(move([4, 6], 0.32, lag: 0.09))
        XCTAssertNil(move([4, 6], 0.50))
        XCTAssertEqual(move([5, 6], 0.60), .root)
    }

    func testClickEdgesAndHoldsDoNotEcho() {
        XCTAssertNil(move([0], 0))
        XCTAssertNil(move([1], 0.10, stage: 1))
        XCTAssertNil(move([2], 0.25, stage: 1))
        XCTAssertNil(move([3], 0.45))
        XCTAssertNil(move([3], 0.60))
        XCTAssertEqual(move([4], 0.75), .note)
    }

    func testVibratoBoundaryAndContinuousTuning() {
        hand.config.map.mode = .glide
        XCTAssertNil(move([3], 0))
        for n in 1...18 {
            let edge = 3.50 + 0.08 * sin(0.6 * Double(n))
            XCTAssertNil(move([edge], Double(n) * 0.02))
        }
        XCTAssertNil(move([3.74], 0.5))
        XCTAssertEqual(move([4], 0.65), .note)
    }

    func testOctaveSplitAndPhysicalArpGesture() {
        hand.config.splitOctaves = true
        XCTAssertNil(move([5], 0, y: 0.2, arp: true))
        XCTAssertEqual(move([5], 0.17, y: 0.8, arp: true), .root)
        let events = hand.frame([PadFinger(id: 0, x: map.center(6), y: 0.8, pressure: 0.6)], at: 0.3)
        let steps = [HandPipeline.Change(time: 0.3, events: events, isArp: true)]
        XCTAssertNil(guide.consume(steps, active: hand.active, map: map, mode: .notes, clicks: clicks, now: 0.3))
    }
}
