import Foundation

/// A note's stored mix gates the four indicators. A keyboard chord, pressure
/// preview or bypassed gesture can light other meters without lighting these.
struct ExpressionDisplay: Equatable {
    var depth = 0.0
    var motion = 0.0
    var link = 0.0
    var blend = 0.0
    var phase = 0.0
    var resonance = 0.0

    mutating func include(_ tone: NeuralTone, level: Double) {
        let mix = unit(Double(tone.values[15]))
        guard mix > 0 else { return }
        // Each dial can follow a different finger. The speed and profile
        // blend have already passed through their own sensitivity controls.
        let energy = sqrt(unit(level))
        depth = max(depth, mix * (0.19 + 0.81 * energy))
        motion = max(motion, unit(Double(tone.articulation?.stroke ?? tone.speed)))
        link = max(link, unit(Double(tone.handLink ?? 0)))
        blend = max(blend, unit(Double(tone.areaBlend ?? 0)))
    }
}

/// Filter on the console's existing display clock. Only the motion engraving
/// accumulates travel, and it stops when the player's stroke dies away.
struct ExpressionDisplayFilter {
    private var depth = MotionEnvelope()
    private var motion = MotionEnvelope()
    private var link = MotionEnvelope()
    private var blend = MotionEnvelope()
    private var resonance = MotionEnvelope()
    private var phase = 0.0

    mutating func sample(_ input: ExpressionDisplay, elapsed: Double) -> ExpressionDisplay {
        let dt = min(1.0 / 30, max(0, elapsed))
        func follow(_ channel: inout MotionEnvelope, _ target: Double) {
            channel.follow(target, dt: dt, tau: target > channel.value ? 0.025 : 0.057)
        }
        follow(&depth, input.depth)
        follow(&motion, input.motion)
        follow(&link, input.link)
        follow(&blend, input.blend)
        follow(&resonance, input.resonance)
        phase =
            motion.value > 0
            ? (phase + dt * motion.value * 1.85).truncatingRemainder(dividingBy: 1) : 0
        return ExpressionDisplay(
            depth: depth.value, motion: motion.value, link: link.value,
            blend: blend.value, phase: phase, resonance: resonance.value)
    }
}
