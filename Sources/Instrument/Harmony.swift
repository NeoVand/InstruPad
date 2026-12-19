import Foundation

/// Each finger has its own history. The synth smooths transitions between
/// these targets, so holding still anywhere on the pad stays exactly in tune.
struct NoteGuide {
    private let origin: Double
    private var landing: Double
    private var rest: (x: Double, time: Double)?
    private var lane: Int
    private var direction = 0
    private var crossedAt = -Double.infinity

    init(origin: Double, map: Keymap) {
        self.origin = origin
        landing = origin
        lane = map.index(origin)
    }

    mutating func update(
        x: Double, map: Keymap, free: Bool, time: Double,
        allowVibrato: Bool = false, strokeCenter: Double? = nil
    ) -> Double {
        let current = map.index(x)
        if allowVibrato {
            // Keep a quarter-lane of room for the first swing, even when a
            // finger lands on a boundary. Once rocking, follow its center
            // without quantizing that center to a different scale degree.
            if let strokeCenter {
                landing = strokeCenter
                rest = nil
                return Double(map.pitch(lane))
            }
            if let rest, abs(x - rest.x) < 0.0005 {
                if time - rest.time > 0.07 && current == lane { landing = rest.x }
            } else {
                rest = (x, time)
            }
            if abs(x - landing) <= 0.023 { return Double(map.pitch(lane)) }
        } else {
            rest = nil
        }
        guard map.mode == .guided || map.mode == .strum, !free else {
            if !allowVibrato || current != lane { landing = x }
            lane = current
            direction = 0
            return map.bend(x, from: origin, free: free)
        }
        if current != lane {
            let motion = current > lane ? 1 : -1
            // Ease the next crossing in a fast run. A reversal still needs
            // a deliberate movement, even right after entering a new lane.
            let running = motion == direction && (0...0.125).contains(time - crossedAt)
            let margin = (running ? 0.055 : 0.15) / Double(map.count)
            let next = map.index(x - Double(motion) * margin)
            if next != lane {
                lane = next
                landing = x
                direction = motion
                crossedAt = time
            }
        }
        return Double(map.pitch(lane))
    }
}

extension Scale {
    /// Semitones above the tonic, with the harmonic root first. The seven
    /// buttons include alternate colors on scales with fewer than seven notes.
    func harmony(_ i: Int) -> [Int] {
        switch self {
        case .majorPent:
            // In C: C, D7sus4, Em7(no5), Gsus2, Am7, Cadd9, D7sus2.
            return [[0, 4, 7], [2, 7, 9, 0], [4, 7, 2], [7, 9, 2], [9, 0, 4, 7], [0, 2, 4, 7], [2, 4, 9, 0]][i]
        case .minorPent:
            return [
                [0, 3, 7, 10], [3, 7, 10], [5, 10, 0, 3], [7, 10, 5], [10, 0, 5], [0, 5, 7], [3, 5, 7, 10],
            ][i]
        case .hirajoshi:
            return [[0, 3, 7], [2, 7, 0], [3, 7, 2], [7, 0, 2, 3], [8, 0, 3, 7], [0, 3, 8], [2, 7, 0, 8]][i]
        case .blues:
            return [
                [0, 3, 7, 10], [3, 7, 10], [5, 10, 0, 3], [6, 10, 0, 3], [7, 10, 5, 0], [10, 0, 5], [0, 3, 5, 7],
            ][i]
        case .whole:
            // Augmented dominants and a tonic with a raised fourth.
            return i == 6 ? [0, 4, 6, 10] : [0, 4, 8, 10].map { ($0 + 2 * i) % 12 }
        case .chromatic:
            let quality = [
                [0, 4, 7, 11], [0, 4, 7, 10], [0, 3, 7, 10], [0, 4, 7, 9],
                [0, 3, 7, 10], [0, 4, 7, 11], [0, 4, 7, 10],
            ][i]
            return quality.map { ($0 + i) % 12 }
        default:
            let scale = steps
            return [0, 2, 4, 6].map { scale[(i + $0) % scale.count] }
        }
    }
}

extension Keymap {
    /// Chords can voice the bass below the keyboard or an inversion above it.
    /// Prefer the exact pitch, folding only whole octaves into the visible range.
    /// Chromatic has twelve degrees but the Mac keyboard row has eleven keys.
    func chordLane(for pitch: Int) -> Int? {
        let steps = scale.steps
        let relative = pitch - start
        let tone = (relative % 12 + 12) % 12
        guard let degree = steps.firstIndex(of: tone), degree < count else { return nil }
        let lastOctave = (count - 1 - degree) / steps.count
        return degree + min(lastOctave, max(0, relative / 12)) * steps.count
    }

