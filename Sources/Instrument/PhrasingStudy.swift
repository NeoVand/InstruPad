import Foundation

extension Bounce {
    /// The first two bars are one unbroken D4. In the next two bars
    /// the melody and its lower harmony exchange weight independently.
    static func seaGlassStudy() -> [BeatEvent] {
        var hand = HandEngine()
        hand.config.layers = Scene.seaGlass.layers
        hand.config.blend = Scene.seaGlass.blend
        let map = hand.config.map
        let lower = [(8.0, 0), (10, 2), (11.5, 3), (13, 1), (14, 0)]
        let upper = [(8.0, 5), (9, 6), (9.75, 7), (11, 9), (11.5, 8), (13, 6), (14, 5)]
        func ease(_ p: Double) -> Double {
            let t = unit(p)
            return t * t * (3 - 2 * t)
        }
        func position(_ line: [(Double, Int)], _ beat: Double) -> Double {
            var x = map.center(line[0].1)
            for (start, lane) in line.dropFirst() {
                x += (map.center(lane) - x) * ease((beat - start + 0.12) / 0.20)
            }
            return x
        }
        var score = [BeatEvent]()
        for i in 0..<(16 * 96) {
            let b = Double(i) / 96
            let t = b * 60 / 96
            var contacts = [PadFinger]()
            func play(_ id: Int, x: Double, weight: Double) {
                contacts.append(
                    PadFinger(
                        id: id, x: x, y: 0.31 + 0.32 * weight, pressure: weight,
                        area: 0.13 + 0.33 * weight, timestamp: t))
            }
            if b < 7.72 {
                let arc = pow(sin(.pi * b / 7.72), 2)
                let lift = ease(b / 0.55) * ease((7.72 - b) / 0.7)
                play(1, x: map.center(5), weight: (0.48 + 0.44 * arc) * lift)
            } else if b >= 8 && b < 15.65 {
                let shift = sin(.pi * (b - 8) / 2)
                let lift = ease((b - 8) / 0.41) * ease((15.65 - b) / 0.91)
                play(2, x: position(lower, b), weight: (0.60 - 0.12 * shift) * lift)
                play(3, x: position(upper, b), weight: (0.68 + 0.16 * shift) * lift)
            }
            for var event in hand.frame(contacts, at: t) {
                event.beat = b
                score.append(event)
            }
        }
        return score
    }

