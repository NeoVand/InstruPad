import XCTest

@testable import Instrument

final class FlowMemoryTests: XCTestCase {
    func testSilentUntilThereIsEvidenceAndDoesNotLearnLeapsAcrossRests() {
        var memory = FlowMemory()
        XCTAssertTrue(memory.prediction(after: []).isEmpty)
        memory.observe(61)
        memory.breakPhrase()
        memory.observe(72)
        XCTAssertTrue(memory.prediction(after: [73, 78]).isEmpty)
        memory.observe(72)
        memory.breakPhrase()
        XCTAssertTrue(memory.prediction(after: []).isEmpty)
        memory.observe(48)
        XCTAssertEqual(memory.prediction(after: []), [0: 1])
    }

    func testThirdIntervalDistinguishesHeldOutTransposedPhrases() {
        var memory = FlowMemory()
        for _ in 0..<4 {
            for phrase in [[60, 62, 65, 64, 71], [60, 58, 61, 60, 56]] {
                for pitch in phrase { memory.observe(pitch) }
                memory.breakPhrase()
            }
        }
        // Both phrases end in +3, -1. The earlier direction decides the reply.
        for pitch in [72, 74, 77, 76] { memory.observe(pitch) }
        XCTAssertGreaterThan(memory.prediction(after: [])[7] ?? 0, 0.65)
        memory.breakPhrase()
        for pitch in [53, 51, 54, 53] { memory.observe(pitch) }
        XCTAssertGreaterThan(memory.prediction(after: [])[-4] ?? 0, 0.65)
    }

    func testHypotheticalContinuationChangesContextWithoutTraining() {
        var memory = FlowMemory()
        for _ in 0..<3 {
            for pitch in [60, 62, 65, 64, 71, 69] { memory.observe(pitch) }
            memory.breakPhrase()
        }
        memory.observe(72)
        let before = memory.prediction(after: [])
        let first = memory.prediction(after: [74, 77, 76])
        XCTAssertGreaterThan(first[7] ?? 0, 0.6)
        XCTAssertEqual(memory.prediction(after: [49, 51, 72, 74, 77, 76]), first)
        let next = memory.prediction(after: [74, 77, 76, 83])
        XCTAssertGreaterThan(next[-2] ?? 0, 0.6)
        XCTAssertEqual(memory.prediction(after: []), before)
    }

    func testBackoffPrefersRecentIntervalsAndForgetsOldOnes() {
        var memory = FlowMemory()
        for pitch in stride(from: 48, through: 64, by: 2) { memory.observe(pitch) }
        for pitch in (56...63).reversed() { memory.observe(pitch) }
        let unknown = memory.prediction(after: [62])
        XCTAssertGreaterThan(unknown[-1] ?? 0, unknown[2] ?? 0)
        XCTAssertEqual(unknown.values.reduce(0, +), 1, accuracy: 1e-12)
        for _ in 0..<130 { memory.observe(56) }
        XCTAssertEqual(memory.prediction(after: []), [0: 1])
    }

    func testProbabilitiesStayNormalizedAcrossLongSessions() {
        var memory = FlowMemory()
        for i in 0..<512 {
            if i.isMultiple(of: 17) { memory.breakPhrase() }
            memory.observe((i * i + i) % 128)
            if i == 0 { continue }
            let distribution = memory.prediction(after: [])
            XCTAssertTrue(distribution.values.allSatisfy { $0.isFinite && $0 > 0 && $0 <= 1 })
            XCTAssertEqual(distribution.values.reduce(0, +), 1, accuracy: 1e-12)
        }
    }
}
