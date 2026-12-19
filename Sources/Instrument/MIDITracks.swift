import Foundation

/// Editable, instrument-independent notes. Split roles even when recorded
/// in the same pass so a DAW can give each of them a different sound.
enum MIDITracks {
    enum Role: String, CaseIterable {
        case melody = "Melody", chords = "Chords", arp = "Arp", duet = "Duet", drums = "Drums"

        init(_ hit: Hit) {
            if hit.flowPart != nil { self = hit.flowPart == .rhythm ? .drums : .duet }
            else if hit.arpeggiated == true { self = .arp }
            else { self = hit.playbackInput == .chords ? .chords : .melody }
        }
    }

    struct Part {
        let take: Int
        let role: Role
        let notes: [Key]
        var name: String { String(format: "%02d ", take + 1) + role.rawValue }

        func track(channel: Int) -> SMFTrack {
            let ch = UInt8(role == .drums ? 9 : channel)
            var messages = [SMFMessage]()
            for note in notes {
                messages.append(SMFMessage(tick: note.start, bytes: [0x90 | ch, note.pitch, note.velocity]))
                messages.append(SMFMessage(tick: note.end, bytes: [0x80 | ch, note.pitch, 64]))
            }
            messages.sort {
                if $0.tick != $1.tick { return $0.tick < $1.tick }
                return $0.bytes[0] < $1.bytes[0] // Release before re-strike.
            }
            return SMFTrack(name: name, messages: messages)
        }
    }

    struct Key {
        let start: Int
        var end: Int
        let pitch: UInt8
        var velocity: UInt8
    }

    static func tracks(_ parts: [Part]) -> [SMFTrack] {
        let channels = (0..<16).filter { $0 != 9 }
        var next = 0
        return parts.map { part in
            let track = part.track(channel: channels[next % channels.count])
            if part.role != .drums { next += 1 }
            return track
        }
    }

    static func arrange(_ notes: [MIDINote], bpm: Int) -> [Part] {
        let takes = Dictionary(grouping: notes, by: \.take)
        var parts = [Part]()
        for take in takes.keys.sorted() {
            let roles = Dictionary(grouping: takes[take]!) { Role($0.hit) }
            for role in Role.allCases {
                guard let notes = roles[role] else { continue }
                let keys = notes.flatMap { Self.keys(for: $0, role: role, bpm: bpm) }.sorted { $0.start < $1.start }
                // Retuning may collapse two fingers to one key. A later
                // release must never cut the surviving finger off early.
                var last = [UInt8: Int]()
                var merged = [Key]()
                for var key in keys {
                    if let i = last[key.pitch], key.start < merged[i].end {
                        key.end = max(key.end, merged[i].end)
                        if key.start == merged[i].start {
                            merged[i].end = key.end
                            merged[i].velocity = max(key.velocity, merged[i].velocity)
                            continue
                        }
                        merged[i].end = key.start
                    }
                    last[key.pitch] = merged.count
                    merged.append(key)
                }
                parts.append(Part(take: take, role: role, notes: merged))
            }
        }
        return parts
    }

    private static func keys(for note: MIDINote, role: Role, bpm: Int) -> [Key] {
        func pitch(_ hit: Hit) -> UInt8 { UInt8(min(127, max(0, hit.pitch.rounded()))) }
        let velocity = UInt8(max(1, (127 * unit(note.velocity)).rounded()))
        var key = Key(start: note.start, end: note.end, pitch: pitch(note.hit), velocity: velocity)
        if role == .drums {
            if let patch = note.hit.layers.first?.patch, let drum = Drum(rawValue: patch) {
                // General MIDI 1 ends at 81. Use maracas for our extended shaker.
                let lane = drum == .shaker ? 70 : drum.lane
                return [Key(start: key.start, end: key.end, pitch: UInt8(lane), velocity: velocity)]
            }
            return [key]
        }
        if role == .arp, let target = note.moves.last {
            // An arpeggio with portamento starts on the *previous* step.
            // Use the landing rather than exporting a row of wrong attacks.
            return [Key(start: key.start, end: key.end, pitch: pitch(target.hit), velocity: velocity)]
        }
        guard role == .melody, !note.moves.isEmpty else { return [key] }
        var run = [Key]()
        func step(to hit: Hit, at tick: Int) {
            guard pitch(hit) != key.pitch, tick < note.end else { return }
            if tick > key.start {
                key.end = tick
                run.append(key)
            }
            key = Key(start: tick, end: note.end, pitch: pitch(hit), velocity: velocity)
        }
        // Carry stepped note changes exactly. With continuous slides, keep
        // only a settled destination (60 ms within 30 cents). Never unfold
        // little bends or a fast glissando into a spray of sixteenths.
        let dwell = max(1, Int((Double(MIDIWriter.ppq * bpm) * 0.001).rounded()))
        var candidate: MIDIMove?
        for move in note.moves {
            if let held = candidate, move.tick - held.tick >= dwell {
                step(to: held.hit, at: held.tick)
                candidate = nil
            }
            if move.hit.strikes != nil {
                step(to: move.hit, at: move.tick)
                candidate = nil
            } else if pitch(move.hit) == key.pitch || abs(move.hit.pitch - move.hit.pitch.rounded()) > 0.3 {
                candidate = nil
            } else if candidate.map({ pitch($0.hit) }) != pitch(move.hit) {
                candidate = move
            }
        }
        if let held = candidate, note.end - held.tick >= dwell { step(to: held.hit, at: held.tick) }
        run.append(key)
        return run
    }
}
