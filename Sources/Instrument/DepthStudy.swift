import Foundation

/// Two ways to audition the same sound. The score contains only pad contacts.
/// No keyboard, Duet, MIDI events, or extra instruments enter the mix.
enum DepthStudy {
    static func render(scene: Scene, steps: Bool, to url: URL) throws {
        var hand = HandEngine()
        hand.config.layers = scene.layers
        hand.config.blend = scene.blend
        hand.config.palette = scene.palette
        let bpm = 90
        let beats = steps ? 12 : 32
        var pad = PadExpression(enhanced: true)
        var score = [BeatEvent]()
        for tick in 0..<(beats * 80) {
            let beat = Double(tick) / 80
            let time = beat * 60 / Double(bpm)
            let fingers =
                steps
                ? staircase(hand.config.map, time)
                : phrase(hand.config.map, beat, time, pad: &pad)
            for var event in hand.frame(fingers, at: time) {
                event.beat = beat
                score.append(event)
            }
        }
        try Bounce.write(
            score, beats: beats, bpm: bpm,
            parameters: scene.parameters(bpm: bpm, volume: 0.80), to: url)
    }

    private static func ease(_ x: Double) -> Double {
        let t = unit(x)
        return t * t * (3 - 2 * t)
    }

    // One D4. After the landing, keep position, footprint and input load
    // constant, including across both clicks. Only stage and travel change.
    private static func staircase(_ map: Keymap, _ time: Double) -> [PadFinger] {
        guard time < 7 else { return [] }
        let edge = min(time, 7 - time)
        let stage = edge < 1.4 ? 0 : (edge < 2.8 ? 1 : 2)
        let travel = 0.30 * ease((edge - 1.4) / 0.18) + 0.70 * ease((edge - 2.55) / 0.25)
        return [
            PadFinger(
                id: 1, x: map.center(5), y: 0.48,
                pressure: 0.54 + 0.20 * ease(time / 0.06), area: 0.36,
                deepPress: travel, timestamp: time, pressureStage: stage)
        ]
    }

    // Eight bars in D pentatonic. The low notes are a second, lighter finger.
    // The opening D–F♯–A returns in bar five and reaches the high D in bar six.
    private static let notes: [(start: Double, length: Double, lane: Int, weight: Double)] = [
        (0.04, 2.26, 0, 0.64), (0.31, 0.40, 5, 0.70), (0.84, 0.40, 7, 0.72),
        (1.46, 1.91, 8, 0.73), (3.48, 0.35, 7, 0.68),
        (4.00, 2.84, 4, 0.63), (4.06, 0.68, 5, 0.71), (4.84, 0.30, 7, 0.70),
        (5.38, 0.40, 6, 0.69), (5.99, 1.48, 5, 0.71), (7.64, 0.29, 3, 0.66),
        (8.01, 1.96, 2, 0.65), (8.08, 0.44, 3, 0.70), (8.61, 0.28, 4, 0.67),
        (9.00, 2.36, 5, 0.73), (10.05, 0.77, 0, 0.63), (11.60, 0.28, 5, 0.65),
        (11.99, 1.86, 3, 0.63), (12.05, 2.82, 6, 0.71), (14.95, 0.22, 5, 0.67),
        (15.21, 0.31, 4, 0.65), (15.57, 0.29, 3, 0.64),
        (16.04, 2.74, 0, 0.65), (16.31, 0.39, 5, 0.71), (16.83, 0.43, 7, 0.73),
        (17.47, 1.44, 8, 0.74), (19.02, 0.41, 9, 0.72), (19.57, 0.27, 8, 0.67),
        (20.00, 1.72, 4, 0.65), (20.12, 2.24, 10, 0.75), (21.90, 1.49, 2, 0.63),
        (22.62, 0.24, 9, 0.71), (22.93, 0.26, 8, 0.69), (23.36, 0.46, 7, 0.68),
        (24.00, 2.16, 3, 0.65), (24.07, 1.78, 6, 0.72), (25.93, 0.41, 5, 0.68),
        (26.44, 0.40, 4, 0.68), (26.94, 0.66, 3, 0.65),
        (27.94, 1.86, 0, 0.66), (28.13, 1.97, 5, 0.70),
    ]

    private static func phrase(
        _ map: Keymap, _ beat: Double, _ time: Double, pad: inout PadExpression
    ) -> [PadFinger] {
        var fingers = [PadFinger]()
        for (id, n) in notes.enumerated() {
            let age = beat - n.start
            let remaining = n.length - age
            guard age >= 0 && remaining > 0 else { continue }
            let arc = sin(.pi * age / n.length)
            let attack = 0.92 + 0.08 * ease(age / 0.045)
            let release = 0.88 + 0.12 * ease(remaining / min(0.30, n.length * 0.4))
            let load = n.weight * attack * release + 0.015 * arc
            let upper = n.lane >= 5
            var x = map.center(n.lane)
            if n.start == 9 {
                // Brush D–E–F♯ in one stroke before rocking on the arrival.
                x += (map.center(7) - x) * ease((age - 0.19) / 0.88)
            }
            if upper && n.length > 1 {
                let rock = ease((age - 0.50 * n.length) / 0.24) * ease(remaining / 0.22)
                x += 0.009 * rock * sin(2 * .pi * 5.15 * time)
            }
            fingers.append(
                PadFinger(
                    id: id + 1, x: x, y: upper ? 0.40 + 0.14 * arc : 0.31,
                    pressure: load, area: 0.12 + 0.36 * load, timestamp: time))
        }

        // One shared pressure signal. Let HandEngine choose the click owner
        // exactly as it does on the trackpad, even during two-finger holds.
        func press(_ start: Double, _ end: Double) -> Double {
            ease((beat - start) / 0.32) * ease((end - beat) / 0.24)
        }
        let travel =
            0.45 * press(1.94, 3.14) + press(6.32, 7.34)
            + 0.55 * press(10.12, 11.14) + 0.42 * press(12.47, 13.13)
            + press(13.46, 14.60) + 0.54 * press(17.94, 18.80)
            + press(20.63, 22.13) + press(24.48, 25.64) + 0.32 * press(28.62, 29.69)
        let stage = travel == 1 ? 2 : (travel > 0 ? 1 : 0)
        _ = pad.pressure(stage: stage, value: travel, time: time)
        return pad.update(fingers) ?? []
    }
}
