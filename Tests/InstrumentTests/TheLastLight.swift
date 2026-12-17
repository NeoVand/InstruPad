import Foundation

@testable import Instrument

/// An original eight-bar study in D minor, 6/8. One eighth lasts exactly
/// 50 sensor samples. Preserve the time of each gesture for both the movie
/// and the audio engine, including when a note changes between video frames.
enum TheLastLight {
    static let seconds = 22
    static let rate = 120
    static let map = Keymap(root: 2, octave: 1, scale: .minor)
    static let scene = Scene(
        name: "The Last Light", layers: [Layer(13, 0.64, pan: 0.07)],
        tone: 0.51, attack: 0.14, release: 0.42, vibrato: 0, reverb: 0.54,
        delay: 0.065, feedback: 0.26, compression: 0.34, drive: 0.025, delayBeats: 0.5)

    // Each row is a bow stroke. Adjacent pitches within it share a finger.
    // The onset of rocking, speed and depth all vary with the phrase.
    private struct Bow {
        let end, pressure, hz, width: Double
        let notes: [(Double, Int)]

        init(_ notes: [(Double, Int)], _ end: Double, _ pressure: Double, _ hz: Double, _ width: Double) {
            self.notes = notes
            self.end = end
            self.pressure = pressure
            self.hz = hz
            self.width = width
        }
    }

    private static let bows: [Bow] = [
        Bow([(0.48, 2), (1.46, 3), (2.05, 4)], 5.97, 0.75, 5.16, 0.018),
        Bow([(6, 5), (6.96, 4)], 7.94, 0.64, 5.25, 0.011),
        Bow([(7.92, 2)], 10.96, 0.71, 5.07, 0.016),
        Bow([(10.94, 0), (11.46, 1), (12, 2)], 13.29, 0.63, 5.2, 0.012),
        Bow([(13.24, 6), (15.06, 7), (16.03, 6)], 16.98, 0.75, 5.43, 0.014),
        Bow([(17, 4), (18.02, 3)], 21.14, 0.76, 5.31, 0.019),
        Bow([(21.09, 1)], 22.11, 0.60, 5.04, 0.010),
        Bow([(22.15, 3), (23.02, 4), (24.05, 5)], 25.44, 0.73, 5.32, 0.014),
        Bow([(25.40, 7)], 29.96, 0.83, 5.62, 0.021),
        Bow([(30.04, 9), (32.02, 8), (33.04, 7)], 35.12, 0.80, 5.54, 0.017),
        Bow([(35.06, 4), (36.05, 5)], 38.25, 0.74, 5.23, 0.018),
        Bow([(38.17, 2), (39.04, 3), (40.01, 2), (40.98, 1)], 42.07, 0.67, 5.2, 0.012),
        Bow([(42.01, 0)], 47.26, 0.71, 4.96, 0.017),
    ]

    private static func ease(_ value: Double) -> Double {
        let v = unit(value)
        return v * v * (3 - 2 * v)
    }

    private static func contacts(_ t: Double) -> [PadFinger] {
        let beat = t * 2.4
        var fingers = [PadFinger]()
        for (index, bow) in bows.enumerated() {
            let start = bow.notes[0].0
            guard start <= beat, beat < bow.end else { continue }
            let age = (beat - start) / 2.4
            let u = (beat - start) / (bow.end - start)
            let note = bow.notes.last(where: { $0.0 <= beat }) ?? bow.notes[0]
            let next = bow.notes.first(where: { $0.0 > beat })?.0 ?? bow.end
            var x = map.center(bow.notes[0].1)
            for (arrival, lane) in bow.notes.dropFirst() {
                x += (map.center(lane) - x) * ease((beat - arrival + 0.16) / 0.26)
            }
            let rock = ease((beat - note.0 - 0.13) / 0.64) * ease((next - beat) / 0.55)
            let cycles = bow.hz * age + 0.095 * age * age + 0.035 * sin(age * 4.3)
            x += rock * bow.width * sin(2 * .pi * cycles)
            let stroke = sin(.pi * u)
            let bowing = ease(age / 0.14) * ease((bow.end - beat) / (index == bows.count - 1 ? 2.1 : 0.38))
            let load = 0.38 + (bow.pressure - 0.38) * bowing * (0.68 + 0.32 * stroke)
            let shape = ContactFootprint(major: 12 + 6 * load, minor: 7 + 4 * load, angle: 1.26 + 0.47 * u)
            fingers.append(
                PadFinger(
                    id: index + 1, x: x, y: 0.59 + 0.12 * stroke + 0.042 * sin(1.35 * t),
                    pressure: load, area: 0.26 + load * 0.4, timestamp: t, footprint: shape))
        }
        return fingers
    }