    /// Search the three nearest octave placements for each voice. Start in
    /// root position, then allow inversions to keep common tones and small steps.
    func chord(_ index: Int, after previous: [Int] = []) -> [Int] {
        let tones = scale.harmony(min(6, max(0, index)))
        let center = min(72, max(46, start))
        let middle = tones.map { tone in
            let distance = (root + tone - center) % 12
            return center + (distance + 18) % 12 - 6
        }
        let last = (3...4).contains(previous.count) ? previous.sorted() : []
        var best: [Int] = []
        var lowestCost = Int.max
        for choice in 0..<(tones.count == 4 ? 81 : 27) {
            var n = choice
            var voices = middle
            for i in voices.indices {
                voices[i] += 12 * (n % 3 - 1)
                n /= 3
            }
            let rootPitch = voices[0]
            voices.sort()
            let inversion = voices[0] != rootPitch
            if inversion && last.isEmpty { continue }
            let cost = spacing(voices, center: center) + motion(voices, after: last) + (inversion ? 12 : 0)
            if cost < lowestCost {
                best = voices
                lowestCost = cost
            }
        }
        return best
    }

    /// Keep space around the bass and any semitone tensions in the upper
    /// structure. The register term prevents upward drift over repeated cycles.
    private func spacing(_ voices: [Int], center: Int) -> Int {
        let bass = voices[0]
        let high = voices[voices.count - 1]
        var cost = abs(bass - center + 9) + abs(high - center - 7) + 5 * max(0, high - bass - 22)
        for i in 1..<voices.count {
            let gap = voices[i] - voices[i - 1]
            cost += abs(gap - (i == 1 ? 8 : 4))
            if gap < 2 { cost += 120 }
            if i == 1 {
                cost += 7 * max(0, (bass < 42 ? 6 : 4) - gap) + 5 * max(0, gap - 12)
            } else {
                cost += 6 * max(0, (voices[i - 1] < 43 ? 4 : 3) - gap) + 5 * max(0, gap - 9)
            }
        }
        return cost
    }

    private func motion(_ voices: [Int], after last: [Int]) -> Int {
        guard !last.isEmpty else { return 0 }
        let bass = abs(voices[0] - last[0])
        let top = abs(voices[voices.count - 1] - last[last.count - 1])
        var inner = abs(voices[1] - last[1])
        if voices.count == 4 && last.count == 4 {
            inner += abs(voices[2] - last[2])
        } else if voices.count == 4 {
            inner = min(inner, abs(voices[2] - last[1]))
        } else if last.count == 4 {
            inner = min(inner, abs(voices[1] - last[2]))
        }
        return 2 * bass + 3 * inner + 4 * top + 4 * max(0, bass - 5)
    }

    /// Revoice a recorded note relative to the tonic in its recorded octave.
    /// Keyboard octave changes are reserved for playing along with the loop.
    func adapt(_ midi: Double, from source: Keymap) -> Double {
        guard root != source.root || scale != source.scale else { return midi }
        let old = source.scale.steps
        let new = scale.steps
        let relative = midi - Double(source.root)
        let octave = floor(relative / 12) * 12
        let position = relative - octave
        let high = old.firstIndex { Double($0) > position } ?? old.count
        let low = high - 1
        let span = (high == old.count ? 12 : old[high]) - old[low]
        let distance = (position - Double(old[low])) / Double(span)

        func translate(_ degree: Int) -> Double {
            if degree == old.count { return 12 }
            if old.count == new.count { return Double(new[degree]) }
            // Keep shared tones, then minimize semitone movement. Resolve
            // equal-distance choices by relative position in the scale.
            var result = 0
            var cost = Int.max
            for i in 0...new.count {
                let tone = i == new.count ? 12 : new[i]
                let rank = abs(i * old.count - degree * new.count)
                let score = 256 * abs(old[degree] - tone) + rank
                if score < cost {
                    result = tone
                    cost = score
                }
            }
            return Double(result)
        }

        let offset: Double
        if mode.stepped {
            offset = translate(distance < 0.5 ? low : high)
        } else {
            let a = translate(low)
            offset = a + distance * (translate(high) - a)
        }
        let note = octave + Double(root) + offset
        if note < 0 { return note + 12 * ceil(-note / 12) }
        if note > 127 { return note - 12 * ceil((note - 127) / 12) }
        return note
    }
}
