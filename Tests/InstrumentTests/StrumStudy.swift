import Foundation
@testable import Instrument

/// Two single-finger studies. The film, listening mix and editable take all
/// use this trajectory. Only the hand engine decides when to pluck a lane.
enum StrumStudy: CaseIterable {
    case foamLines, skipStone

    var title: String { self == .foamLines ? "Foam Lines" : "Skip Stone" }
    var fileName: String { title.replacingOccurrences(of: " ", with: "") }
    var bpm: Int { self == .foamLines ? 90 : 120 }
    var beats: Int { 16 }
    var map: Keymap { Keymap(root: 2, scale: .majorPent, mode: .strum) }
    var progression: [Int] { self == .foamLines ? [1, 5, 4, 6] : [5, 3, 2, 1] }
    var volume: Double { 0.76 }
    var chordMix: Double { self == .foamLines ? 0.46 : 0.38 }
    var scene: Scene {
        if self == .foamLines { return .silk }
        return SynthBank.scenes.first { $0.name == "Moon Pool" } ?? .undertow
    }
    var settings: NeuralSettings {
        var neural = NeuralSettings()
        neural.vibratoCents = self == .foamLines ? 16 : 7
        neural.stretchCents = 200
        return neural
    }

    // Each stroke travels for 'sweep' beats, then dwells at 'to' until
    // release. The half-lane crossing before arrival is part of the rhythm.
    private typealias Stroke = (
        start: Double, end: Double, sweep: Double, from: Int, to: Int, load: Double
    )

    // Open on F♯, answer with the sixth over B minor. Lean into the
    // suspended A chord, pull its root up a tone, then let it fall to D.
    private static let foam: [Stroke] = [
        (0.04, 1.90, 1.07, 2, 7, 0.67),
        (2.03, 2.38, 0.00, 8, 8, 0.72), (2.54, 3.56, 0.58, 7, 5, 0.64),
        (4.05, 6.42, 1.08, 5, 9, 0.68),
        (6.57, 7.46, 0.58, 8, 7, 0.62),
        (8.04, 11.56, 1.06, 3, 8, 0.65),
        (12.03, 13.38, 0.60, 8, 7, 0.68),
        (13.55, 15.31, 0.58, 7, 5, 0.63),
    ]

    // A skipped 3 + 3 + 2 accent, first low, then answered an octave
    // higher. The last brush reverses the opening stroke and rings out.
    private static let stone: [Stroke] = [
        (0.02, 0.79, 0.34, 4, 7, 0.70),
        (1.54, 1.86, 0.00, 8, 8, 0.74), (2.03, 2.32, 0.00, 7, 7, 0.61),
        (2.98, 3.71, 0.30, 5, 4, 0.72),
        (4.02, 4.81, 0.33, 2, 7, 0.67),
        (5.54, 6.36, 0.32, 8, 6, 0.70), (7.01, 7.29, 0.00, 3, 3, 0.69),
        (7.55, 7.81, 0.00, 4, 4, 0.58),
        (8.02, 8.87, 0.57, 5, 10, 0.72),
        (9.54, 9.88, 0.00, 9, 9, 0.71), (10.03, 10.37, 0.00, 8, 8, 0.62),
        (10.99, 11.73, 0.33, 6, 8, 0.70),
        (12.03, 12.83, 0.32, 10, 7, 0.73),
        (13.52, 13.87, 0.00, 8, 8, 0.67), (14.01, 15.12, 0.58, 7, 5, 0.69),
    ]

