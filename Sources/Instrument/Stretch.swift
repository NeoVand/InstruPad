import Foundation

/// A Force Click pins the scale note. Only a sustained sideways pull under
/// that click can bend it. Once engaged, the finger can lighten its touch.
struct StretchTracker {
    private struct Anchor {
        let x, load, area: Double
    }
    private struct Pull {
        let direction: FloatingPointSign
        let start: Double
        var gain: Double
        var engaged = false
        var amount = 0.0
    }
    private var anchor: Anchor?
    private var pull: Pull?
    private var lastTime = 0.0, lastOffset = 0.0
    var locked: Bool { anchor != nil }

    mutating func update(_ f: PadFinger, at now: Double, limit: Double, eligible: Bool) -> Double {
        let deep = f.pressureStage >= 2
        guard eligible, limit.isFinite, limit > 0, deep || pull?.engaged == true else {
            self = StretchTracker()
            return 0
        }
        guard let anchor else {
            anchor = Anchor(x: f.x, load: unit(f.load), area: unit(f.area))
            lastTime = now
            return 0
        }

        let dt = max(0, now - lastTime)
        let dx = f.x - anchor.x
        let distance = abs(dx) - 0.025
        let change = abs(dx - lastOffset)
        lastTime = now
        lastOffset = dx
        // Stop exactly at unison. A reversal is a fresh pull, even when
        // sparse position reports skip over the whole neutral region.
        if distance <= 1e-9 || dx.sign != pull?.direction {
            pull = nil
            if !deep { self = StretchTracker() }
            guard deep, distance > 1e-9 else { return 0 }
        }

        let travel = unit(distance / 0.175)
        let gain = Self.predict(
            click: anchor.load, load: unit(f.load), deep: unit(f.deepPress),
            areaChange: unit(f.area) - anchor.area, travel: travel)
        guard var p = pull else {
            // Interpolate within one sensor interval, never credit a long
            // gap between events as evidence for an intentional movement.
            let crossing = now - min(dt, 0.025) * unit(distance / max(change, 1e-9))
            pull = Pull(direction: dx.sign, start: crossing, gain: gain)
            return 0
        }
        let onset = p.start + 0.048
        p.gain += (gain - p.gain) * (1 - exp(-dt / 0.026))
        p.engaged = now >= onset
        if p.engaged {
            // A soft knee at both ends gives fine control near unison and
            // a reliable interval at 20% travel. Pressure shapes the middle.
            let curve = travel * travel * (3 - 2 * travel)
            let target = curve + 1.2 * (p.gain - 0.5) * curve * (1 - curve)
            let step = min(dt, now - onset)
            // Cap outward motion to one full bend per 160 ms, including
            // an abrupt movement during the confirmation window.
            let delta = (target - p.amount) * (1 - exp(-step / 0.016))
            p.amount += min(delta, step / 0.160)
        }
        pull = p
        return (dx < 0 ? -limit : limit) * p.amount
    }

    /// Five scalar inputs to a monotone 16-unit tanh network. The network
    /// controls leverage. Applying the sign afterwards guarantees symmetry.
    static func predict(click: Double, load: Double, deep: Double, areaChange: Double, travel: Double) -> Double {
        let inputs = SIMD8<Double>(
            1 - 2 * click, 2 * load - 1, 2 * deep - 1, max(-1, min(1, 2 * areaChange)),
            2 * travel - 1, 1, 0, 0)
        var result = 0.5 + StretchWeights.bias
        for row in StretchWeights.rows {
            result += row[6] * tanh((row * inputs).sum())
        }
        return unit(result)
    }
}
