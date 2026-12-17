import Foundation

/// Ratings stay separate from favourites. Only an explicit vote teaches the
/// model. Scenes and the random stream are saved so a session can resume.
struct Discovery: Codable {
    private struct Vote: Codable {
        let scene: Scene
        let liked: Bool
    }
    private var votes = [Vote]()
    private var weights = [Double]()
    private var random: Stream
    private let nameOffset: Int
    private var serial = 0
    private(set) var recent = [Scene]()
    var count: Int { votes.count }

    init(seed: UInt64 = .random(in: .min ... .max)) {
        random = Stream(state: seed)
        nameOffset = Int(seed % 256)
    }

    func rating(_ scene: Scene) -> Bool? {
        votes.last { $0.scene == scene }?.liked
    }

    mutating func unrate(_ scene: Scene) {
        votes.removeAll { $0.scene == scene }
        if votes.isEmpty { weights = [] } else { train() }
    }

    mutating func rate(_ scene: Scene, liked: Bool) {
        guard rating(scene) != liked else { return }
        votes.removeAll { $0.scene == scene }
        votes.append(Vote(scene: scene, liked: liked))
        if votes.count > 256 { votes.removeFirst() }
        train()
    }

    /// Learn patch identity and broader families alongside the shape of
    /// the sound. Every active layer contributes according to its gain.
    private static func features(_ s: Scene) -> [Double] {
        let families = [0, 0, 1, 1, 0, 1, 2, 2, 2, 2, 1, 0, 3, 4, 4, 3, 5]
        var patches = [Double](repeating: 0, count: families.count)
        var groups = [Double](repeating: 0, count: 6)
        var register = 0.0
        var spread = 0.0
        var chords = 0.0
        for layer in s.layers where layer.enabled && families.indices.contains(layer.patch) {
            let gain = layer.gain
            patches[layer.patch] += gain * 1.55
            groups[families[layer.patch]] += gain * 0.75
            register += gain * Double(layer.octave)
            spread += gain * abs(layer.pan)
            if layer.route == .chords { chords += gain }
        }
        let tone = (s.tone - 0.55) * 2.8
        let space = (s.reverb - 0.28) * 2
        let mix = [
            0.55, tone, space, (s.attack - 0.2) * 1.8, (s.release - 0.42) * 1.8, (s.vibrato - 0.22) * 1.5,
            (s.delay - 0.16) * 2, s.feedback - 0.3, s.drive - 0.1, s.compression - 0.35,
            s.delay * (s.delayBeats - 0.75), register, spread, chords,
        ]
        // A taste for a bright reed can coexist with a taste for dark pads.
        var result = patches + groups + mix + groups.map { $0 * tone } + groups.map { $0 * space }
        result += timbre(s.palette)
        return result
    }

    // Normalize the six descriptors over typical sounds so a strong taste
    // for air or pressure response can compete with the choice of lead.
    private static func timbre(_ palette: VoicePalette?) -> [Double] {
        guard let signature = palette?.signature, signature.count == 6 else {
            return Array(repeating: 0, count: 6)
        }
        let center = [0.24, 0.43, 0.27, 0.31, 0.55, 0.62]
        let scale = [6.0, 3.0, 3.5, 5.0, 5.0, 4.0]
        return signature.indices.map { max(-1, min(1, (signature[$0] - center[$0]) * scale[$0])) }
    }

    private func score(_ x: [Double]) -> Double {
        guard x.count == weights.count else { return 0 }
        var value = 0.0
        for i in x.indices { value += x[i] * weights[i] }
        return value
    }

    /// Bounded, L2-regularized logistic regression. Refit on votes so that
    /// correcting an earlier vote really removes its previous influence.
    private mutating func train() {
        let rows = votes.map { Self.features($0.scene) }
        let n = Double(max(3, rows.count))
        weights = .init(repeating: 0, count: rows[0].count)
        for _ in 0..<32 {
            var gradient = weights.map { -0.05 * $0 }
            for (index, x) in rows.enumerated() {
                let error = (votes[index].liked ? 1.0 : 0.0) - 1 / (1 + exp(-score(x)))
                for j in x.indices { gradient[j] += error * x[j] / n }
            }
            for j in weights.indices { weights[j] += 0.42 * gradient[j] }
        }
    }

