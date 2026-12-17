import XCTest

@testable import Instrument

final class RepeatControlTests: XCTestCase {
    private func trace(_ feel: RepeatFeel?, low: Double, locked: Bool = false) -> [BeatEvent] {
        var hand = HandEngine()
        hand.config.layers = [Layer(3, 0.8)]
        hand.config.pressureCurve = .linear
        hand.config.pitchHeld = locked
        if let feel {
            hand.config.settings.pressureRepeats = PressureRepeats(enabled: true, feel: feel)
        }
        var pass = [BeatEvent]()
        for i in 0...60 {
            let t = Double(i) / 120
            let load: Double
            if t < 0.13 {
                load = 0.87
            } else if t < 0.22 {
                load = low
            } else {
                load = low + (0.87 - low) * unit((t - 0.22) / 0.042)
            }
            let f = PadFinger(id: 1, x: 0.5, y: 0.5, pressure: load)
            pass += hand.frame([f], at: t)
        }
        return pass.filter(\.repeatAttack)
    }

    func testNoRepeatsByDefaultOrInPitchHold() {
        XCTAssertTrue(trace(nil, low: 0.04).isEmpty)
        XCTAssertTrue(trace(.light, low: 0.04, locked: true).isEmpty)
    }

    func testResponsePositionsControlTheRequiredDip() {
        for (i, feel) in RepeatFeel.allCases.enumerated() {
            for (j, floor) in [0.09, 0.25, 0.38].enumerated() {
                XCTAssertEqual(trace(feel, low: floor).count, i >= j ? 1 : 0, "\(feel), \(floor)")
            }
        }
    }

    func testOlderSettingsAreOffAndASelectionPersistsEvenWhenBypassed() throws {
        let saved = Data(#"{"profile":"Tide","enabled":true,"motion":0.58,"depth":0.9,"coupling":0.86}"#.utf8)
        var s = try JSONDecoder().decode(NeuralSettings.self, from: saved)
        XCTAssertFalse(s.pressureRepeats.enabled)
        s.pressureRepeats = PressureRepeats(enabled: true, feel: .firm)
        s.pressureRepeats.enabled.toggle()
        let restored = try JSONDecoder().decode(NeuralSettings.self, from: JSONEncoder().encode(s))
        XCTAssertFalse(restored.pressureRepeats.enabled)
        XCTAssertEqual(restored.pressureRepeats.feel, .firm)
    }
}
