import Foundation

/// Two views of one frozen performance. The plain file can be arranged
/// across instruments. The expressive file uses one continuous MPE zone.
struct MIDIExport {
    let score: MIDIScore

    enum Failure: LocalizedError {
        case empty, unpitched
        var errorDescription: String? {
            switch self {
            case .empty: return "No notes are audible. Check the take mixer, Chords and Duet mix."
            case .unpitched: return "This mix has only percussion. Choose Tracks to export drums on channel 10."
            }
        }
    }

    func data(_ format: MIDIFormat) throws -> Data {
        try prepare().data(format, route: score.route)
    }

    func prepare() throws -> MIDIPlan {
        let notes = score.notes()
        try Task.checkCancellation()
        guard !notes.isEmpty else { throw Failure.empty }
        return MIDIPlan(bpm: score.bpm, beats: score.beats, notes: notes,
                        parts: MIDITracks.arrange(notes, bpm: score.bpm))
    }
}

struct MIDIPlan {
    let bpm, beats: Int
    let notes: [MIDINote]
    let parts: [MIDITracks.Part]

    var melodic: Bool { parts.contains { $0.role != .drums } }
    var drums: Bool { parts.contains { $0.role == .drums } }

    func data(_ format: MIDIFormat, route: MPERoute) throws -> Data {
        let tracks: [SMFTrack]
        switch format {
        case .tracks:
            tracks = MIDITracks.tracks(parts)
        case .mpe:
            let messages = MPEFile.messages(notes, route: route)
            guard !messages.isEmpty else { throw MIDIExport.Failure.unpitched }
            tracks = [SMFTrack(name: "InstruPad MPE", messages: messages)]
        }
        try Task.checkCancellation()
        return try MIDIWriter.encode(tracks, bpm: bpm, beats: beats)
    }
}

extension Studio {
    @MainActor func midiExport() -> MIDIExport {
        let takes = loop.snapshot().enumerated().compactMap { index, events -> MIDIScore.Take? in
            guard loop.isTakeAudible(index) else { return nil }
            return MIDIScore.Take(index: index, level: loop.instruments[index].mix.level, events: events)
        }
        return MIDIExport(score: MIDIScore(takes: takes, map: keymap, bpm: loop.bpm, beats: loop.beats,
                                           route: mpeRoute, chords: chordMix, duet: flow.mix))
    }
}