    private static func accompaniment() -> [BeatEvent] {
        var events = [BeatEvent]()
        var serial = 200
        func play(_ beat: Double, _ midi: Int, _ duration: Double, _ gain: Double, cello: Bool) {
            serial += 1
            let pitchClass = (midi - map.root + 12) % 12
            let lane = map.scale.steps.firstIndex(of: pitchClass) ?? 0
            let position = map.center(!cello && lane < 3 && midi >= 62 ? lane + 7 : lane)
            let layer = cello ? Layer(14, gain, pan: -0.26) : Layer(3, gain, pan: 0.32)
            let hit = Hit(
                id: serial, pitch: Double(midi), velocity: cello ? 0.57 : 0.64,
                pressure: cello ? 0.43 : 0.32, slide: cello ? 0.22 : 0.425,
                x: position, layers: [layer], source: map, input: .chords)
            events.append(BeatEvent(beat: beat / 2.4, kind: .on, hit: hit))
            events.append(BeatEvent(beat: (beat + duration) / 2.4, kind: .off, hit: hit))
        }
        // A descending bass under the first phrase, a climb into the high F,
        // and a suspended ninth resolving above the final open fifth.
        let bars: [(bass: Int, inner: Int, plucks: [Int])] = [
            (38, 45, [50, 57, 64, 65, 57]), (46, 53, [53, 57, 62, 65, 62]),
            (45, 53, [53, 60, 65, 69, 60]), (48, 55, [52, 55, 62, 64, 55]),
            (43, 50, [50, 58, 65, 69, 62]), (41, 50, [53, 57, 62, 65, 57]),
            (46, 53, [53, 58, 62, 55, 64]), (38, 45, [50, 57, 64, 65, 62]),
        ]
        for (i, bar) in bars.enumerated() {
            let start = Double(i * 6)
            let length = i == 6 ? 2.92 : (i == 7 ? 5.24 : 5.72)
            play(start, bar.bass, length, i == 4 ? 0.46 : 0.39, cello: true)
            play(start + 0.09, bar.inner, length - 0.15, 0.21, cello: true)
            if i == 6 {
                play(start + 3, 48, 2.87, 0.38, cello: true)
                play(start + 3.04, 55, 2.69, 0.21, cello: true)
            }
            for (j, delay) in [0.025, 0.97, 1.99, 3.055, 4.53].enumerated() {
                let gain = [0.60, 0.46, 0.35, 0.47, 0.32][j] * (i == 7 ? 0.74 : 1)
                play(start + delay, bar.plucks[j], 0.86, gain, cello: false)
            }
        }
        return events
    }

    /// Times are expressed in seconds for a 60 BPM export clock.
    static func score() -> [BeatEvent] {
        var hand = HandEngine()
        hand.config.map = map
        hand.config.layers = scene.layers
        hand.config.pressureCurve = .balanced
        hand.config.settings.profile = .bow
        hand.config.settings.vibratoCents = 37
        hand.config.settings.lfoAmount = 0.12
        hand.config.settings.tremoloAmount = 0
        hand.config.settings.coupling = 0
        var events = accompaniment()
        var prior = [PadFinger]()
        for tick in 0..<(seconds * rate) {
            let t = Double(tick) / Double(rate)
            var fingers = contacts(t)
            for i in fingers.indices {
                if let prev = prior.first(where: { $0.id == fingers[i].id }) {
                    fingers[i].velocityX = (fingers[i].x - prev.x) * Double(rate)
                    fingers[i].velocityY = (fingers[i].y - prev.y) * Double(rate)
                }
            }
            prior = fingers
            for var event in hand.frame(fingers, at: t) {
                event.beat = t
                events.append(event)
            }
        }
        return events.sorted { $0.beat < $1.beat }
    }
}
