import Foundation

enum FlowResponse: String, Codable, CaseIterable {
    case natural = "Free"
    case echo = "Echo"
    case mirror = "Mirror"

    var hint: String {
        switch self {
        case .natural: return "Improvise from your recent intervals"
        case .echo: return "Answer with your rhythm and melodic shape"
        case .mirror: return "Keep your rhythm and turn the melody upside down"
        }
    }
    var symbol: String {
        switch self {
        case .natural: return "sparkles"
        case .echo: return "repeat"
        case .mirror: return "arrow.up.and.down"
        }
    }
}

extension FlowSettings {
    var canShapeReply: Bool { style == .answer && !voice.isRhythm && voice != .ambient }
    var shapesReply: Bool { canShapeReply && response != .natural && (tails || latch) }
}

/// A short call and response on the Duet clock. Only actual melody attacks
/// enter the question. Keep a tentative answer through staccato gaps until
/// it speaks, then start the next question from scratch.
struct FlowMotif {
    struct Note {
        var beat: Double
        var pitch: Int
        var strength: Double
        var gate: Double
    }
    private var call: [Note] = []
    private(set) var plan: [Note] = []
    private var contact: Int?
    private var until = -Double.infinity

    var next: Double? { plan.first?.beat }
    func answering(at beat: Double) -> Bool { beat < until }
    // Default Answer can fill a long hold. Leave that space to the
    // melody in Echo and Mirror, including over a sustained number key.
    var hasPhrase: Bool { listening || until.isFinite }

    mutating func hear(_ hit: Hit, at beat: Double, repeatAttack: Bool, map: Keymap) {
        let midi = Int(hit.pitch.rounded())
        let crossed = (map.mode == .guided || map.mode == .snap) && call.last?.pitch != midi
        let strike = contact != hit.id || repeatAttack || crossed
        let strength = sqrt(unit(hit.touch?.level ?? hit.pressure))
        if strike {
            if beat - (call.last?.beat ?? beat) > 2.5 { call.removeAll(keepingCapacity: true) }
            until = -.infinity
            plan.removeAll(keepingCapacity: true)
            if let previous = call.last, beat - previous.beat < 0.12 {
                // A rolled grip is one accent. A quick slide can also cross
                // two lanes before there is time to articulate the first.
                call.removeLast()
            } else if contact != nil { finishContact(at: beat) }
            if call.count == 5 { call.removeFirst() }
            call.append(Note(beat: beat, pitch: midi, strength: strength, gate: 0))
            contact = hit.id
        } else if !call.isEmpty {
            let i = call.count - 1
            call[i].strength = max(strength, call[i].strength)
        }
    }

    private mutating func finishContact(at beat: Double) {
        guard contact != nil, let note = call.last else { return }
        contact = nil
        call[call.count - 1].gate = max(0, beat - note.beat)
    }

    var listening: Bool { contact != nil }

    mutating func answer(at beat: Double, bpm: Double, settings: FlowSettings, map: Keymap,
                         harmony: [Int], occupied: [Int]) {
        guard listening else { return }
        finishContact(at: beat)
        guard settings.shapesReply, settings.fill >= 0.10, !call.isEmpty else { return }

        let count = 1 + Int(unit(settings.fill) * 4.5)
        let phrase = Array(call.suffix(count))
        let pitches = Self.voice(phrase.map(\.pitch), response: settings.response, map: map,
                                 harmony: harmony, occupied: occupied)
        guard pitches.count == phrase.count else { return }

        // Delay past the likely next attack. Anchor the reply on an eighth,
        // retaining the spacing of the player's notes inside that phrase.
        let gaps = zip(phrase, phrase.dropFirst()).map { max(0, $1.beat - $0.beat) }
        let recent = gaps.last ?? 0.5
        let breath = max(0.32, min(0.68, recent + 0.07 - phrase.last!.gate))
        var start = ceil((beat + breath) * 2 - 0.0001) / 2
        let shortest = max(0.19, bpm * 0.076 / 60)
        let budget = 2.15 - (start - beat)
        let minimumSpan = Double(gaps.count) * shortest
        if minimumSpan > budget { start -= minimumSpan - budget }
        let intervals = gaps.map { delta -> Double in
            let nearest = (delta * 4).rounded() / 4
            return max(shortest, min(0.9, delta + 0.45 * (nearest - delta)))
        }
        let excess = intervals.reduce(0, +) - minimumSpan
        let fit = min(1, max(0, (budget - minimumSpan) / max(0.001, excess)))

        plan.removeAll(keepingCapacity: true)
        for i in phrase.indices {
            let last = i == phrase.count - 1
            let gap = last ? 0.75 : shortest + (intervals[i] - shortest) * fit
            let release = last ? 0.68 : min(gap * 0.92, max(0.16, phrase[i].gate * 0.90))
            let gate = min(beat + 2.47 - start, max(0.13, release))
            plan.append(Note(beat: start, pitch: pitches[i], strength: phrase[i].strength, gate: gate))
            start += gap
        }
        until = beat + 2.5
    }

