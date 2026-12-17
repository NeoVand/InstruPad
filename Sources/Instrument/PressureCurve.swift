import Foundation

/// Dynamics only. The pitch guide and the gesture tracker still see every
/// pressure change, even in the quietest part of this curve.
struct PressureCurve: Equatable, Codable {
    var light: Double
    var full: Double
    var sensitivity: Double

    static let gentle = Self(light: 0.38, full: 0.96, sensitivity: 0.50)
    static let balanced = Self(light: 0.19, full: 0.94, sensitivity: 0.65)
    static let linear = Self(light: 0, full: 1, sensitivity: 1)
    static let presets: [(String, Self)] = [("Gentle", .gentle), ("Balanced", .balanced), ("Linear", .linear)]
    var name: String { Self.presets.first { $0.1 == self }?.0 ?? "Custom" }

    // Keep a playable interval between the two calibration points.
    static let span = 0.12
    var softPoint: Double { min(1 - Self.span, unit(light)) }
    var fullPoint: Double { min(1, max(softPoint + Self.span, full)) }
    var shape: Double { pow(2, 2 * (1 - unit(sensitivity))) }

    func level(_ pressure: Double) -> Double {
        let p = unit(pressure)
        let x = unit((p - softPoint) / (fullPoint - softPoint))
        // A fine, linear response under the light-touch mark avoids a dead
        // zone. A second, adjustable curve opens up the rest of the range.
        // Sensitivity still works below the light-touch mark, where changing
        // the exponent alone would have no effect.
        let fine = 0.055 * exp2(4 * (unit(sensitivity) - 0.5))
        return fine * unit(p / fullPoint) + (1 - fine) * pow(x, shape)
    }

    mutating func setLight(_ input: Double) {
        light = min(unit(input), fullPoint - Self.span)
    }

    mutating func setFull(_ input: Double) {
        full = min(1, max(softPoint + Self.span, input))
    }
}

/// The stored level belongs to the take, so a later calibration can't change
/// its dynamics. A missing value retains the original velocity-based voice.
struct TouchDynamics: Equatable, Codable {
    let input: Double
    let level: Double

    init(_ finger: PadFinger, curve: PressureCurve, stabilizedLoad: Double? = nil) {
        // Calibration sees the true load even while a rocking finger's
        // dynamics are protected from small contact-area fluctuations.
        input = unit(finger.load)
        level = curve.level(stabilizedLoad ?? input)
    }

    // Preserve resolution at quiet attacks, including the 7-bit MPE strike.
    var velocity: Double { pow(level, 0.78) }
}
