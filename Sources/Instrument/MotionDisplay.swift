import Foundation

/// All geometry lives in this snapshot. The rosette doesn't need its own
/// timer, and the audio thread never waits for display interpolation.
struct MotionDisplay: Equatable {
    static let restingRadius = sqrt(0.48)
    var radii = SIMD8<Double>(repeating: restingRadius)
    var light = SIMD2<Double>.zero
    var hz = 0.0
    var reading = 0.0
}

struct MotionDisplayFilter {
    private var folds = Array(repeating: MotionEnvelope(MotionDisplay.restingRadius), count: 8)
    private var visible = MotionEnvelope()
    private var rate = 0.0
    private var frame = MotionDisplay()

    mutating func sample(_ partials: SIMD8<Float>?, wave: MotionWave?, elapsed: Double) -> MotionDisplay {
        // Don't catch up a whole background interval in the first visible frame.
        let dt = min(1.0 / 30, max(0, elapsed))
        for i in folds.indices {
            // Smooth the visible radius. Filtering power before taking its
            // square root would still let very quiet partials jump at onset.
            let goal = partials.map { sqrt(unit(Double($0[i]))) } ?? MotionDisplay.restingRadius
            folds[i].follow(goal, dt: dt, tau: partials == nil ? 0.068 : 0.046)
            frame.radii[i] = folds[i].value
        }

        // Never interpolate wrapped angles. A phase handoff between two
        // different fingers passes through dimmer light instead of spinning.
        let direction = SIMD2(Double(wave?.quadrature ?? 0), Double(wave?.wave ?? 0))
        let decay = exp(-dt / (wave == nil ? 0.052 : 0.018))
        frame.light = direction + (frame.light - direction) * decay
        if wave == nil && abs(frame.light.x) + abs(frame.light.y) < 0.001 { frame.light = .zero }

        if let wave {
            let hz = Double(wave.hz)
            rate = visible.value == 0 ? hz : hz + (rate - hz) * exp(-dt / 0.085)
        }
        visible.follow(wave == nil ? 0 : 1, dt: dt, tau: 0.04)
        frame.reading = visible.value
        frame.hz = visible.value == 0 ? 0 : (rate * 10).rounded() / 10
        return frame
    }
}