    mutating func take(at beat: Double, bpm: Double) -> Note? {
        guard let next, next <= beat + 0.0001 else { return nil }
        // Skip stale notes rather than playing a burst on wake.
        while let first = plan.first, (beat - first.beat) * 60 / bpm >= 0.05 { plan.removeFirst() }
        guard let first = plan.first, first.beat <= beat + 0.0001 else { return nil }
        call.removeAll(keepingCapacity: true)
        return plan.removeFirst()
    }

    /// Choose the whole line together. A locally attractive pitch can leave
    /// no way home on the next step. Minimize contour error in scale degrees
    /// over all safe registers while requiring a chord tone on the last beat.
    static func voice(_ input: [Int], response: FlowResponse, map: Keymap,
                      harmony: [Int], occupied: [Int]) -> [Int] {
        guard let lead = input.last else { return [] }
        let steps = map.scale.steps
        let scale = (0...127).filter { steps.contains(($0 + 12 - map.root) % 12) }
        let space = scale.indices.filter { i in
            (46...83).contains(scale[i]) && occupied.allSatisfy { FlowHarmony.clear(scale[i], of: $0) }
        }
        guard !space.isEmpty else { return [] }
        let source = input.map { pitch in
            scale.indices.min { abs(scale[$0] - pitch) < abs(scale[$1] - pitch) }!
        }
        let direction = response == .mirror ? -1 : 1
        let allowed = Set(harmony)
        let center = min(71, max(56, lead > 63 ? lead - 4 : lead + 5))
        var costs = [Double](repeating: 0, count: space.count)
        var path = [[Int]]()
        for i in source.indices {
            var next = [Double](repeating: .infinity, count: space.count)
            var previous = [Int](repeating: 0, count: space.count)
            let delta = i == 0 ? 0 : direction * (source[i] - source[i - 1])
            let span = max(-4, min(4, delta))
            for (j, index) in space.enumerated() {
                let pitch = scale[index]
                let tone = allowed.contains(pitch % 12)
                if i == source.count - 1 && !tone { continue }
                let home = tone ? (harmony.first == pitch % 12 ? -0.65 : -0.35) : 0.0
                let position = 0.09 * Double(abs(center - pitch)) + home
                if i == 0 {
                    next[j] = position + 0.18 * Double(abs(center - pitch)) + (pitch == lead ? 2 : 0)
                    continue
                }
                for (k, prior) in space.enumerated() {
                    let jump = index - prior
                    let width = abs(pitch - scale[prior])
                    let turned = span != 0 && span.signum() != jump.signum()
                    let shape = 2.3 * Double(abs(jump - span)) + (turned ? 3.5 : 0)
                    let candidate = costs[k] + position + shape + 1.5 * Double(max(0, width - 7))
                    if candidate < next[j] {
                        next[j] = candidate
                        previous[j] = k
                    }
                }
            }
            path.append(previous)
            costs = next
        }
        guard var cursor = costs.indices.min(by: { costs[$0] < costs[$1] }), costs[cursor].isFinite else { return [] }
        var pitches = [Int]()
        for row in path.reversed() {
            pitches.append(scale[space[cursor]])
            cursor = row[cursor]
        }
        return pitches.reversed()
    }
}
