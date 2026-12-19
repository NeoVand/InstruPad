import Foundation

/// Learn the player's placement *within* the beat independently of tempo. A single
/// late tap has no effect. A consistent laid-back eighth can pull our reply back
/// a little, without moving the downbeat, delaying the lead or free-running.
struct FlowDynamics {
    private var late = 0.0
    private var trust = 0.0
    private var weight = 0.0
    private var previous = -Double.infinity

    mutating func hear(beat: Double, strength: Double) {
        if beat - previous < 0.15 { return }
        if beat - previous > 3 { trust = 0; weight = 0; late = 0 }
        previous = beat
        let offset = beat - floor(beat) - 0.5
        if abs(offset) < 0.18 {
            if abs(late - offset) > 0.055 { trust *= 0.35 }
            late += (offset - late) * (trust < 0.20 ? 0.85 : 0.36)
            trust = min(1, trust + 0.30)
            weight += 0.35 * (unit(strength) - 0.5 - weight)
        } else if abs(offset) < 0.36 {
            trust *= 0.82
        }
    }

    func lag(beat: Double, style: FlowStyle) -> Double {
        guard style != .sway, abs(beat - floor(beat) - 0.5) < 0.01 else { return 0 }
        return min(0.055, max(0, late * 0.58)) * unit((trust - 0.3) / 0.7)
    }

    func accent(beat: Double, bass: Bool, answering: Bool) -> Double {
        if bass { return 1 }
        let off = abs(beat - floor(beat) - 0.5) < 0.01
        let arc = sin(.pi * (beat.truncatingRemainder(dividingBy: 8) / 4 - 0.5))
        let touch = off ? weight * unit((trust - 0.3) / 0.7) : 0
        return 0.98 + 0.07 * arc + (answering ? -0.14 : 0.25) * touch
    }
}

extension FlowVoice {
    var harmonizes: Bool { self == .tines || self == .chamber || self == .rotor }

    /// Each player leans toward a different part of the bar and register.
    /// Space is an offset to the Fill threshold, not an extra trigger.
    /// Register moves a target only. The voicer still tests every pitch
    /// against the scale, held fingers, chord and sounding voices.
    func accompaniment(at beat: Double) -> (space: Double, register: Int) {
        let eighth = max(0, Int((beat * 2).rounded(.down))) % 8
        let strong = eighth.isMultiple(of: 2)
        let backbeat = eighth == 2 || eighth == 6
        switch self {
        case .chamber:
            // Let the long bows open around the middle of the measure.
            return (strong ? -0.06 : 0.40, [9, 7, 4, 2, 1, 3, 5, 8][eighth])
        case .string:
            return (strong ? 0.04 : 0.18, [2, 4, 5, 3, 0, -3, 2, 6][eighth])
        case .rotor:
            return (backbeat ? -0.22 : (strong ? 0.22 : 0.14), backbeat ? 7 : 1)
        case .tines:
            return (strong ? 0.08 : -0.09, [4, 9, 3, -2, -1, 6, 2, 9][eighth])
        case .crystal:
            return (strong ? 0.22 : -0.08, [12, 16, 9, 4, 5, 12, 9, 15][eighth])
        case .wood:
            let accent = eighth == 0 || eighth == 3 || eighth == 6
            return (accent ? -0.16 : 0.09, accent ? -4 : 6)
        case .ember:
            return (strong ? 0.21 : -0.18, [0, 7, -4, -7, 0, 8, -5, 12][eighth])
        case .orbit:
            return (eighth == 3 || eighth == 7 ? -0.17 : 0.07, [12, 5, 9, 0, 7, 0, 12, 5][eighth])
        default: return (0, 0)
        }
    }

    func duration(_ gate: Double, bass: Bool) -> Double {
        switch self {
        case .ember: return min(gate, bass ? 1.95 : 0.48)
        case .orbit: return min(gate, bass ? 2.45 : 0.73)
        case .tines: return min(gate, bass ? 3.25 : 1.12)
        default: return gate
        }
    }

    func synthLayers(bass: Bool, gain: Double, pan: Double) -> [Layer] {
        func part(_ engine: SynthEngine, _ recipe: Int, _ trim: Double, _ offset: Double = 0) -> Layer {
            var layer = Layer(engine.rawValue, gain * trim, pan: pan + offset)
            layer.design = engine.recipes[recipe]
            return layer
        }
        switch self {
        case .tines:
            return bass ? [part(.electric, 3, 0.95), part(.prism, 0, 0.18)]
                : [part(.electric, 1, 1.0), part(.wave, 2, 0.15, 0.17)]
        case .chamber:
            return bass ? [part(.axis, 3, 0.66), Layer(14, gain * 0.27, pan: pan)]
                : [part(.axis, 0, 0.61, -0.12), part(.band, 1, 0.42, 0.17)]
        case .rotor:
            return bass ? [part(.organ, 5, 0.82)] : [part(.organ, 1, 0.72), part(.simple, 0, 0.21, -0.14)]
        case .orbit:
            return bass ? [part(.prism, 0, 0.71), part(.dissolve, 2, 0.19)]
                : [part(.wave, 2, 0.69, 0.13), part(.electric, 2, 0.39, -0.17)]
        case .ember:
            return bass ? [part(.sync, 2, 0.94), part(.prism, 2, 0.48), part(.organ, 5, 0.28)]
                : [part(.simple, 4, 0.92, -0.08), part(.axis, 5, 0.63, 0.08), part(.electric, 3, 0.32)]
        default: return []
        }
    }
}

extension FlowHarmony {
    /// An inner voice is optional. Keep a shell out of the low register,
    /// away from the singer's line, and within the chord the player chose.
    func companion(to note: Int, lead: Int, occupied: [Int], below: Bool) -> Int? {
        for span in [4, 3, 5, 7, 8, 9] {
            for other in below ? [note - span, note + span] : [note + span, note - span] {
                if (48...71).contains(other) && other <= lead - 3 && harmony.contains(other % 12)
                    && Self.clear(other, of: note) && Self.clear(other, of: lead)
                    && occupied.allSatisfy({ Self.clear(other, of: $0) }) { return other }
            }
        }
        return nil
    }
}