    mutating func next(bank: [VoicePalette] = []) -> Scene {
        let explore = serial % 5 == 4
        let leads = recent.compactMap { $0.layers.first?.patch }
        let avoid = Set(leads.prefix(explore ? 12 : 1))
        let pool = Scene.patches.indices.filter { !avoid.contains($0) }.shuffled(using: &random)
        let recentTimbres = recent.prefix(6).compactMap(\.palette).map(Self.timbre)
        let parents = votes.filter(\.liked).map(\.scene)
        var winner: Scene?
        var best = -Double.infinity
        for i in 0..<32 {
            // Half the candidates vary a specific liked sound. The other
            // half span fresh leads, even after a long run of similar votes.
            let parent = explore || i < 16 ? nil : parents.randomElement(using: &random)
            let anchor = parent?.layers.filter { $0.enabled && $0.gain > 0 }.max { $0.gain < $1.gain }?.patch
            let patch = anchor.flatMap { pool.contains($0) ? $0 : nil } ?? pool[i % pool.count]
            var scene = candidate(lead: patch, parent: parent)
            scene.palette = bank.randomElement(using: &random)
            if i.isMultiple(of: 3), let inherited = parent?.palette {
                scene.palette = inherited
            }
            let preference = tanh(0.75 * score(Self.features(scene)))
            let repetitions = leads.prefix(6).filter { $0 == patch }.count
            var merit = preference * (explore ? 0.18 : 1) - 0.35 * Double(repetitions)
            if let palette = scene.palette, !recentTimbres.isEmpty {
                let current = Self.timbre(palette)
                var closest = Double.infinity
                for known in recentTimbres {
                    var distance = 0.0
                    for j in current.indices {
                        let d = current[j] - known[j]
                        distance += d * d
                    }
                    closest = min(closest, distance)
                }
                merit += (explore ? 0.52 : 0.09) * min(1, sqrt(closest))
            }
            merit += Double.random(in: -0.21...0.21, using: &random)
            if merit > best {
                best = merit
                winner = scene
            }
        }
        var scene = winner!
        scene.name = name()
        serial += 1
        recent.insert(scene, at: 0)
        if recent.count > 12 { recent.removeLast() }
        return scene
    }

    /// Keep a sustaining voice on both the keyboard and pad. The third
    /// layer can add a high transient, a lower bed or a separate chord voice.
    private mutating func candidate(lead: Int, parent: Scene?) -> Scene {
        let struck = [2, 3, 5, 10]
        let sustained = [0, 1, 4, 6, 7, 9, 11, 14, 16]
        let attackFirst = struck.contains(lead)
        let support = sustained.filter { $0 != lead }.randomElement(using: &random)!
        let accent = Scene.patches.indices.filter { $0 != lead && $0 != support }.randomElement(using: &random)!
        let pan = Double.random(in: 0.10...0.33, using: &random)
        let route: Routing = [.both, .both, .chords, .pad, .keys].randomElement(using: &random)!
        let octave = accent == 8 || accent == 14 ? -1 : (struck.contains(accent) ? 1 : 0)
        let layers = [
            Layer(lead, Double.random(in: 0.62...0.76, using: &random), route: route == .chords ? .melody : .both),
            Layer(support, Double.random(in: 0.26...0.37, using: &random) + (attackFirst ? 0.07 : 0), pan: -pan),
            Layer(accent, route == .chords ? 0.41 : 0.18, octave, pan: pan, route: route),
        ]
        func vary(_ property: KeyPath<Scene, Double>, _ range: ClosedRange<Double>) -> Double {
            let fresh = Double.random(in: range, using: &random)
            guard let parent else { return fresh }
            return min(range.upperBound, max(range.lowerBound, 0.64 * parent[keyPath: property] + 0.36 * fresh))
        }
        return Scene(
            name: "", layers: layers, tone: vary(\.tone, 0.30...0.81),
            attack: vary(\.attack, 0.04...(attackFirst ? 0.21 : 0.47)),
            release: vary(\.release, 0.17...0.72), vibrato: vary(\.vibrato, 0.05...0.49),
            reverb: vary(\.reverb, 0.09...0.50), delay: vary(\.delay, 0.03...0.31),
            feedback: vary(\.feedback, 0.15...0.47), compression: vary(\.compression, 0.24...0.48),
            drive: vary(\.drive, 0.025...0.21), delayBeats: [0.25, 0.5, 0.75, 1, 1.5].randomElement(using: &random)!)
    }

    private func name() -> String {
        let first = [
            "Pale", "Soft", "Jade", "Gold", "Dawn", "High", "Warm", "Grey",
            "Pearl", "Deep", "Slow", "Calm", "Night", "Silk", "Coral", "Wild",
        ]
        let last = [
            "Tide", "Sea", "Mist", "Haze", "Sound", "Surf", "Rain", "Bay",
            "Sky", "Swell", "Wind", "Sand", "Light", "Coast", "Air", "Moon",
        ]
        let index = (nameOffset + serial * 89) % 256
        let label = first[index / 16] + " " + last[index % 16]
        return serial < 256 ? label : label + " " + String(1 + serial / 256)
    }

    private struct Stream: RandomNumberGenerator, Codable {
        var state: UInt64
        // SplitMix64. Saving this state also preserves the next suggestion.
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var x = state
            x = (x ^ (x >> 30)) &* 0xBF58_476D_1CE4_E5B9
            x = (x ^ (x >> 27)) &* 0x94D0_49BB_1331_11EB
            return x ^ (x >> 31)
        }
    }
}
