import XCTest

@testable import Instrument

final class ClickFeedbackTests: XCTestCase {
    private func frame(_ stage: Int, _ x: Double = 0.30) -> [PadFinger] {
        [PadFinger(id: 2, x: x, y: 0.64, pressure: 0.98, area: 0.83, deepPress: 1, pressureStage: stage)]
    }

    func testQuickClicksSurviveOneDisplayFrameAndPressureAloneIsSilent() throws {
        var hand = HandEngine()
        hand.config.settings.enabled = false
        var sequence = [HandPipeline.Change]()
        for (i, stage) in [0, 1, 1, 2, 2, 1, 0].enumerated() {
            let time = 10 + Double(i) * 0.002
            sequence.append(.init(time: time, events: hand.frame(frame(stage), at: time)))
        }
        let feedback = ClickFeedback()
        feedback.consume(sequence, active: hand.active)
        XCTAssertEqual(feedback.stage, 0)
        XCTAssertEqual(feedback.impulses.map(\.stage), [1, 2, -2, -1])
        XCTAssertTrue(feedback.isAnimating(at: 10.02))
        XCTAssertGreaterThan(feedback.light(2, at: 10.02), 0.80)
        XCTAssertEqual(feedback.light(1, at: 11), 0)
        var buffer = [SIMD4<Float>]()
        feedback.write(to: &buffer, at: 10.02)
        XCTAssertEqual(buffer[0].x, 4)
        XCTAssertEqual(buffer[1].x, 0.30, accuracy: 0.001)
        XCTAssertEqual(buffer[1].y, 0.36, accuracy: 0.001)
        XCTAssertEqual(buffer[2].z, 0.014, accuracy: 0.001)
        buffer.removeAll()
        feedback.write(to: &buffer, at: 11)
        XCTAssertEqual(buffer, [.zero])
    }

    func testHeldDeepClickDoesNotRetriggerOnMotionOrPedal() {
        var hand = HandEngine()
        hand.config.pedal = true
        let feedback = ClickFeedback()
        for i in 0...12 {
            let time = Double(i) / 120
            let changes = hand.frame(frame(2, 0.25 + time), at: time)
            feedback.consume([.init(time: time, events: changes)], active: hand.active)
        }
        XCTAssertEqual(feedback.impulses.map(\.stage), [1, 2])
        XCTAssertEqual(feedback.impulses.last?.x, 0.25)
        XCTAssertEqual(feedback.stage, 2)
        let lift = hand.frame([], at: 0.15)
        feedback.consume([.init(time: 0.15, events: lift)], active: hand.active)
        XCTAssertEqual(feedback.impulses.map(\.stage), [1, 2, -2])
        XCTAssertEqual(feedback.stage, 0)
    }

    func testOnlyTheAssignedContactFlashesOnceInAChord() {
        let studio = Studio()
        var fingers = frame(0)
        fingers.append(PadFinger(id: 3, x: 0.75, y: 0.25, pressure: 0.18, area: 0.31))
        studio.touches(fingers)
        for i in fingers.indices { fingers[i].pressureStage = 1 }
        fingers[1].pressure = 0.94
        studio.touches(fingers)
        studio.touches(fingers)
        XCTAssertEqual(studio.clicks.impulses.count, 1)
        XCTAssertEqual(studio.clicks.impulses.first?.x, 0.75)
        studio.touches([])
    }

    func testPreviewIsBoundedAndIndependentOfTheSoundOwner() {
        let feedback = ClickFeedback()
        for i in 0..<90 { feedback.preview(i % 2 + 1, at: 30) }
        XCTAssertEqual(feedback.stage, 0)
        XCTAssertEqual(feedback.impulses.count, ClickFeedback.limit)
        var data = [SIMD4<Float>](repeating: .zero, count: 14 + 9 * 26)
        feedback.write(to: &data, at: 30)
        XCTAssertLessThan(data.count * MemoryLayout<SIMD4<Float>>.stride, 4096)
    }
}
