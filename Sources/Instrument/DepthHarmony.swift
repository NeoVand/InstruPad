import Foundation

/// Two more players for the contact that owns Force Touch. Store their actual
/// notes in the take, so replay needs neither a held key nor a running Duet.
struct DepthHarmony: Codable, Equatable {
    var bow, wind: Int

    /// Inversions keep the cello out of the mud and the flute out of its
    /// piercing register. Rate the complete chord, including adjacent fingers.
    static func voice(
        melody: Int, map: Keymap, chord: Set<Int> = [], neighbors: Set<Int> = [], from last: Self? = nil
    ) -> Self {
        let scale = Set(map.scale.steps.map { (map.root + $0) % 12 })
        let explicit = scale.intersection(chord)
        let allowed = explicit.isEmpty ? scale : explicit
        let home = explicit.isEmpty && melody % 12 == map.root
        let low = min(64, max(44, melody < 52 ? melody + 7 : melody - 5))
        let high = min(80, max(60, melody < 52 ? melody + 16 : melody + 4))
        // Cost by interval class. Favor thirds, sixths and perfect fifths,
        // leave seconds for open voicings, and avoid beating against the lead.
        let tension = [19, 80, 12, 1, 0, 2, 52, 0, 2, 1, 10, 80]
        func cost(_ pitch: Int, target: Int, previous: Int?) -> Int {
            var score = 2 * abs(pitch - target) + tension[abs(pitch - melody) % 12]
            // Let a return to the tonic sound settled. In minor, for
            // example, favor the fifth below over a flat-sixth chord.
            if home && ![3, 4, 7].contains((pitch - map.root) % 12) { score += 9 }
            if abs(pitch - melody) < 3 { score += 60 }
            if let previous { score += min(9, abs(previous - pitch)) }
            for other in neighbors {
                let delta = abs(other - pitch)
                if delta < 3 { score += 30 }
                if [1, 11].contains(delta % 12) { score += 38 }
            }
            return score
        }
        var best = Self(bow: low, wind: high)
        var least = Int.max
        let winds = (59...86).filter { allowed.contains($0 % 12) }.map {
            ($0, cost($0, target: high, previous: last?.wind))
        }
        for bow in 38...73 where allowed.contains(bow % 12) {
            let base = cost(bow, target: low, previous: last?.bow)
            for (wind, top) in winds where wind - bow >= 4 {
                let gap = wind - bow
                let score = base + top + tension[gap % 12] + max(0, gap - 17)
                if score < least {
                    best = Self(bow: bow, wind: wind)
                    least = score
                }
            }
        }
        return best
    }
}
