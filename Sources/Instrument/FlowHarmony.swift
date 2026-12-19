import Foundation

/// The left hand decides on a bass and a set of colours once per bar.
/// Each individual note is then voiced against what's actually still ringing.
/// Passing notes in the right hand can silence a clash without pulling the
/// whole progression onto a new root.
struct FlowHarmony {
    private var memory = FlowMemory()
    private var melody = [Int]()
    private var reply = [Int]()
    private(set) var harmony = [Int]()
    private var manual = false
    private var bar = -1
    private var lastBass: Int?
    private var lastLine: Int?
    private var lastLineBeat = -Double.infinity
    private var direction = 1

    mutating func beginPhrase() {
        memory.breakPhrase()
        melody.removeAll(keepingCapacity: true)
        reply.removeAll(keepingCapacity: true)
        harmony = []
        manual = false
        lastBass = nil
        lastLine = nil
        lastLineBeat = -.infinity
        direction = 1
        bar = -1
    }

    mutating func hear(_ note: Int) {
        if let previous = melody.last, previous != note { direction = note > previous ? 1 : -1 }
        memory.observe(note)
        if melody.count == 8 { melody.removeFirst() }
        melody.append(note)
        reply.removeAll(keepingCapacity: true)
    }

    /// A phrase moves away from home, opens out, then resolves. These are
    /// degrees of preference for the bass, never a scheduled backing track.
    /// For a pentatonic scale the IV may be absent, so use ii or vi instead.
    private func destinations(_ scale: Scale, bar: Int) -> [Int] {
        let minor = scale.steps.contains(3) && !scale.steps.contains(4)
        let relative = minor ? 3 : 9
        let subdominant = scale.steps.contains(5) ? 5 : 2
        switch bar % 8 {
        case 0: return [0, relative, 7]
        case 1: return [relative, 7, subdominant]
        case 2: return [subdominant, 7, relative]
        case 3: return [7, 0, subdominant]
        case 4: return [0, relative, subdominant]
        case 5: return [relative, subdominant, 7]
        case 6: return [7, subdominant, relative]
        default: return [0, relative, 7]
        }
    }

    mutating func harmonize(_ map: Keymap, beat: Double, held: [Int], chord: [Int]) {
        let measure = Int(floor(beat / 4))
        if !chord.isEmpty {
            harmony = chord.map { $0 % 12 }
            manual = true
            return
        }
        guard bar != measure || manual else { return }
        manual = false
        bar = measure
        let goals = destinations(map.scale, bar: bar)
        let previous = harmony
        var best = -Double.infinity
        for degree in 0..<7 {
            let shape = map.scale.harmony(degree)
            let tones = shape.map { ($0 + map.root) % 12 }
            let root = tones[0]
            var score = 0.0
            if let rank = goals.firstIndex(of: shape[0]) {
                score += [4.1, 2.4, 1.25][rank]
                if rank == 0 && shape[0] == 0 { score += 2.0 }
            }
            // Prefer a real third and fifth over only suspensions. Penalize
            // roots that are a poor foundation even if an extension fits.
            if tones.contains((root + 7) % 12) { score += 0.8 }
            if tones.contains((root + 4) % 12) || tones.contains((root + 3) % 12) { score += 0.6 }
            for pitch in held {
                if tones.contains(pitch % 12) { score += 2.3 }
                let distance = (pitch + 12 - root) % 12
                if [1, 6, 11].contains(distance) {
                    score -= 7
                } else if [0, 3, 4, 7].contains(distance) {
                    score += 0.9
                }
            }
            for (age, note) in melody.reversed().prefix(4).enumerated() where tones.contains(note % 12) {
                score += 1.15 / Double(age + 1)
            }
            if let prior = previous.first {
                let motion = (root + 12 - prior) % 12
                if motion == 0 { score -= 4.0 }
                if [5, 7].contains(motion) { score += 0.8 }
                score += 0.25 * Double(tones.filter { previous.contains($0) }.count)
            }
            if score > best {
                best = score
                harmony = tones
            }
        }
    }

    static func clear(_ note: Int, of other: Int) -> Bool {
        let distance = abs(note - other)
        if distance < 3 || [1, 6, 11].contains(distance % 12) { return false }
        // A third is rich near middle C and muddy two octaves lower.
        if min(note, other) < 43 { return distance >= 7 }
        if min(note, other) < 51 { return distance >= 5 }
        return true
    }

    mutating func bass(below lead: Int, held: [Int]) -> Int? {
        guard let root = harmony.first else { return nil }
        let ceiling = min(48, (held.min() ?? lead) - 7)
        guard ceiling >= 29 else { return nil }
        let aim = min(ceiling, 39)
        let candidates = (29...ceiling).filter { pitch in
            pitch % 12 == root && held.allSatisfy { Self.clear(pitch, of: $0) }
        }
        let result = candidates.min { a, b in
            func cost(_ p: Int) -> Int {
                let move = abs(p - (lastBass ?? aim))
                return abs(p - aim) + move + 3 * max(0, move - 7)
            }
            return cost(a) < cost(b)
        }
        if let result { lastBass = result }
        return result
    }

