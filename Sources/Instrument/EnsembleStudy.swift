import Foundation

/// Eight bars in E minor. Only the finger and the number keys are scored.
/// Every backing part goes through the same listener and clock as Perform.
enum EnsembleStudy {
    static let bpm = 96
    static let beats = 32
    private static let map = Keymap(root: 4, scale: .minor)

    // The opening E–F♯–G comes back an eighth early and climbs to A.
    // Leave room to answer at the end of each two-bar phrase.
    private static let melody: [(beat: Double, length: Double, lane: Int, load: Double)] = [
        (0.04, 0.63, 7, 0.72), (0.76, 0.19, 8, 0.64), (1.02, 1.26, 9, 0.76),
        (2.55, 0.36, 7, 0.68), (3.06, 0.62, 6, 0.67),
        (4.03, 0.40, 4, 0.66), (4.52, 1.78, 7, 0.73),

        (7.52, 0.39, 6, 0.65), (8.02, 0.68, 9, 0.74), (8.79, 0.19, 8, 0.67),
        (9.03, 0.88, 6, 0.70), (10.48, 0.41, 4, 0.65), (11.01, 0.74, 6, 0.70),
        (12.08, 1.85, 8, 0.74), (14.02, 0.42, 7, 0.66), (14.52, 0.56, 6, 0.68),

        (15.54, 0.57, 7, 0.72), (16.24, 0.20, 8, 0.67), (16.51, 0.84, 9, 0.74),
        (17.53, 0.37, 7, 0.68), (18.04, 1.23, 10, 0.77), (19.48, 0.39, 9, 0.70),
        (20.03, 1.43, 7, 0.74), (21.54, 0.36, 6, 0.67), (22.02, 0.52, 4, 0.66),

        (23.54, 0.34, 6, 0.65), (24.02, 1.31, 8, 0.73), (25.51, 0.40, 7, 0.69),
        (26.06, 0.74, 6, 0.68), (27.07, 0.27, 4, 0.64), (27.53, 0.36, 6, 0.66),
        (28.06, 1.88, 7, 0.72),
    ]

    private static func contact(at beat: Double, time: Double) -> [PadFinger] {
        guard let note = melody.last(where: { $0.beat <= beat }) else { return [] }
        let age = beat - note.beat
        let left = note.length - age
        guard left > 0 else { return [] }
        let arc = sin(.pi * age / note.length)
        let attack = 0.94 + 0.06 * unit(age / 0.055)
        let release = 0.86 + 0.14 * unit(left / min(0.23, note.length * 0.38))
        let pressure = (note.load + 0.018 * arc) * attack * release
        let lean = unit((age - 0.42) / 0.36) * unit(left / 0.28)
        let rock = 0.012 * lean * sin(2 * .pi * 5.3 * time)
        let slide = 0.34 + 0.21 * arc + 0.16 * sin(.pi * beat / 32)
        return [
            PadFinger(
                id: 1, x: map.center(note.lane) + rock, y: slide, pressure: pressure,
                area: 0.12 + 0.39 * pressure, timestamp: time)
        ]
    }

    private static func numberKey(_ notes: [Int], bar: Int) -> [Hit] {
        var layers = Scene.silk.layers
        for i in layers.indices where !layers[i].route.allows(.chords) { layers[i].enabled = false }
        return notes.enumerated().map { i, pitch in
            let x = map.chordLane(for: pitch).map(map.center) ?? 0.5
            let slide = 0.36 + 0.06 * Double(i)
            var hit = Hit(
                id: 2 * (1 + bar * 4 + i), pitch: Double(pitch), velocity: 0.35 + 0.43 * 0.53 + slide * 0.15,
                pressure: 0.43, slide: slide, x: x, layers: layers, source: map, input: .chords)
            hit.chordLevel = sqrt(3.0 / Double(notes.count))
            return hit
        }
    }

    static func score(voice: FlowVoice, style: FlowStyle, mix: Double, chords: Bool) -> [BeatEvent] {
        var hand = HandEngine()
        hand.config.map = map
        hand.config.layers = Scene.silk.layers
        hand.config.settings.vibratoCents = 14
        var pad = PadExpression(enhanced: true)
        var duet = FlowEngine()
        let settings = FlowSettings(enabled: true, style: style, voice: voice, mix: mix, follow: false)
        let clock = FlowTransport(bpm: bpm, anchor: 0)
        var score = duet.configure(settings, map: map, transport: clock, at: 0)
        let progression = [1, 6, 3, 7, 1, 6, 5, 1]
        let release = [3.71, 2.47, 3.78, 2.88, 3.86, 2.63, 3.81, 1.98]
        var previous = [Int]()
        var keys = [Hit]()
        // A 128 Hz hand, with three clock checks per frame for drum timing.
        for tick in 0...beats * 240 {
            let beat = Double(tick) / 240
            let time = beat * 60 / Double(bpm)
            func append(_ events: [BeatEvent]) {
                for var event in events {
                    event.beat = beat
                    score.append(event)
                }
            }
            if tick == beats * 240 {
                append(duet.stop())
                break
            }
            if tick.isMultiple(of: 3) {
                let bar = Int(beat / 4)
                let downbeat = tick.isMultiple(of: 4 * 240)
                var keyChange = false
                if chords && downbeat {
                    previous = map.chord(progression[bar] - 1, after: previous)
                    keys = numberKey(previous, bar: bar)
                    append(keys.map { BeatEvent(beat: beat, kind: .on, hit: $0) })
                    keyChange = true
                } else if !keys.isEmpty && beat >= Double(4 * bar) + release[bar] {
                    append(keys.map { BeatEvent(beat: beat, kind: .off, hit: $0) })
                    keys = []
                    keyChange = true
                }
                if keyChange { _ = hand.setKeys(keys) }
                let frame = pad.update(contact(at: beat, time: time))
                if let frame { append(hand.frame(frame, at: time)) }
                if frame != nil || keyChange { append(duet.listen(Array(hand.active.values) + keys, at: time)) }
            }
            append(duet.advance(at: time, serial: &hand.serial))
        }
        return score
    }
}
