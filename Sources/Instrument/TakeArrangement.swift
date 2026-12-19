import Foundation

/// Replay the hand into a private Duet clock, without starting the audio
/// engine or asking the player to perform the take again.
enum TakeArrangement {
    static func make(_ events: [BeatEvent], settings: FlowSettings, map: Keymap, bpm: Int, bars: Int) -> [BeatEvent] {
        guard [1, 2, 4, 8, 16].contains(bars), (20...300).contains(bpm), map.isPlayable,
              settings.fill > 0, settings.fill <= 1, settings.mix > 0, settings.mix <= 1,
              !events.isEmpty, events.count <= 524_288 else { return [] }
        let beats = Double(bars * 4)
        let seconds = 60 / Double(bpm)
        let end = beats * seconds
        var engine = FlowEngine()
        var partner = settings
        partner.enabled = true
        _ = engine.configure(partner, map: map, transport: FlowTransport(bpm: bpm, anchor: 0), at: 0)

        var result = [BeatEvent]()
        func append(_ batch: [BeatEvent], at beat: Double) {
            for var event in batch {
                event.beat = beat
                result.append(event)
            }
        }

        // Merge sensor and keyboard timestamps with real musical deadlines.
        // No polling grid to erase swing, short gates or the player's timing.
        var held = [Hit]()
        var serial = 90_000_000
        var cursor = 0, wakes = 0
        var wake = Double.infinity, last = 0.0
        while true {
            // Previously printed partners must not train a reply, shorten a
            // rest or change the time at which the next attack is scheduled.
            while cursor < events.count && events[cursor].hit.flowPart != nil { cursor += 1 }
            let beat = cursor < events.count ? events[cursor].beat : beats
            guard beat >= last, beat <= beats, !Task.isCancelled else { return [] }
            let input = beat * seconds
            let time = min(input, wake)
            if time >= end - 1e-9 { break }

            // Resolve a chord or a whole sensor frame together. The hand
            // gets first choice of notes on an exact tie with the clock.
            if input <= time + 1e-9 {
                last = beat
                var repeated = false
                while cursor < events.count && events[cursor].beat == beat {
                    let event = events[cursor]
                    cursor += 1
                    guard event.hit.flowPart == nil else { continue }
                    var hit = event.hit
                    let slot = held.firstIndex { $0.id == hit.id }
                    if event.kind == .off {
                        if let slot { held.remove(at: slot) }
                        continue
                    }
                    guard event.kind == .on || slot != nil else { continue }
                    let source = hit.source ?? Keymap(scale: .major, mode: .glide)
                    guard source.isPlayable, (0...160).contains(hit.pitch), (0...1).contains(hit.x),
                          (0...1).contains(hit.slide), (0...1).contains(hit.pressure),
                          (0...1).contains(hit.touch?.level ?? 0) else { return [] }
                    hit.input = hit.playbackInput
                    // Printed arpeggios store one gate at a time, not the
                    // held grip. Let Echo and Mirror hear that melodic line.
                    if hit.input == .chords && hit.arpeggiated == true { hit.input = .keys }
                    hit.pitch = map.adapt(hit.pitch, from: source)
                    if let slot { held[slot] = hit }
                    else { held.append(hit) }
                    guard held.count <= 128 else { return [] }
                    repeated = repeated || event.repeatAttack
                }
                append(engine.listen(held, at: time, repeatAttack: repeated), at: time / seconds)
            }
            if wake <= time + 1e-9 {
                // Far beyond 64 beats of sixteenths plus releases. Never
                // return a partially generated take if a bad clock spins.
                wakes += 1
                guard wakes <= 4_096 else { return [] }
                append(engine.advance(at: time, serial: &serial), at: time / seconds)
            }
            wake = engine.delay(at: time).map { time + $0 } ?? .infinity
        }
        append(engine.stop(), at: beats)
        guard !result.isEmpty, !Task.isCancelled else { return [] }
        result[0].partner = settings.voice
        do { try PerformanceFile.validateTakes([result], bars: bars) }
        catch { return [] }
        return result
    }
}
