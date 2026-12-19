import Foundation

extension Bounce {
    /// Original single-finger study in D. There is no backing score. The
    /// companion receives the same stream of notes and lifts as it does live.
    static func duetStudy(bypass: Bool = false, piano: Bool = false, follow: Bool = false) -> [BeatEvent] {
        let map = Keymap()
        var hand = HandEngine()
        hand.config.layers = piano ? Scene.stillwater.layers : [Layer(13, 0.66, pan: 0.10)]
        if !piano {
            hand.config.pressureCurve = .balanced
            hand.config.settings.profile = .bow
            hand.config.settings.vibratoCents = 30
            hand.config.settings.lfoAmount = 0.14
        }
        let settings = FlowSettings(enabled: !bypass, follow: follow)
        var duet = FlowEngine()
        let transport = follow ? FlowTransport() : FlowTransport(bpm: 92, anchor: 0)
        var score = [BeatEvent]()
        // Beat, length, pad lane, peak load. Slow shifts stay on one finger.
        let notes: [(start: Double, length: Double, lane: Int, pressure: Double)] = [
            (0, 0.68, 5, 0.71), (0.77, 0.55, 6, 0.66), (1.50, 1.78, 7, 0.78),
            (4, 0.61, 5, 0.67), (4.75, 0.60, 6, 0.70), (5.50, 1.39, 8, 0.76),
            (8, 1.83, 9, 0.80), (10, 0.46, 8, 0.66), (10.5, 0.88, 7, 0.71),
            (12, 0.45, 6, 0.62), (12.5, 0.42, 5, 0.64), (13, 1.55, 4, 0.72),
            (16, 0.78, 5, 0.69), (16.83, 0.51, 6, 0.72), (17.5, 2.20, 7, 0.79),
            (20, 0.42, 8, 0.65), (20.5, 0.42, 9, 0.71), (21, 2.06, 10, 0.79),
            (24, 1.3, 9, 0.72), (25.5, 0.46, 8, 0.69), (26, 0.82, 7, 0.73),
            (27, 0.70, 6, 0.66), (28, 2.12, 5, 0.69),
        ]
        for tick in 0...32 * 96 {
            let b = Double(tick) / 96
            let t = b * 60 / 92
            func append(_ events: [BeatEvent]) {
                for var event in events {
                    event.beat = b
                    score.append(event)
                }
            }
            if tick == 0 {
                append(duet.configure(settings, map: map, transport: transport, at: t))
            }
            var contacts = [PadFinger]()
            if let n = notes.last(where: { $0.start <= b }), b < n.start + n.length {
                let age = b - n.start
                let arc = sin(.pi * age / n.length)
                let swell = unit(age / 0.14) * unit((n.length - age) / 0.23)
                let pressure: Double
                if piano {
                    // A tap has a fast strike and a slow unload. Use the
                    // factory curve and the same lanes as the bowed version.
                    pressure =
                        n.pressure * (0.96 + 0.10 * unit(age / 0.026) - 0.08 * age / n.length)
                        * (0.74 + 0.26 * unit((n.length - age) / 0.12))
                } else {
                    pressure = 0.32 + (n.pressure - 0.32) * (0.78 + 0.22 * arc) * swell
                }
                let rock = piano ? 0 : unit((age - 0.33) / 0.29) * swell
                var x = map.center(n.lane) + 0.014 * rock * sin(2 * .pi * 5.1 * t)
                if n.start == 17.5 { x += unit((age - 1.05) / 0.25) / Double(map.count) }
                contacts = [
                    PadFinger(
                        id: 1, x: x, y: 0.42 + 0.30 * arc,
                        pressure: pressure, area: 0.33, timestamp: t)
                ]
            }
            append(hand.frame(contacts, at: t))
            append(duet.listen(Array(hand.active.values), at: t))
            append(duet.advance(at: t, serial: &hand.serial))
        }
        return score
    }
}