    /// An arpeggio is a spread voicing played over time. Its shape belongs
    /// to the bass and meter, never to the last tiny move of the lead.
    private func register(beat: Double, style: FlowStyle, position: Double) -> Int {
        let shape: [Int]
        switch style {
        case .sway: shape = [0, 7, 12, 16, 12, 19, 16, 12, 7, 12, 16, 12]
        case .cascade: shape = [0, 7, 12, 16, 19, 16, 12, 7, 12, 16, 19, 24, 19, 16, 12, 7]
        case .ripple, .answer:
            shape = bar.isMultiple(of: 2) ? [0, 7, 12, 16, 19, 16, 12, 7] : [0, 7, 16, 12, 19, 24, 16, 12]
        }
        let slot = Int((beat * Double(style.division)).rounded()) % shape.count
        let root = harmony.first ?? 0
        let reference = (34...45).first { $0 % 12 == root } ?? 40
        let base = lastBass.flatMap { $0 % 12 == root ? $0 : nil } ?? reference
        return max(46, base + shape[slot] + Int(6 * (position - 0.5)))
    }

    mutating func pick(
        map: Keymap, lead: Int, held: [Int], ringing: [Int], bass: Int?, position: Double, style: FlowStyle,
        beat: Double, answering: Bool, final: Bool, registerOffset: Int = 0
    ) -> Int? {
        guard !harmony.isEmpty else { return nil }
        let solo = answering && style == .answer
        // In a split octave the player's last pitch can be beyond the
        // partner's whole range. Answer the same pitch class within reach.
        var anchor = lead
        if solo {
            while anchor > 86 { anchor -= 12 }
            while anchor < 44 { anchor += 12 }
        }
        let start = solo ? (reply.last ?? anchor) : (lastLine ?? lead - 9)
        let target =
            solo
            ? min(79, max(53, start + (final ? -2 : direction * 2)))
            : register(beat: beat, style: style, position: position) + registerOffset
        // A held chord can occupy every safe pitch below the melody.
        // In that case allow a quiet upper chord tone, up to one octave
        // above the top of the hand, without relaxing collision checks.
        let upper = max(lead, held.max() ?? lead) + 12
        let ceiling = solo ? 86 : min(77, max(64, manual ? upper : lead - 3))
        let occupied = held + ringing
        let options = (44...ceiling).filter { pitch in
            if let bass, pitch - bass < 7 { return false }
            if !solo && !harmony.contains(pitch % 12) { return false }
            if !map.scale.steps.contains((pitch + 12 - map.root) % 12) { return false }
            if !manual && !solo && lead >= 57 && pitch > lead - 3 && style != .cascade { return false }
            if !solo && abs(pitch - lead) < 3 { return false }
            return occupied.allSatisfy { Self.clear(pitch, of: $0) }
        }
        // Answer can finish a player's motif in the space they leave. Only
        // human intervals train the model. Test two steps before committing.
        let context = solo ? reply : []
        let learnt = memory.prediction(after: context)
        let landing = options.filter { harmony.contains($0 % 12) }
        var best = -Double.infinity
        var chosen: Int?
        for pitch in options {
            let jump = abs(pitch - start)
            let tone = harmony.contains(pitch % 12)
            if solo && (jump > 9 || (final && !tone)) { continue }
            if manual && !solo && beat - lastLineBeat < 1.5 && jump > 12 { continue }
            var score = -0.56 * Double(abs(pitch - target)) - 0.55 * Double(max(0, jump - 7))
            if pitch == lastLine { score -= 6 }
            if pitch == lead { score -= 5 }
            if [0, 3, 4, 7].contains((pitch + 12 - harmony[0]) % 12) { score += 1.5 }
            if solo {
                if tone { score += 1.2 }
                if final && pitch % 12 == harmony.first { score += 2.8 }
                score += 5.0 * (learnt[pitch - start] ?? 0)
                if !final {
                    let next = memory.prediction(after: context + [pitch])
                    var resolution = -2.0
                    for end in landing where (1...5).contains(abs(pitch - end)) {
                        resolution = max(resolution, (next[end - pitch] ?? 0) * 2.4 + 0.9)
                    }
                    score += resolution
                }
            } else {
                // Let a familiar gesture guide close alternatives without
                // letting a single accidental interval jump registers.
                score += 1.2 * (learnt[pitch - lead] ?? 0)
                if pitch > lead { score -= 2.5 }
            }
            if score > best {
                best = score
                chosen = pitch
            }
        }
        guard let chosen, chosen != lastLine || final || (manual && beat - lastLineBeat >= 3) else { return nil }
        lastLine = chosen
        lastLineBeat = beat
        if solo {
            if reply.count == 4 { reply.removeFirst() }
            reply.append(chosen)
        }
        return chosen
    }
}
