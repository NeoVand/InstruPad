import SwiftUI

/// Mirror the real attacks, including those that arrive between display
/// frames. Only Strum records pulses. Movement alone never starts one.
struct StringLights {
    struct Pulse {
        let id: Int
        let velocity: Double
        var start, decay: Double

        func strength(_ now: Double) -> Double {
            velocity * exp(-max(0, now - start) / decay)
        }
    }

    private(set) var pulses: [Int: Pulse] = [:]

    mutating func receive(_ event: BeatEvent, at time: Double) {
        let hit = event.hit
        guard hit.source?.mode == .strum, hit.playbackInput == .pad,
              hit.arpeggiated != true, hit.flowPart == nil, event.startsNote else { return }
        let pitch = Int(hit.pitch.rounded())
        let key = pitch + (hit.upperRow == true ? 256 : 0)
        pulses = pulses.filter { $0.value.strength(time) > 0.025 }
        if let previous = pulses.first(where: { $0.value.id == hit.id }) {
            // A ring command belongs to the string behind the new attack.
            // Release its identity so further presses affect only the new one.
            let old = previous.value
            if let ring = hit.ring {
                pulses[previous.key] = Pulse(id: -1, velocity: max(0.27, old.strength(time)), start: time,
                                             decay: 0.035 + 0.36 * pow(Double(ring), 1.5))
            } else {
                pulses[previous.key] = Pulse(id: -1, velocity: old.velocity, start: old.start, decay: old.decay)
            }
        }
        pulses[key] = Pulse(id: hit.id, velocity: sqrt(unit(hit.velocity)) * Double(hit.stringGain ?? 1),
                            start: time, decay: 0.27)
    }
}

/// Strings sit between the pitch labels on the same calibrated trackpad.
/// The guide highlights actual chord tones, including inversions and both
/// registers. Leave the underlying caustics and the contact lens unobscured.
struct HarpStrings: View {
    let map: Keymap
    let split: Bool
    let lights: StringLights
    let chord: Set<Int>
    let now: Double
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Canvas { ctx, size in
            let pad = size.width < 560 ? 39.0 : 55.0
            let bottom = size.height - pad - (split ? 16 : 0)
            let seam = size.height / 2
            for lane in 0..<map.count {
                let pitch = map.pitch(lane)
                let x = size.width * map.center(lane)
                let open = chord.contains(pitch % 12)
                for row in 0..<(split ? 2 : 1) {
                    let pulse = lights.pulses[pitch + row * (256 + 12)]
                    let strength = pulse?.strength(now) ?? 0
                    let base = open ? 0.45 : (chord.isEmpty ? 0.14 : 0.06)
                    let start = split && row == 0 ? seam + 4 : pad
                    let end = row == 0 ? bottom : seam - 4
                    guard end > start else { continue }
                    let lamp = strength > 0.20 ? Color.pearl : open ? .apricot : .moss
                    let opacity = min(0.92, base + strength * 0.86)
                    let lit = lamp.opacity(opacity)
                    let gradient = Gradient(colors: [.clear, lit, lit, .clear])
                    let shade = GraphicsContext.Shading.linearGradient(gradient,
                        startPoint: CGPoint(x: x, y: start), endPoint: CGPoint(x: x, y: end))
                    let age = now - (pulse?.start ?? now)
                    let offset = reduced ? 0 : 3.5 * strength * sin(age * (34 + Double(lane) * 0.65))
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: start))
                    path.addQuadCurve(to: CGPoint(x: x, y: end),
                                      control: CGPoint(x: x + offset * 2, y: (start + end) / 2))
                    ctx.stroke(path, with: shade, lineWidth: 0.8 + strength)
                    if strength > 0.08 {
                        var glow = ctx
                        glow.opacity = 0.14
                        glow.stroke(path, with: shade, lineWidth: 2 + 6 * strength)
                    }
                }
            }
        }
        .accessibilityHidden(true).allowsHitTesting(false)
    }
}