    func contact(at beat: Double) -> [PadFinger] {
        let strokes = self == .foamLines ? Self.foam : Self.stone
        guard let stroke = strokes.last(where: { $0.start <= beat }), beat < stroke.end else { return [] }
        let age = beat - stroke.start
        let left = stroke.end - beat
        let time = beat * 60 / Double(bpm)
        func ease(_ progress: Double) -> Double {
            let t = unit(progress)
            return t * t * (3 - 2 * t)
        }
        let t = unit(age / max(0.01, stroke.sweep))
        let travel = 0.68 * t + 0.32 * ease(t)
        let wave = sin(.pi * age / (age + left))
        let attack = 0.93 + 0.07 * ease(age / 0.09)
        let release = 0.79 + 0.21 * ease(left / 0.16)
        let breath = ease((age - stroke.sweep - 0.18) / 0.26) * ease(left / 0.18)
        let rock = 0.011 * breath * sin(2 * .pi * 5.1 * time)
        var x = map.center(stroke.from) + (map.center(stroke.to) - map.center(stroke.from)) * travel
        var z = (stroke.load + 0.036 * wave) * attack * release
        var stage = 0
        var deep = 0.0
        if self == .foamLines && (5.26..<6.17).contains(beat) {
            stage = 1
            deep = 0.51 * ease((beat - 5.26) / 0.42) * ease((6.17 - beat) / 0.31)
            z += 0.13 * deep
        }
        if self == .foamLines && (9.22..<11.34).contains(beat) {
            deep = ease((beat - 9.22) / 0.39) * ease((11.34 - beat) / 0.26)
            stage = deep >= 1 ? 2 : 1
            z += 0.085 * deep
            // Move only after the Force Click, keep the bend at B briefly
            // and let the pressure go after coming back through unison.
            x += 0.205 * ease((beat - 9.70) / 0.51) * ease((11.04 - beat) / 0.38)
        } else {
            x += rock
        }
        let y = 0.39 + 0.19 * wave + 0.09 * travel
        return [PadFinger(id: 1, x: x, y: y, pressure: z, area: 0.13 + 0.38 * z,
                          deepPress: deep, timestamp: time, pressureStage: stage)]
    }

    private func chord(_ notes: [Int], bar: Int) -> [Hit] {
        var layers = scene.layers
        for i in layers.indices where !layers[i].route.allows(.chords) { layers[i].enabled = false }
        return notes.enumerated().map { i, pitch in
            let slide = 0.36 + 0.06 * Double(i)
            return Hit(id: 2 * (1 + bar * 4 + i), pitch: Double(pitch),
                       velocity: 0.35 + 0.43 * 0.53 + slide * 0.15, pressure: 0.43, slide: slide,
                       x: map.chordLane(for: pitch).map(map.center) ?? 0.5, layers: layers,
                       source: map, input: .chords, chordLevel: sqrt(3 / Double(notes.count)))
        }
    }

    func score() -> [BeatEvent] {
        var hand = HandEngine()
        hand.config.map = map
        hand.config.layers = scene.layers
        hand.config.palette = scene.palette
        hand.config.blend = scene.blend
        hand.config.settings = settings
        hand.config.pressureCurve = .gentle
        hand.transport = FlowTransport(bpm: bpm, anchor: 0)
        var sensor = PadExpression(enhanced: true)
        var pitches = [Int](), keys = [Hit](), take = [BeatEvent]()
        let ticks = 120 * 60 / bpm
        for tick in 0..<(beats * ticks) {
            let beat = Double(tick) / Double(ticks)
            let time = beat * 60 / Double(bpm)
            let offset = tick % (4 * ticks)
            if offset == 0 {
                let bar = tick / (4 * ticks)
                pitches = map.chord(progression[bar] - 1, after: pitches)
                keys = chord(pitches, bar: bar)
                take += keys.map { BeatEvent(beat: beat, kind: .on, hit: $0) }
                _ = hand.setKeys(keys)
            } else if offset == 4 * ticks - ticks / 8 {
                take += keys.map { BeatEvent(beat: beat, kind: .off, hit: $0) }
                keys.removeAll()
                _ = hand.setKeys(keys)
            }
            let fingers = contact(at: beat)
            if let finger = fingers.first {
                _ = sensor.pressure(stage: finger.pressureStage, value: finger.deepPress, time: time)
            }
            guard let frame = sensor.update(fingers) else { continue }
            for var event in hand.frame(frame, at: time) {
                event.beat = beat
                take.append(event)
            }
        }
        return take
    }

    @MainActor func prepare(_ s: Studio) {
        s.loop.bars = beats / 4
        s.loop.bpm = bpm
        s.keymap = map
        s.select(scene)
        s.neural = settings
        s.pressureCurve = .gentle
        s.chordMix = chordMix
        s.volume = volume
        s.loop.load([score()], persist: false)
    }
}
