import Foundation

/// A single unbroken contact. The guide reads the very same gesture the
/// renderer hears, including the pitch guide and both pressure harmonies.
struct TouchPractice {
    static func score(_ map: Keymap, lane: Int) -> [BeatEvent] {
        var hand = HandEngine()
        hand.serial = 120_000_000
        hand.config.map = map
        hand.config.layers = Scene.silk.layers
        hand.config.pressureCurve = PressureCurve(light: 0.24, full: 0.76, sensitivity: 0.42)
        let start = min(map.count - 1, max(0, lane))
        let step = (start <= map.count / 2 ? 1.0 : -1.0) / Double(map.count)
        var events = [BeatEvent]()
        events.reserveCapacity(300)
        for frame in 0...282 {
            let time = Double(frame) / 60
            let beat = time * Double(DuetLessonPhrase.bpm) / 60
            func ease(_ from: Double, _ to: Double) -> Double {
                let x = unit((beat - from) / (to - from))
                return x * x * (3 - 2 * x)
            }

            // D, E, F♯, E, D from the middle of the factory map. Return
            // home before leaning in so the deep click never pulls pitch.
            let travel = ease(0.77, 1.13) + ease(1.30, 1.65) - ease(2.30, 2.65) - ease(2.83, 3.16)
            let x = map.center(start) + step * travel
            let weight = 0.36 + 0.20 * ease(0, 0.62) + 0.05 * ease(1.15, 1.68) - 0.11 * ease(2, 3)
                + 0.14 * ease(3, 4.3) + 0.08 * ease(4.5, 5.45) - 0.48 * ease(6.25, 7.51)
            let stage = (5.25..<6.56).contains(beat) ? 2 : ((4.0..<6.94).contains(beat) ? 1 : 0)
            let finger = PadFinger(id: 1, x: x, y: 0.35 + 0.13 * travel + 0.36 * ease(3, 5.5),
                                   pressure: weight, area: 0.08 + 0.43 * weight,
                                   deepPress: stage == 2 ? 1 : (stage == 1 ? 0.30 : 0),
                                   timestamp: time, pressureStage: stage)
            for var event in hand.frame(frame == 282 ? [] : [finger], at: time) {
                event.beat = beat
                events.append(event)
            }
        }
        return events
    }
}
