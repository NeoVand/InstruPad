import Foundation

extension Bounce {
    /// A four-bar etude. Generate contacts instead of authoring synthesizer
    /// automation so every accent and harmonic goes through the live model.
    static func undertow(depth: Double = 0.90) -> [BeatEvent] {
        var player = HandEngine()
        player.config.pressureCurve = nil
        player.config.layers = Scene.undertow.layers
        player.config.settings.depth = depth
        player.serial = 101
        let map = player.config.map
        var score = [BeatEvent]()
        // Onset, length, lane, destination, strength.
        let melody: [(Double, Double, Int, Int, Double)] = [
            (0, 3.43, 5, 6, 0.80), (0.88, 1.94, 2, 2, 0.51), (1.35, 1.52, 3, 3, 0.40),
            (2.97, 0.44, 7, 7, 0.58), (3.53, 0.38, 8, 8, 0.66),
            (4.00, 1.39, 9, 8, 0.87), (5.54, 0.39, 6, 6, 0.56),
            (6.00, 1.67, 7, 5, 0.78), (6.50, 0.87, 4, 4, 0.37),
            (7.78, 0.59, 2, 2, 0.52), (8.52, 0.32, 3, 3, 0.46), (8.96, 1.85, 4, 5, 0.84),
            (9.47, 1.12, 7, 7, 0.45), (10.51, 1.00, 8, 9, 0.74), (11.56, 0.41, 8, 8, 0.55),
            (12.0, 0.83, 6, 7, 0.62), (12.86, 0.46, 4, 4, 0.52),
            (13.5, 2.14, 5, 5, 0.85), (13.69, 1.73, 3, 3, 0.55), (13.85, 1.35, 2, 2, 0.43),
        ]
        let steps = 80
        for n in 0..<(16 * steps) {
            let beat = Double(n) / Double(steps)
            let time = beat * 60 / 96
            let deep = max(0, 1 - abs(beat - 2) * 3.2)
            var fingers = [PadFinger]()
            for (index, note) in melody.enumerated() {
                let (start, duration, from, to, force) = note
                let t = (beat - start) / duration
                guard t >= 0, t < 1 else { continue }
                let glide = unit((t - 0.54) / 0.27)
                let sway = sin(33 * time + Double(index))
                let x = map.center(from) + (map.center(to) - map.center(from)) * glide * glide * (3 - 2 * glide)
                let arc = sin(.pi * t)
                let z = force * (0.35 + 0.65 * arc) + 0.14 * deep
                let y = 0.16 + 0.55 * arc + 0.09 * sin(7 * time + Double(index))
                fingers.append(
                    PadFinger(
                        id: index + 1, x: x + 0.008 * sway * arc, y: y,
                        pressure: z, area: 0.12 + 0.53 * z, deepPress: deep, timestamp: time))
            }
            player.config.settings.profile = [.tide, .breath, .bow, .glass][Int(beat) / 4]
            for var event in player.frame(fingers, at: time) {
                event.beat = beat
                score.append(event)
            }
        }

        // A quiet typing-keyboard accompaniment, leaving the first swell solo.
        var previous = [Int]()
        var voice = 0
        for (beat, degree) in [(4.0, 3), (8.0, 4), (12.0, 1), (13.5, 0)] {
            previous = map.chord(degree, after: previous)
            for (i, pitch) in previous.enumerated() {
                voice += 1
                var layers = Scene.undertow.layers
                layers[0].enabled = false
                layers[1].gain *= 0.69
                layers[2].gain *= 0.64
                let hit = Hit(
                    id: voice, pitch: Double(pitch), velocity: 0.57, pressure: 0.42, slide: 0.36,
                    x: map.center([0, 2, 3, 5][i]), layers: layers, source: map, input: .chords)
                score.append(BeatEvent(beat: beat + Double(i) * 0.047, kind: .on, hit: hit))
                let end = beat == 12 ? 13.38 : min(15.48, beat + 3.29)
                score.append(BeatEvent(beat: end, kind: .off, hit: hit))
            }
        }
        return score.sorted { $0.beat < $1.beat }
    }
}
