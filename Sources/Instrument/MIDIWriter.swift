import Foundation

/// Absolute quarter-note ticks and a complete MIDI channel message.
struct SMFMessage: Equatable {
    let tick: Int
    let bytes: [UInt8]
}

struct SMFTrack: Equatable {
    let name: String
    let messages: [SMFMessage]
}

/// Standard MIDI File format 1. Keep track boundaries, including rests,
/// identical so all parts loop together when imported into a sequencer.
enum MIDIWriter {
    static let ppq = 960

    enum Failure: LocalizedError {
        case timing, tracks, name, message, length

        var errorDescription: String? {
            switch self {
            case .timing: return "Choose 1–16 bars in 4/4 and a tempo of 20–300 BPM."
            case .tracks: return "Choose at least one MIDI track and at most 65,534."
            case .name: return "A MIDI track needs a nonempty, single-line name."
            case .message: return "A MIDI message is invalid or outside the loop."
            case .length: return "A track is too large for a MIDI file."
            }
        }
    }

    static func encode(_ tracks: [SMFTrack], bpm: Int, beats: Int) throws -> Data {
        guard (20...300).contains(bpm), (4...64).contains(beats), beats.isMultiple(of: 4)
        else { throw Failure.timing }
        guard !tracks.isEmpty, tracks.count < Int(UInt16.max) else { throw Failure.tracks }
        let end = beats * ppq
        var file = Data("MThd".utf8)
        file.integer(6, width: 4)
        file.integer(1, width: 2)
        file.integer(tracks.count + 1, width: 2)
        file.integer(ppq, width: 2)

        // In format 1, global tempo and meter live together on track zero.
        for index in 0...tracks.count {
            let name = index == 0 ? "Conductor" : tracks[index - 1].name
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !name.utf8.contains(where: { $0 < 32 || $0 == 127 }) else { throw Failure.name }
            var body = Data([0, 0xff, 0x03])
            try body.variable(name.utf8.count)
            body.append(contentsOf: name.utf8)
            var position = 0
            if index == 0 {
                body.append(contentsOf: [0, 0xff, 0x51, 3])
                body.integer((60_000_000 + bpm / 2) / bpm, width: 3)
                body.append(contentsOf: [0, 0xff, 0x58, 4, 4, 2, 24, 8])
            } else {
                // Do not sort equal ticks. A bend, note release, channel
                // reset and another strike can all occupy one instant.
                for event in tracks[index - 1].messages {
                    guard event.tick >= position, event.tick <= end,
                          let status = event.bytes.first, (0x80...0xef).contains(status),
                          event.bytes.count == ((0xc0...0xdf).contains(status) ? 2 : 3),
                          event.bytes.dropFirst().allSatisfy({ $0 < 128 }) else { throw Failure.message }
                    try body.variable(event.tick - position)
                    body.append(contentsOf: event.bytes)
                    position = event.tick
                }
            }
            try body.variable(end - position)
            body.append(contentsOf: [0xff, 0x2f, 0])
            guard body.count <= Int(UInt32.max) else { throw Failure.length }
            file.append(contentsOf: "MTrk".utf8)
            file.integer(body.count, width: 4)
            file.append(body)
        }
        return file
    }
}

private extension Data {
    mutating func integer(_ value: Int, width: Int) {
        for i in (0..<width).reversed() { append(UInt8(truncatingIfNeeded: value >> (8 * i))) }
    }

    /// MIDI variable-length quantity, most significant group first.
    mutating func variable(_ value: Int) throws {
        guard (0...0x0fff_ffff).contains(value) else { throw MIDIWriter.Failure.length }
        for shift in [21, 14, 7] where value >> shift != 0 {
            append(0x80 | UInt8((value >> shift) & 0x7f))
        }
        append(UInt8(value & 0x7f))
    }
}
