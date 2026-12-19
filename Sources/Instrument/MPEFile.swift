/// Build a lower-zone performance without opening a MIDI endpoint. Each
/// normalized gate owns its channel until released or stolen. In particular
/// two overlapping gates can share the same original fingertip ID.
enum MPEFile {
    private struct Step {
        enum Phase: Int { case release, attack, expression }
        let tick, gate: Int
        let phase: Phase
        var move = 0
    }

    static func messages(_ notes: [MIDINote], route: MPERoute) -> [SMFMessage] {
        var steps = [Step]()
        for (gate, note) in notes.enumerated() {
            guard note.hit.flowPart != .rhythm, note.start >= 0, note.end > note.start else { continue }
            steps.append(Step(tick: note.start, gate: gate, phase: .attack))
            for (i, move) in note.moves.enumerated() where move.tick >= note.start && move.tick < note.end {
                steps.append(Step(tick: move.tick, gate: gate, phase: .expression, move: i))
            }
            steps.append(Step(tick: note.end, gate: gate, phase: .release))
        }
        guard !steps.isEmpty else { return [] }
        // Stable ties keep the original chord and sensor order.
        steps.sort { $0.tick == $1.tick ? $0.phase.rawValue < $1.phase.rawValue : $0.tick < $1.tick }

        var encoder = MPEEncoder()
        var result = [SMFMessage]()
        var tick = 0
        func write(_ packet: [UInt32]) {
            for word in packet {
                let status = UInt8(truncatingIfNeeded: word >> 16)
                let first = UInt8(truncatingIfNeeded: word >> 8)
                // UMP reserves a third byte even for Channel Pressure. In
                // an SMF that padding would instead start a new delta time.
                let bytes = status & 0xf0 == 0xd0
                    ? [status, first] : [status, first, UInt8(truncatingIfNeeded: word)]
                result.append(SMFMessage(tick: tick, bytes: bytes))
            }
        }
        encoder.configure(send: write)

        // An attack may steal a channel. Release an older voice before any
        // new attacks, but erase an attack stolen within this same tick. A
        // file must never contain a zero-length note with its off before on.
        var starts = [(channel: UInt32, packet: [UInt32])]()
        func queueAttack(_ packet: [UInt32]) {
            let status = packet[0] >> 16
            let channel = status & 15
            if status & 0xf0 == 0x80 {
                if let i = starts.firstIndex(where: { $0.channel == channel }) {
                    starts.remove(at: i)
                } else {
                    write(packet)
                }
            } else {
                starts.append((channel, packet))
            }
        }
        for step in steps {
            if step.tick != tick || step.phase == .expression {
                for start in starts { write(start.packet) }
                starts.removeAll(keepingCapacity: true)
                tick = step.tick
            }
            let gate = step.gate
            switch step.phase {
            case .release:
                encoder.end(gate, send: write)
            case .attack:
                let note = notes[gate], hit = note.hit
                let values = hit.mpeExpression(route: route)
                encoder.begin(gate, pitch: hit.soundingPitch, velocity: note.velocity,
                              pressure: values.pressure, slide: values.timbre,
                              accompaniment: hit.flowPart != nil, send: queueAttack)
            case .expression:
                let hit = notes[gate].moves[step.move].hit
                let values = hit.mpeExpression(route: route)
                encoder.move(gate, pitch: hit.soundingPitch, pressure: values.pressure,
                             slide: values.timbre, send: write)
            }
        }
        // The final tick only has releases because every attack has a gate.
        return result
    }
}
