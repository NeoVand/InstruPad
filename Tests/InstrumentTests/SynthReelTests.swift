import AVFoundation
import XCTest

@testable import Instrument

/// "Low Sun" • 16 bars and a four-beat tail. Each part is a sequence of
/// keys or simulated touches, rendered through the live instrument's mixer.
final class SynthReelTests: XCTestCase {
    private let bpm = 92

    @MainActor func testLowSun() throws {
        let env = ProcessInfo.processInfo.environment
        let movie = env["PAD_SYNTH_FILM"]
        guard env["PAD_SYNTH_DEMO"] == "1" || movie == "1" || movie == "stills" else {
            throw XCTSkip("Opt-in synthesizer performance export")
        }
        let events = score()
        let voices = events.filter { $0.kind == .on }.flatMap { $0.hit.layers.compactMap(\.engine) }
        XCTAssertEqual(Set(voices), Set(SynthEngine.allCases))
        let mix = Scene(
            name: "Low Sun", layers: [], tone: 0.56, attack: 0.11, release: 0.38, vibrato: 0.06,
            reverb: 0.42, delay: 0.145, feedback: 0.25, compression: 0.27, drive: 0.025, delayBeats: 0.75)
        let url = URL(fileURLWithPath: ".build/SynthReel.wav")
        try Bounce.write(
            events, beats: 68, bpm: bpm, parameters: mix.parameters(bpm: bpm, volume: 0.89), to: url)
        let file = try AVAudioFile(forReading: url)
        XCTAssertEqual(file.length, Int64((68.0 * 48_000 * 60 / Double(bpm)).rounded()))
        let audio = try XCTUnwrap(AVAudioPCMBuffer(
            pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: audio)
        let channels = try XCTUnwrap(audio.floatChannelData)
        let bar = 4.0 * 48_000 * 60 / Double(bpm)
        for phrase in 0..<4 {
            let start = Int(Double(phrase * 4) * bar)
            let end = Int(Double((phrase + 1) * 4) * bar)
            var energy = 0.0
            var peak: Float = 0
            for i in start..<end {
                let left = channels[0][i], right = channels[1][i]
                peak = max(peak, abs(left), abs(right))
                energy += Double(left * left + right * right)
            }
            let rms = sqrt(energy / Double(2 * (end - start)))
            XCTAssertGreaterThan(rms, 0.012)
            XCTAssertLessThan(peak, 0.85)
            print(String(format: "Low Sun, phrase %d  RMS %.1f dBFS  peak %.1f dBFS",
                         phrase + 1, 20 * log10(rms), 20 * log10(Double(peak))))
        }
        if movie == "1" || movie == "stills" {
            try LowSunFilm().render(events, bpm: bpm, audio: audio, url: url, stills: movie == "stills")
        }
    }

    private func score() -> [BeatEvent] {
        var events = [BeatEvent]()
        var serial = 100
        func voice(_ engine: SynthEngine, _ gain: Double, _ pan: Double = 0, _ octave: Int = 0) -> Layer {
            var layer = Layer(engine.rawValue, gain, octave, pan: pan)
            layer.design = engine.recipes[0]
            return layer
        }
        func key(_ start: Double, _ note: Int, _ length: Double, _ layers: [Layer], _ strength: Double) {
            serial += 1
            let hit = Hit(
                id: serial, pitch: Double(note), velocity: 0.38 + 0.53 * strength, pressure: strength,
                slide: 0.27 + 0.26 * strength, x: 0.50, layers: layers, input: .keys)
            events.append(BeatEvent(beat: start, kind: .on, hit: hit))
            events.append(BeatEvent(beat: start + length, kind: .off, hit: hit))
        }

        // The right hand leans into a long note, lifts before the next
        // attack and rocks at just over 5 Hz only after the pitch settles.
        var settings = NeuralSettings()
        settings.depth = 0.36
        settings.motion = 0.42
        settings.tremoloAmount = 0.10
        func sing(_ start: Double, _ note: Int, _ length: Double, _ layers: [Layer], _ weight: Double,
                  scoop: Double = 0.08, glide: (at: Double, steps: Double)? = nil) {
            serial += 1
            var model = GestureModel()
            let steps = max(8, Int(length * 64))
            let frequency = 4.95 + Double(serial % 4) * 0.13
            for i in 0...steps {
                let t = Double(i) / Double(steps)
                let beat = length * t
                let seconds = beat * 60 / Double(bpm)
                let arc = sin(.pi * pow(t, 0.88))
                let swell = weight * (0.61 + 0.39 * arc - 0.31 * pow(t, 4))
                let rock = unit((seconds - 0.18) * 4) * arc * sin(2 * .pi * frequency * seconds)
                let y = 0.28 + 0.39 * arc + 0.04 * rock
                let x = Double(note - 54) / 32 + 0.007 * rock
                let finger = PadFinger(id: serial, x: x, y: y, pressure: swell, area: 0.18 + 0.29 * arc)
                var tone = model.predict([finger], at: seconds, settings: settings)[serial]
                tone?.aftertouch = Float(arc * weight * 0.63)
                var pitch = Double(note) - scoop * exp(-seconds * 19) + 0.105 * rock
                if let glide {
                    let u = unit((beat - glide.at) / 0.135 + 0.5)
                    pitch += glide.steps * u * u * (3 - 2 * u)
                }
                let hit = Hit(
                    id: serial, pitch: pitch, velocity: 0.74, pressure: swell, slide: y, x: x,
                    layers: layers, neural: tone, touch: TouchDynamics(finger, curve: .linear),
                    input: .pad, blend: .rise)
                let kind: BeatEvent.Kind = i == 0 ? .on : (i == steps ? .off : .move)
                events.append(BeatEvent(beat: start + beat, kind: kind, hit: hit))
            }
        }

        // Left hand. The top voice of each shell mostly walks by step.
        // A chromatic C#7(b9) in bar 12 pulls the tune back to F# minor.
        let harmony: [(bass: Int, shell: [Int])] = [
            (42, [52, 57, 61, 68]), (38, [54, 57, 61, 64]),
            (49, [56, 59, 64, 69]), (40, [52, 56, 61, 66]),
            (47, [54, 57, 62, 64]), (49, [52, 59, 64, 68]),
            (38, [54, 57, 61, 64]), (40, [54, 57, 59, 62]),
            (42, [52, 57, 61, 68]), (40, [52, 57, 61, 66]),
            (38, [54, 57, 61, 64]), (37, [53, 56, 59, 62]),
            (42, [52, 57, 61, 68]), (47, [54, 57, 62, 64]),
            (40, [54, 57, 61, 62]), (45, [52, 56, 59, 61]),
        ]
        let piano = [voice(.electric, 0.47, -0.19)]
        let bass = [voice(.prism, 0.51)]
        let rotor = [voice(.organ, 0.32, -0.22)]
        let brass = [voice(.simple, 0.32, 0.21)]
        let air = [voice(.band, 0.37, 0.17)]
        let reply = [voice(.dissolve, 0.41, 0.30)]
        for (bar, change) in harmony.enumerated() {
            let down = Double(4 * bar)
            let notes = change.shell
            let middle = (4...11).contains(bar)
            key(down + 0.014, change.bass, middle ? 0.91 : 2.26, bass, middle ? 0.71 : 0.59)
            if middle {
                key(down + 1.52, change.bass + 12, 0.30, bass, 0.48)
                key(down + 2.47, change.bass, 0.76, bass, 0.63)
                if bar % 2 == 1 { key(down + 3.72, harmony[bar + 1].bass, 0.14, bass, 0.38) }
            }
            switch bar {
            case 0...3, 12...15:
                let final = bar == 15
                for (i, note) in notes.enumerated() {
                    let offset = (final ? [0.02, 0.19, 0.38, 0.64] : [0.04, 0.26, 0.51, 1.02])[i]
                    key(down + offset, note, final ? 2.64 : 1.9 - offset, piano, 0.57 - Double(i) * 0.04)
                }
                if !final {
                    key(down + 2.51, bar == 14 ? 56 : notes[1], 0.68, piano, 0.46)
                    key(down + 3.01, notes[2], 0.46, piano, 0.37)
                }
                if bar >= 12 {
                    key(down + 0.12, notes[2], 2.57, air, 0.50)
                    key(down + 0.19, notes[0], 2.70, air, 0.44)
                }
            case 4...7:
                for (i, note) in notes.enumerated() {
                    key(down + 0.04 + Double(i) * 0.016, note, 1.21, rotor, 0.50)
                    let answer = bar == 7 && i == 1 ? 56 : note
                    key(down + 2.54 + Double(i) * 0.012, answer, 0.82, rotor, 0.45)
                }
                key(down + 1.75, notes[2], 0.19, brass, 0.51)
                key(down + 2.03, notes[3], 0.31, brass, 0.57)
            default:
                for (i, note) in notes.enumerated() {
                    key(down + Double(i) * 0.044, note, 2.98, air, 0.47)
                }
                for (i, offset) in [0.52, 1.28, 2.01, 2.79, 3.49].enumerated() {
                    let pitch = notes[[1, 2, 3, 2, 0][i]]
                    key(down + offset, pitch, 0.21, brass, i == 2 ? 0.55 : 0.40)
                }
            }
        }

        // Four short phrases. A rising third and a falling sixth move from
        // keys to the bowed ensemble, then the sync solo and the quiet reprise.
        typealias Note = (beat: Double, pitch: Int, length: Double, pressure: Double)
        func phrase(_ layers: [Layer], _ notes: [Note]) {
            for n in notes { sing(n.beat, n.pitch, n.length, layers, n.pressure) }
        }
        let opening = [voice(.electric, 0.55, 0.08), voice(.wave, 0.34, 0.17)]
        phrase(opening, [
            (0.78, 73, 0.56, 0.65), (1.51, 76, 1.17, 0.72), (2.99, 68, 0.35, 0.52),
            (3.53, 69, 0.38, 0.57), (4.06, 66, 1.23, 0.67), (5.56, 64, 0.34, 0.49),
            (6.01, 66, 0.40, 0.58), (6.53, 69, 0.79, 0.61), (7.52, 71, 0.33, 0.48),
            (8.01, 69, 1.24, 0.64), (9.54, 76, 0.72, 0.71), (10.52, 73, 0.36, 0.59),
            (11.03, 71, 0.81, 0.55), (12.11, 68, 1.25, 0.63), (13.48, 66, 0.27, 0.49),
            (13.86, 64, 0.90, 0.53),
        ])
        sing(15.33, 66, 0.62, reply, 0.54, glide: (0.39, 2))
        let bowed = [voice(.axis, 0.61, 0.04), voice(.simple, 0.18, -0.11)]
        sing(16.03, 69, 2.10, bowed, 0.74, scoop: 0.22, glide: (0.54, 2))
        phrase(bowed, [
            (18.54, 66, 0.48, 0.55), (19.26, 69, 0.58, 0.65),
            (20.03, 73, 1.29, 0.72), (21.55, 71, 0.38, 0.59), (22.01, 68, 0.86, 0.61),
            (23.56, 64, 0.35, 0.51), (24.04, 69, 0.73, 0.63), (24.98, 74, 0.42, 0.65),
            (25.54, 76, 0.43, 0.71), (26.01, 78, 1.46, 0.75), (27.53, 76, 0.32, 0.58),
            (28.02, 74, 1.16, 0.64), (29.53, 71, 1.43, 0.62),
        ])
        let solo = [voice(.sync, 0.45, -0.05), voice(.wave, 0.21, 0.12)]
        sing(31.56, 71, 1.61, solo, 0.69, scoop: 0.21, glide: (0.45, 2))
        phrase(solo, [
            (33.30, 76, 0.44, 0.62), (34.01, 78, 0.83, 0.69), (35.04, 76, 0.31, 0.58),
            (35.56, 69, 0.36, 0.48), (36.02, 73, 0.77, 0.67), (37.05, 71, 0.40, 0.51),
            (39.51, 69, 0.32, 0.48), (40.02, 74, 0.88, 0.61), (41.04, 76, 0.37, 0.58),
            (41.55, 78, 0.38, 0.67), (42.02, 81, 1.31, 0.72), (43.57, 78, 0.31, 0.53),
            (44.02, 77, 1.38, 0.64),
        ])
        sing(37.56, 69, 1.68, reply, 0.73, glide: (0.82, -3))
        phrase(reply, [(45.60, 68, 0.29, 0.60), (46.02, 71, 0.38, 0.65),
                       (46.52, 73, 0.31, 0.67), (47.00, 71, 0.64, 0.55)])
        let dusk = [voice(.wave, 0.48, 0.12), voice(.electric, 0.31, -0.11), voice(.axis, 0.21)]
        phrase(dusk, [
            (48.01, 69, 0.60, 0.65), (48.77, 73, 0.58, 0.64), (49.53, 76, 1.31, 0.73),
            (51.07, 73, 0.60, 0.54), (52.01, 74, 0.74, 0.64), (53.01, 71, 0.42, 0.56),
            (53.58, 78, 0.80, 0.69), (54.56, 76, 1.12, 0.61),
        ])
        sing(56.03, 73, 1.75, dusk, 0.64, glide: (0.68, -2))
        phrase(opening, [(58.39, 68, 0.50, 0.49), (59.18, 71, 0.52, 0.53)])
        sing(60.09, 69, 2.93, dusk, 0.64, scoop: 0.13)
        key(61.52, 76, 1.06, piano, 0.37)
        key(62.28, 81, 0.76, piano, 0.28)
        return events.sorted { $0.beat < $1.beat }
    }
}
