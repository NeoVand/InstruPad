/// Learn the player's intervals so a phrase can be answered in a new register.
/// A nil interval marks the first note after a rest. No transition crosses it.
struct FlowMemory {
    private var lastPitch: Int?
    private var intervals = [Int?]()

    mutating func observe(_ pitch: Int) {
        if intervals.count == 128 { intervals.removeFirst() }
        intervals.append(lastPitch.map { pitch - $0 })
        lastPitch = pitch
    }

    mutating func breakPhrase() {
        lastPitch = nil
    }

    /// Predict the next signed semitone step. Hypothetical notes extend only
    /// the query, so the instrument can't learn from its own accompaniment.
    func prediction(after continuation: [Int]) -> [Int: Double] {
        guard var previous = lastPitch else { return [:] }
        var context = Array(intervals.suffix(3))
        // Four pitches fully determine the latest three intervals.
        for pitch in continuation.suffix(4) {
            context.append(pitch - previous)
            previous = pitch
        }
        let suffix = context.suffix(3).reversed().prefix { $0 != nil }

        // Lane zero counts all intervals. Each subsequent lane conditions on
        // another matching step, from one to three. Half-life is ~24 notes.
        var counts = [Int: SIMD4<Double>]()
        var total = SIMD4<Double>.zero
        var weight = 1.0
        for i in intervals.indices.reversed() {
            defer { weight *= 0.972 }
            guard let step = intervals[i] else { continue }
            var evidence = SIMD4(weight, 0, 0, 0)
            for (j, prior) in suffix.enumerated() {
                guard i > j, intervals[i - j - 1] == prior else { break }
                evidence[j + 1] = weight
            }
            counts[step, default: .zero] += evidence
            total += evidence
        }
        guard total[0] > 0 else { return [:] }
        return counts.mapValues { hits in
            // Give the shorter context one vote at each order. A single
            // coincidence nudges the reply, repeated motifs steer it.
            var probability = hits[0] / total[0]
            for order in 1...3 {
                probability = (hits[order] + probability) / (total[order] + 1)
            }
            return probability
        }
    }
}
