import Foundation

/// Drum lanes are stored as percussion note numbers, never scale degrees.
/// Every hit is synthesized from the contact energy and its position.
enum Drum: Int, CaseIterable {
    case kick = 19, snare, hat, hand, wood, shaker

    private var index: Int { rawValue - 19 }
    var title: String { ["Kick", "Snare", "Hat", "Hand", "Wood", "Shake"][index] }
    var lane: Int { [36, 38, 42, 64, 76, 82][index] }
    var gate: Double { [0.44, 0.31, 0.17, 0.35, 0.19, 0.22][index] }
    var pan: Double { [0.0, -0.09, 0.25, -0.14, 0.20, -0.32][index] }
    var level: Double { [0.65, 0.63, 0.70, 0.79, 0.84, 0.91][index] }
    var isLow: Bool { self == .kick || self == .hand }

    /// Each figure is nested. A player's stronger strokes bring out inner
    /// subdivisions without moving the accents that established the meter.
    static func pattern(
        hand: Bool, style: FlowStyle, bar: Int, slot: Int, fill: Double, low: Bool,
        height: Double, energy: Double, busy: Double, answering: Bool
    ) -> [(Drum, Double)] {
        let odd = !bar.isMultiple(of: 2)
        let turn = bar % 4 == 3
        let density = unit(fill * (0.73 + 0.38 * height + 0.34 * energy) - 0.11 * busy)
        var strokes: [(Drum, Double)] = []
        func play(_ instrument: Drum, _ strength: Double, _ threshold: Double = 0) {
            guard density >= threshold, low || !instrument.isLow else { return }
            let variation = 1 + 0.065 * sin(Double(bar * 16 + slot + instrument.rawValue) * 2.13)
            strokes.append((instrument, strength * variation))
        }
        if style == .answer {
            if answering {
                // A short falling answer can begin anywhere in the bar.
                if slot.isMultiple(of: 4) { play(hand ? .hand : .snare, 0.64) }
                else if slot.isMultiple(of: 2) { play(hand ? .wood : .hat, 0.52, 0.18) }
                else if slot % 4 == 3 { play(hand ? .shaker : .snare, 0.24, 0.54) }
            } else if slot.isMultiple(of: 4) {
                play(hand ? .shaker : .hat, 0.40)
                if slot == 8 { play(hand ? .hand : .kick, 0.52, 0.38) }
            }
            return strokes
        }
        if style == .sway {
            if hand {
                if slot == 0 || slot == 7 { play(.hand, slot == 0 ? 0.80 : 0.62) }
                if slot == 4 || slot == 10 { play(.wood, slot == 4 ? 0.69 : 0.56, 0.16) }
                if odd && slot == 5 { play(.hand, 0.38, 0.48) }
            } else {
                if slot == 0 || slot == 6 { play(.kick, slot == 0 ? 0.80 : 0.64) }
                if slot == 3 || slot == 9 { play(.snare, 0.64, 0.15) }
                if slot == (odd ? 11 : 5) { play(.kick, 0.47, 0.57) }
            }
            if slot % 3 == 0 { play(hand ? .shaker : .hat, 0.48, low ? 0.33 : 0) }
            if slot % 3 == 2 { play(hand ? .shaker : .hat, 0.64, 0.24) }
            if turn && slot == 10 { play(hand ? .shaker : .snare, 0.32, 0.67) }
            return strokes
        }
        let quick = style == .cascade
        if hand {
            // Alternate a long and a short side of a two-bar clave.
            if slot == 0 { play(.hand, 0.78) }
            if slot == (odd ? 6 : 7) { play(.hand, 0.61, 0.33) }
            if slot == (odd ? 4 : 3) || slot == (odd ? 10 : 12) { play(.wood, 0.65, 0.16) }
            if slot == 10 && !odd { play(.hand, 0.51, 0.46) }
            if slot == 14 && odd { play(.hand, 0.49, 0.49) }
            if slot == 9 || slot == 15 { play(.wood, 0.30, quick ? 0.52 : 0.81) }
        } else {
            if slot == 0 { play(.kick, 0.80) }
            if slot == (quick ? 7 : 8) { play(.kick, 0.66, 0.18) }
            if slot == (odd ? 10 : 6) { play(.kick, 0.52, 0.54) }
            if slot == 4 || slot == 12 { play(.snare, slot == 4 ? 0.65 : 0.72, 0.12) }
            if slot == 11 || (odd && slot == 3) { play(.snare, 0.23, quick ? 0.42 : (odd ? 0.51 : 0.75)) }
            if turn && slot == 14 { play(.snare, 0.43, 0.54) }
        }
        let high: Drum = hand ? .shaker : .hat
        switch slot % 4 {
        case 0: play(high, slot == 0 ? 0.53 : 0.40, low ? 0.37 : 0)
        case 2: play(high, slot == 6 || slot == 14 ? 0.66 : 0.55, 0.25)
        case 1: if slot == 5 || slot == 13 { play(high, 0.34, quick ? 0.47 : 0.84) }
        default: play(high, 0.31, quick ? 0.47 : (slot == 15 && odd ? 0.51 : 0.88))
        }
        return strokes
    }
}

extension FlowHarmony {
    /// Keep a stable, open spacing around whichever inversion the performer
    /// chose. The previous voicing wins close ties, even when the bass moves.
    func cloud(held: [Int], ringing: [Int], low: Bool, style: FlowStyle, fill: Double) -> [Int] {
        guard let root = harmony.first else { return [] }
        var chosen: [Int] = []
        let top = style == .cascade ? 72 : 65
        let hasBass = held.contains { $0 < 48 }
        let centers = (low && !hasBass ? [42] : []) + [55] + (fill > 0.32 ? [top] : [])
        for center in centers {
            let limits = center == 42 ? 34...47 : (center == 55 ? 48...62 : 59...76)
            var best: Int?
            var cost = Int.max
            for pitch in limits where harmony.contains(pitch % 12) {
                // A shared pitch blends into the pad. It need not drop out
                // when a fingertip moves through it. Keep semitones apart.
                guard held.allSatisfy({ pitch == $0 || Self.clear(pitch, of: $0) }),
                    chosen.allSatisfy({ Self.clear(pitch, of: $0) && abs(pitch - $0) >= 5 }) else { continue }
                var distance = abs(pitch - center)
                if center == 42 && pitch % 12 != root { distance += 9 }
                if ringing.contains(pitch) { distance -= 9 }
                if held.contains(pitch) { distance += 4 }
                if chosen.contains(where: { $0 % 12 == pitch % 12 }) { distance += 7 }
                if distance < cost { best = pitch; cost = distance }
            }
            if let best { chosen.append(best) }
        }
        return chosen
    }
}
