import Foundation

enum RepeatFeel: String, Codable, CaseIterable {
    case firm = "Firm"
    case normal = "Normal"
    case light = "Light"

    var detail: String {
        switch self {
        case .firm: return "Unload almost completely, then press sharply."
        case .normal: return "Relax into the quiet range, then press quickly."
        case .light: return "Smaller pressure dips can start another note."
        }
    }

    // Fractions of the calibrated range. Speed is in spans per second.
    var limits: (valley: Double, drop: Double, returnLevel: Double, speed: Double, spacing: Double) {
        switch self {
        case .firm: return (0.18, 0.54, 0.55, 6.5, 0.16)
        case .normal: return (0.30, 0.40, 0.42, 4.5, 0.10)
        case .light: return (0.40, 0.28, 0.39, 3.4, 0.085)
        }
    }
}

struct PressureRepeats: Equatable, Codable {
    var enabled = false
    var feel = RepeatFeel.normal
}

/// A second strike belongs to the same contact. It needs weight, a quiet
/// valley and a fast return, in that order. The initial note bypasses this.
struct PressureAttack {
    private struct Valley {
        var floor: Double
        var departure: Double
        let start: Double
        var confirmed = false
    }
    private let calibration: PressureCurve
    private var x, y, previous, last, struck: Double
    private var peak = 0.0
    private var valley: Valley?

    init(_ f: PadFinger, curve: PressureCurve, at time: Double) {
        calibration = curve
        x = f.x
        y = f.y
        previous = unit((f.load - curve.softPoint) / (curve.fullPoint - curve.softPoint))
        last = time
        struck = time
    }

    mutating func update(
        _ f: PadFinger, curve: PressureCurve, at time: Double, blocked: Bool, feel: RepeatFeel = .normal
    ) -> Double? {
        let limits = feel.limits
        let dt = time - last
        // Measure travel relative to a slow local center. Even on the first
        // reversal, rolling off a fingertip can look like a pressure valley.
        guard !blocked, f.pressureStage == 0, f.deepPress == 0, curve == calibration,
            dt >= 0, dt <= 0.050, hypot(f.x - x, 0.63 * (f.y - y)) < 0.008
        else {
            self = Self(f, curve: curve, at: time)
            return nil
        }
        guard dt > 0 else { return nil }
        let follow = -expm1(-dt / 0.080)
        x += (f.x - x) * follow
        y += (f.y - y) * follow

        // Use local sensor load, before the shared click boost or any
        // expansion for timbre. The nonlinear loudness curve is independent.
        let span = curve.fullPoint - curve.softPoint
        let weight = unit((f.load - curve.softPoint) / span)
        defer {
            last = time
            previous = weight
        }
        guard var dip = valley else {
            // Two readings at weight reject isolated upward glitches.
            peak = max(peak, min(previous, weight))
            if peak >= 0.46, weight <= limits.valley, peak - weight >= max(limits.drop, 0.052 / span) {
                valley = Valley(floor: weight, departure: time, start: time)
            }
            return nil
        }
        if weight <= limits.valley + 0.06, time - dip.start >= 0.007 { dip.confirmed = true }
        // A finger can rest quietly as long as it wants. Count only the
        // rebound, with a small allowance for settling at the bottom.
        if weight <= dip.floor + 0.04 {
            dip.floor = min(dip.floor, weight)
            dip.departure = time
        }
        let duration = time - dip.departure
        let rise = weight - dip.floor
        if duration > 0.105 || (!dip.confirmed && weight > limits.valley + 0.06) {
            valley = nil
            peak = 0
            return nil
        }
        guard weight >= limits.returnLevel, rise >= max(0.25, 0.042 / span), previous > dip.floor + 0.07,
            duration >= 0.007
        else {
            valley = dip
            return nil
        }
        valley = nil
        peak = min(previous, weight)
        let speed = rise / duration
        guard speed >= limits.speed, time - struck >= limits.spacing else { return nil }
        struck = time
        let drive = max(0, speed - 4.5) / (speed + 10)
        return unit(0.12 + 0.45 * weight + 0.55 * drive)
    }
}
