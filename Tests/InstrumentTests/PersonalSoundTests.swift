import Foundation
import XCTest

@testable import Instrument

final class PersonalSoundTests: XCTestCase {
    func testPreferenceChangesGeneratedHarmonicsAndPreservesVariety() throws {
        let bank = TimbreBank.build(useMetal: false).sorted { $0.signature[2] < $1.signature[2] }
        var dry = Discovery(seed: 928)
        var airy = dry
        // The compared sounds differ only in their neural timbre.
        for i in 0..<12 {
            for high in [false, true] {
                var sound = Scene.library[i]
                sound.palette = high ? bank[255 - i] : bank[i]
                dry.rate(sound, liked: !high)
                airy.rate(sound, liked: high)
            }
        }
        func draw(_ generator: inout Discovery) throws -> Double {
            var mean = 0.0
            var choices = Set<[Double]>()
            for _ in 0..<60 {
                let sound = generator.next(bank: bank)
                let palette = try XCTUnwrap(sound.palette)
                choices.insert(palette.signature)
                mean += palette.signature[2] / 60
            }
            XCTAssertGreaterThan(choices.count, 15)
            return mean
        }
        let a = try draw(&dry)
        let b = try draw(&airy)
        print("Predicted air after dry and airy preferences", a, b)
        XCTAssertGreaterThan(b, a + 0.035)
        func timbre(_ palette: VoicePalette) throws -> NeuralTone {
            var hand = HandEngine()
            hand.config.palette = palette
            let f = PadFinger(id: 3, x: 0.5, y: 0.5, pressure: 0.6, area: 0.18)
            return try XCTUnwrap(hand.frame([f], at: 1).first?.hit.neural)
        }
        XCTAssertNotEqual(try timbre(bank[0]).values, try timbre(bank[255]).values)
    }
}
