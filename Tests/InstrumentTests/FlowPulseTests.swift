import XCTest

@testable import Instrument

final class FlowPulseTests: XCTestCase {
    func testFirstAttackStartsClockAndRolledChordCountsOnce() {
        var pulse = FlowPulse()
        XCTAssertEqual(pulse.beat(at: 1234), 0)
        for offset in [0.0, 0.01, 0.05, 0.089, 0.02] {
            pulse.strike(at: 1234 + offset, bpm: 180)
        }
        XCTAssertEqual(pulse.confidence, 0)
        XCTAssertEqual(pulse.beat(at: 1234), 0)
        XCTAssertEqual(pulse.beat(at: 1235), 3, accuracy: 1e-8)
    }

    func testConvergesFromEitherDirectionWithoutSteppingTheClock() {
        let jitter = [0.0, 0.009, -0.014, 0.011, -0.017, 0.016, -0.009, 0.002]
        for bpm in [72.0, 82, 111, 123, 130] {
            var pulse = FlowPulse()
            for i in 0..<12 {
                let t = 3721 + Double(i) * 60 / bpm + jitter[i % jitter.count]
                let before = pulse.beat(at: t)
                pulse.strike(at: t, bpm: 96)
                XCTAssertEqual(pulse.beat(at: t), before, accuracy: 1e-8)
                XCTAssertGreaterThan(pulse.beat(at: t + 0.001), before)
                XCTAssertTrue((0...1).contains(pulse.confidence))
            }
            XCTAssertGreaterThan(pulse.confidence, 0.75)
            XCTAssertEqual(pulse.bpm, bpm, accuracy: 1.0)
            XCTAssertEqual(pulse.beat(at: 3721 + 12 * 60 / bpm), 12, accuracy: 0.05)
        }
    }

    func testFastNotesSkippedBeatsAndSyncopationPreserveThePulse() {
        var pulse = FlowPulse()
        for beat in [0.0, 0.5, 1, 2, 3, 4, 6, 6.5, 7, 8, 9, 10.5, 11, 12, 13, 14] {
            pulse.strike(at: beat / 2, bpm: 96)
            XCTAssertTrue((96...121).contains(pulse.bpm))
        }
        XCTAssertEqual(pulse.bpm, 120, accuracy: 0.5)
        XCTAssertEqual(pulse.beat(at: 7.5), 15, accuracy: 0.03)
    }

    func testFlourishAndLongRestDoNotBecomeTempoChanges() {
        var pulse = FlowPulse()
        for i in 0...8 { pulse.strike(at: Double(i) / 2, bpm: 96) }
        for t in [4.04, 4.125, 4.2, 4.31, 4.4, 4.5, 5.0, 5.5, 6.0] {
            pulse.strike(at: t, bpm: 96)
            XCTAssertEqual(pulse.bpm, 120, accuracy: 1.0)
        }
        let before = pulse.beat(at: 16)
        let tempo = pulse.bpm
        pulse.strike(at: 16, bpm: 96)
        XCTAssertEqual(pulse.confidence, 0)
        XCTAssertEqual(pulse.bpm, tempo)
        XCTAssertEqual(pulse.beat(at: 16), before, accuracy: 1e-8)
    }

    func testFindsANewPulseAfterAPlayerTempoChange() {
        var pulse = FlowPulse()
        for i in 0...8 { pulse.strike(at: Double(i) * 0.625, bpm: 96) }
        for i in 1...10 { pulse.strike(at: 5 + Double(i) * 0.5, bpm: 96) }
        XCTAssertEqual(pulse.bpm, 120, accuracy: 0.5)
        XCTAssertEqual(pulse.beat(at: 10.5), 19, accuracy: 0.04)
    }

    func testSyncopatedStudyLearnsTheBarInsteadOfChasingDottedEighths() {
        // Original Duet performance, including the slide in bar five.
        let attacks = [
            0.0, 0.77, 1.5, 4, 4.75, 5.5, 8, 10, 10.5, 12, 12.5, 13,
            16, 16.83, 17.5, 18.67, 20, 20.5, 21, 24, 25.5, 26, 27, 28,
        ]
        var pulse = FlowPulse()
        for beat in attacks {
            let time = beat * 60 / 92
            let before = pulse.beat(at: time)
            pulse.strike(at: time, bpm: 96)
            XCTAssertEqual(pulse.beat(at: time), before, accuracy: 1e-8)
            XCTAssertTrue((90...96).contains(pulse.bpm))
            if beat >= 8 {
                XCTAssertEqual(pulse.bpm, 92, accuracy: 1)
                XCTAssertEqual(before, beat, accuracy: 0.07)
            }
        }
        XCTAssertEqual(pulse.beat(at: 32 * 60 / 92), 32, accuracy: 0.05)
    }

    func testRapidLaneCrossingsCannotMasqueradeAsSteadyTaps() {
        var pulse = FlowPulse()
        for i in 0...8 { pulse.strike(at: Double(i) * 0.625, bpm: 96) }
        for i in 1...9 {
            pulse.strike(at: 5 + Double(i) * 0.12, bpm: 96)
            XCTAssertEqual(pulse.bpm, 96, accuracy: 0.01)
        }
        XCTAssertEqual(pulse.beat(at: 6.25), 10, accuracy: 0.01)
    }

    func testSwingKeepsItsOriginalDownbeat() {
        var pulse = FlowPulse()
        for i in 0..<16 {
            pulse.strike(at: Double(i) * 0.625, bpm: 96)
            if i >= 4 {
                pulse.strike(at: (Double(i) + 2.0 / 3) * 0.625, bpm: 96)
                XCTAssertEqual(pulse.bpm, 96, accuracy: 0.01)
            }
        }
        XCTAssertEqual(pulse.beat(at: 10), 16, accuracy: 0.01)
    }

    func testManualTempoChangesPreservePhaseAndForgetOldEvidence() {
        var pulse = FlowPulse()
        for i in 0...5 { pulse.strike(at: Double(i) / 2, bpm: 96) }
        let phase = pulse.beat(at: 2.8)
        pulse.setTempo(72, at: 2.8)
        XCTAssertEqual(pulse.beat(at: 2.8), phase, accuracy: 1e-8)
        XCTAssertEqual(pulse.confidence, 0)
        pulse.strike(at: 3, bpm: 72)
        XCTAssertEqual(pulse.beat(at: 7.8), phase + 6, accuracy: 1e-8)
    }
}
