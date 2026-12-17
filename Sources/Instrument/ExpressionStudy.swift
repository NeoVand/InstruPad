import Foundation

extension Bounce {
    /// Four bars in D at 84 BPM. Every sound, including the accompaniment,
    /// starts as a fingertip on the same guided surface used in performance.
    static func expressionStudy() -> [BeatEvent] {
        var hand = HandEngine()
        hand.config.pressureCurve = nil
        hand.serial = 401
        hand.config.layers = Scene.undertow.layers
        hand.config.settings.enabled = true
        hand.config.settings.depth = 1
        let map = hand.config.map
        let secondsPerBeat = 60.0 / 84
        let steps = 96  // 134.4 sensor frames per second

        enum Stroke {
            case press, horizontal, pulses, vertical
            case tap(Double)
        }

        // Start beat, length in beats, D pentatonic lane, finger motion.
        // The lower hand enters only between the solo demonstrations.
        let phrase: [(Double, Double, Int, Stroke)] = [
            (0, 4.48, 5, .press),
            (4.55, 0.40, 6, .tap(0.48)), (4.97, 0.56, 7, .tap(0.62)),
            (4.48, 1.03, 0, .tap(0.31)), (5.23, 0.65, 3, .tap(0.27)),
            (5.53, 0.42, 8, .tap(0.54)),
            (6, 2.34, 9, .horizontal),
            (8.46, 0.45, 8, .tap(0.57)), (8.93, 0.43, 7, .tap(0.47)),
            (8.41, 1.13, 4, .tap(0.32)), (9.43, 0.47, 6, .tap(0.46)),
            (8.82, 0.87, 0, .tap(0.28)), (9.19, 0.67, 2, .tap(0.24)),
            (9.98, 2.49, 7, .pulses),
            (12.53, 0.41, 6, .tap(0.50)), (12.97, 0.46, 4, .tap(0.42)),
            (13.51, 1.99, 5, .vertical),
            (13.27, 1.11, 0, .tap(0.30)), (13.65, 1.02, 2, .tap(0.26)),
            (13.94, 0.93, 3, .tap(0.25)),
        ]

        func smooth(_ t: Double) -> Double {
            let x = unit(t)
            return x * x * (3 - 2 * x)
        }

        var score = [BeatEvent]()
        for frame in 0..<(16 * steps) {
            let beat = Double(frame) / Double(steps)
            let time = beat * secondsPerBeat
            var fingers = [PadFinger]()
            for (id, stroke) in phrase.enumerated() {
                let (start, length, lane, movement) = stroke
                let age = beat - start
                guard age >= 0 && age < length else { continue }
                let t = age / length
                let seconds = age * secondsPerBeat
                let arc = sin(.pi * t)
                var x = map.center(lane)
                var y = 0.46
                let pressure: Double
                switch movement {
                case .press:
                    // One stationary D4. Cross into a deep press, then stay
                    // there for two seconds before releasing the fingertip.
                    let load = smooth((age - 0.12) / 1.23) * smooth((length - age) / 0.28)
                    y = 0.22
                    pressure = 0.16 + 0.84 * load
                case .horizontal:
                    // A linear sweep from 2.5 to 8 Hz. Its integral gives the
                    // phase. Remain inside the middle half of the B4 lane.
                    let cycles = seconds * (2.5 + 0.5 * (8 - 2.5) * t)
                    x += 0.021 * sin(2 * .pi * cycles) * smooth(t * 8) * smooth((1 - t) * 8)
                    pressure = 0.64
                case .pulses:
                    // Five eighth-note accents without lifting or moving.
                    let pulse = 0.5 - 0.5 * cos(4 * .pi * age)
                    let accent = 0.63 + 0.11 * sin(2 * .pi * age)
                    pressure = 0.16 + accent * pulse * pulse
                case .vertical:
                    // Rock front to back in sixteenths over the closing D.
                    y += 0.11 * sin(8 * .pi * age) * arc
                    pressure = 0.14 + 0.54 * smooth(t * 5) * smooth((1 - t) * 1.46)
                case .tap(let weight):
                    pressure = weight * (0.62 + 0.38 * arc)
                    y += 0.14 * arc
                }
                let deep = smooth((pressure - 0.78) / 0.21)
                fingers.append(
                    PadFinger(
                        id: id + 1, x: x, y: y, pressure: pressure,
                        area: 0.13 + pressure * 0.53, deepPress: deep, timestamp: time,
                        pressureStage: deep == 1 ? 2 : (deep > 0 ? 1 : 0)))
            }
            for var event in hand.frame(fingers, at: time) {
                event.beat = beat
                score.append(event)
            }
        }
        return score
    }
}

extension Bounce {
    /// Three notes trade the lead without lifting. In the opening chord all
    /// three are already at full level, isolating the extra pressure travel.
    static func aftertouchStudy(depth: Double = 1) -> [BeatEvent] {
        var hand = HandEngine()
        hand.config.pressureCurve = PressureCurve(light: 0.18, full: 0.57, sensitivity: 0.65)
        hand.config.settings.aftertouch.depth = unit(depth)
        hand.config.settings.coupling = 0
        hand.config.layers = Scene.undertow.layers
        let lanes = [[0, 3, 7], [2, 4, 8], [1, 5, 9], [0, 3, 6]]
        var score = [BeatEvent]()
        for i in 0..<(16 * 90) {
            let beat = Double(i) / 90
            let bar = Int(beat / 4)
            let phase = beat - Double(bar * 4)
            let time = beat * 0.75
            var fingers = [PadFinger]()
            for voice in 0..<3 {
                let age = phase - Double(voice) * 0.085
                guard age >= 0, phase < 3.90 - 0.05 * Double(voice) else { continue }
                let focus = [2, 1, 0][(voice + bar) % 3]
                let middle = 0.75 + Double(focus) * 1.10
                let lean = pow(cos(.pi * 0.5 * unit(abs(phase - middle) / 0.65)), 2)
                let base = bar == 0 ? 0.57 : 0.38 + 0.08 * Double(voice)
                let load = base + (0.87 - base) * lean
                let lane = lanes[bar][voice]
                fingers.append(
                    PadFinger(
                        id: voice, x: hand.config.map.center(lane), y: 0.40 + 0.09 * Double(voice),
                        pressure: load, area: 0.32, timestamp: time))
            }
            for var event in hand.frame(fingers, at: time) {
                event.beat = beat
                score.append(event)
            }
        }
        return score
    }
}
