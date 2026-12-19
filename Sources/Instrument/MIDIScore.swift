import Foundation

struct MIDIMove {
    let tick: Int
    let hit: Hit
}

struct MIDINote {
    let start, end: Int
    let hit: Hit
    let velocity: Double
    let moves: [MIDIMove]
    let take: Int
}

enum MIDIFormat: String, CaseIterable {
    case tracks = "Tracks"
    case mpe = "MPE"
}

/// Copy-on-write snapshot of the saved gestures. No view, MIDI endpoint,
/// playback cursor or local synth state escapes onto the file queue.
struct MIDIScore {
    struct Take {
        let index: Int
        let level: Double
        let events: [BeatEvent]
    }
    let takes: [Take]
    let map: Keymap
    let bpm: Int
    let beats: Int
    let route: MPERoute
    let chords, duet: Double

    private struct Gate {
        let order, start: Int
        let hit: Hit
        let velocity: Double
        var moves: [MIDIMove] = []
    }

    /// Split the same physical finger on the same attacks as live MPE.
    /// A Guided slide is one continuous voice here. The notes-only pass
    /// can still find its individual scale steps from the move history.
    func notes() -> [MIDINote] {
        let limit = beats * MIDIWriter.ppq
        var result = [MIDINote?]()
        for take in takes {
            var gates = [Int: Gate]()
            func finish(_ id: Int, at tick: Int) {
                guard let gate = gates.removeValue(forKey: id) else { return }
                let end = min(limit, max(gate.start + 1, tick))
                // Quantization can put a final motion sample on the same
                // tick as the release. Never bend a reassigned channel.
                var moves = gate.moves
                while let last = moves.last, last.tick >= end { moves.removeLast() }
                result[gate.order] = MIDINote(start: gate.start, end: end, hit: gate.hit,
                                              velocity: gate.velocity, moves: moves, take: take.index)
            }
            for event in take.events {
                if Task.isCancelled { return [] }
                let tick = Int((min(Double(beats), max(0, event.beat)) * Double(MIDIWriter.ppq)).rounded())
                var hit = event.hit
                let attack = event.kind == .on || event.repeatAttack ||
                    (event.kind == .move && hit.strikes != nil && hit.source?.mode == .snap)
                if event.kind == .off || attack { finish(hit.id, at: tick) }
                guard event.kind != .off, tick < limit else { continue }
                if hit.flowPart != .rhythm {
                    let source = hit.source ?? Keymap(scale: .major, mode: .glide)
                    hit.pitch = map.adapt(hit.pitch, from: source)
                }
                if attack {
                    let mix = hit.flowPart != nil ? duet :
                        hit.playbackInput == .chords ? chords * (hit.chordLevel ?? 1) : 1
                    let gain = take.level * mix
                    guard gain > 0 else { continue }
                    // Preserve simultaneous attack order for the zone allocator
                    // even when the last note of a chord is released first.
                    gates[hit.id] = Gate(order: result.count, start: tick, hit: hit, velocity: unit(hit.velocity * gain))
                    result.append(nil)
                } else if hit.flowPart != .rhythm {
                    gates[hit.id]?.moves.append(MIDIMove(tick: tick, hit: hit))
                }
            }
            for id in gates.keys.sorted() { finish(id, at: limit) }
        }
        return result.compactMap { $0 }.sorted { $0.start < $1.start }
    }
}
