import Foundation

/// Per contact. The travel along a string controls the damper, the speed
/// across strings controls the pick. Neither changes the pressure reading.
struct StringBrush {
    private var x, timestamp: Double
    private var pace = 0.0
    private var crossing = -Double.infinity
    private var attackGain = 1.0

    init(_ finger: PadFinger, at time: Double) {
        x = finger.x
        timestamp = time
    }

    /// The old note and the new note have different jobs on the SAME
    /// sensor frame. Ring the string just left, then voice its neighbor.
    mutating func play(_ hit: inout Hit, from previous: Double, finger: PadFinger, at time: Double,
                       chord: Set<Int>, free: Bool) {
        let dt = time - timestamp
        if dt > 0 {
            // Compute travel here too. AppKit doesn't promise velocity,
            // and synthetic settling frames have none. Filter by elapsed
            // time so a fast sensor and a low frame rate feel alike.
            let travel = abs(finger.x - x) / max(0.003, dt)
            let rate = min(5, travel)
            pace += (rate - pace) * (1 - exp(-dt / (rate > pace ? 0.020 : 0.045)))
            timestamp = time
            x = finger.x
        }
        hit.ring = nil
        hit.stringGain = nil
        if free || hit.phrase?.repeated == true {
            attackGain = 1
            return
        }
        if hit.strikes != nil && previous != hit.pitch {
            // Use each split row as a complete instrument. Saturate in
            // the small seam hysteresis rather than jumping at half travel.
            let height = hit.upperRow.map { unit(2 * finger.y - ($0 ? 1 : 0)) } ?? unit(finger.y)
            let speed = pace / (pace + 0.95)
            let pressure = unit(hit.touch?.level ?? finger.pressure)
            let oldInChord = chord.contains(Int(previous.rounded()) % 12)
            let newInChord = chord.contains(Int(hit.pitch.rounded()) % 12)
            let open = 0.13 + 0.74 * height + 0.13 * sqrt(pressure)
            // Dampen passing strings when accompanying a chord. Without
            // a chord, favor clarity through fast, densely packed runs.
            let sustain = chord.isEmpty ? open * (1 - 0.27 * speed)
                : oldInChord ? 0.24 + 0.76 * open : 0.15 * open
            hit.ring = Float(unit(sustain))

            let passing = !chord.isEmpty && !newInChord
            let pick = hit.velocity + (1 - hit.velocity) * sqrt(pressure) * 1.35 * speed
            hit.velocity = unit(pick * (passing ? 0.46 : 1))
            // The faster pick brightens the attack. Compensate for
            // accumulated energy when several strings are already ringing.
            attackGain = (passing ? 0.41 : 1) * (1 - speed * (0.10 + 0.18 * height))
            crossing = time
        }
        // A note the player settles on becomes a lead, even outside
        // the chord. Never duck a planted finger on a chord change.
        let t = unit((time - crossing - 0.042) / 0.105)
        if t < 1 && attackGain < 1 {
            hit.stringGain = Float(attackGain + (1 - attackGain) * t * t * (3 - 2 * t))
        }
    }
}