    /// Six bars of D major pentatonic at 96 BPM. The same rising line passes
    /// from one bow to three plucked strings and finally to a ringing open fifth.
    static func phrasingStudy(legacy: Bool = false) -> [BeatEvent] {
        var hand = HandEngine()
        hand.config.pressureCurve = .balanced
        hand.config.settings.vibratoCents = 26
        hand.config.settings.tremoloAmount = 0
        hand.config.settings.lfoAmount = 0.18
        let map = hand.config.map
        let steps = 96  // 153.6 contact frames per second

        func smooth(_ t: Double) -> Double {
            let x = unit(t)
            return x * x * (3 - 2 * x)
        }

        // Arrivals in beats. Stay on the same fingertip through both shifts.
        let melody: [(beat: Double, lane: Int)] = [
            (0.75, 6), (1.08, 7), (1.83, 8), (3.47, 9), (4, 10),
            (4.81, 9), (5.09, 8), (5.50, 7), (5.77, 6), (6, 5),
        ]

        // The three fingers stay planted on D4, F♯4 and A4. Each line starts
        // with a landing and continues with accents played by weight alone.
        let strings: [(lane: Int, height: Double, accents: [Double])] = [
            (5, 0.32, [8, 10, 12, 13.75, 15]),
            (7, 0.45, [8.75, 9.75, 10.75, 11.75, 12.75, 14]),
            (8, 0.57, [9.5, 11.5, 12.5, 13.5, 14.75]),
        ]

        // Repeat the accents of the rising line in open intervals. Leave
        // space between the pairs to hear the response in the resting D3.
        let bells: [(beat: Double, length: Double, lane: Int, weight: Double)] = [
            (16.25, 0.89, 3, 0.69), (16.99, 0.54, 5, 0.74),
            (17.73, 0.56, 8, 0.78), (17.98, 0.44, 5, 0.61),
            (19.04, 0.66, 5, 0.70), (19.52, 0.79, 8, 0.64), (20, 0.55, 10, 0.81),
            (21.47, 0.55, 8, 0.66), (21.75, 0.92, 5, 0.74), (22.10, 0.58, 3, 0.58),
        ]

        var score = [BeatEvent]()
        var roots = [Int: Double]()

        for tick in 0..<(24 * steps) {
            let beat = Double(tick) / Double(steps)
            let time = beat * 60 / 96
            var fingers = [PadFinger]()
            switch tick {
            case 0:
                hand.config.settings.profile = .bow
                hand.config.layers = [Layer(13, 0.65, pan: 0.09)]
            case 8 * steps:
                hand.config.settings.profile = .glass
                hand.config.settings.pressureRepeats.enabled = true
                hand.config.settings.coupling = 0
                hand.config.layers = [Layer(3, 0.66, pan: -0.08)]
            case 16 * steps:
                hand.config.settings.profile = .tide
                hand.config.settings.pressureRepeats.enabled = false
                hand.config.settings.coupling = 1
                hand.config.layers = [Layer(16, 0.86)]
            default: break
            }

            if beat >= 0.08 && beat < 7.76 {
                var x = map.center(5)
                for note in melody {
                    let progress = smooth((beat - note.beat + 0.11) / 0.19)
                    x += (map.center(note.lane) - x) * progress
                }
                let bow = smooth((beat - 0.08) / 0.60) * smooth((7.76 - beat) / 0.57)
                let crest = pow(sin(.pi * beat / 8), 2)
                let weight = 0.29 + bow * (0.33 + 0.16 * crest + 0.05 * sin(.pi * beat))
                let rock = smooth((beat - 6.13) / 0.42) * smooth((7.56 - beat) / 0.31)
                x += 0.017 * rock * sin(2 * .pi * 5.35 * time)
                fingers.append(
                    PadFinger(
                        id: 1, x: x, y: 0.28 + 0.31 * crest, pressure: weight,
                        area: 0.18 + 0.27 * bow, timestamp: time))
            } else if beat >= 8 && beat < 16 {
                for string in strings {
                    guard let end = string.accents.last, beat < end + 0.56,
                        let accent = string.accents.last(where: { $0 <= beat })
                    else { continue }
                    let landing = accent == string.accents.first
                    let age = beat - accent
                    // Seven frames (46 ms) from the valley to full weight.
                    let rise = landing ? 1 : smooth(age * Double(steps) / 7)
                    let fall = smooth((0.53 - age) / 0.40)
                    let peak = landing ? 0.85 : 0.89 + 0.03 * cos(.pi * accent)
                    let weight = 0.12 + (peak - 0.12) * rise * fall
                    fingers.append(
                        PadFinger(
                            id: string.lane, x: map.center(string.lane), y: string.height,
                            pressure: weight, area: 0.36, timestamp: time))
                }
            } else if beat >= 16 && beat < 23.50 {
                fingers.append(
                    PadFinger(
                        id: 1, x: map.center(0), y: 0.34, pressure: 0.23, area: 0.24, timestamp: time))
                for note in bells {
                    let age = beat - note.beat
                    guard age >= 0 && age < note.length else { continue }
                    let weight = note.weight * (0.84 + 0.16 * smooth(age / 0.09) - 0.47 * smooth(age / note.length))
                    fingers.append(
                        PadFinger(
                            id: note.lane, x: map.center(note.lane), y: 0.54, pressure: weight,
                            area: 0.17 + 0.31 * weight, timestamp: time))
                }
            }

            for var event in hand.frame(fingers, at: time) {
                event.beat = beat
                // Compare identical gestures using the old attack policy.
                if legacy {
                    let id = event.hit.id
                    if event.kind == .on { roots[id] = event.hit.pitch }
                    if event.repeatAttack { event.hit.strikes = nil }
                    event.hit.phrase = nil
                    if event.hit.strikes != nil, let root = roots[id] {
                        let wide = abs(event.hit.pitch - root) >= 6
                        event.hit.updateStrikes(wide: wide)
                        if wide { roots[id] = event.hit.pitch }
                    }
                }
                score.append(event)
            }
        }
        // Voice the left hand with the same number keys used in Perform.
        // Leave the last two bars open so the resonance can be heard alone.
        var id = 200
        var prior = [Int]()
        for (beat, key, length) in [
            (0.0, 1, 3.72), (3.96, 5, 1.89), (5.97, 4, 1.88),
            (8.0, 1, 3.24), (11.50, 5, 2.32), (14.0, 7, 1.52),
        ] {
            prior = map.chord(key - 1, after: prior)
            for (index, note) in prior.enumerated() {
                let pan = Double(index) * 0.18 - 0.28
                let y = 0.36 + 0.06 * Double(index)
                let layers =
                    beat < 8
                    ? [Layer(14, index == 0 ? 0.24 : 0.14, pan: pan)]
                    : [Layer(2, 0.23, pan: pan), Layer(4, 0.18, pan: -pan)]
                let hit = Hit(
                    id: id, pitch: Double(note), velocity: 0.35 + 0.43 * 0.53 + y * 0.15,
                    pressure: 0.43, slide: y, x: 0.5, layers: layers, source: map, input: .chords)
                id += 2
                score.append(BeatEvent(beat: beat + Double(index) * 0.026, kind: .on, hit: hit))
                score.append(BeatEvent(beat: beat + length, kind: .off, hit: hit))
            }
        }
        return score.sorted { $0.beat < $1.beat }
    }
}
