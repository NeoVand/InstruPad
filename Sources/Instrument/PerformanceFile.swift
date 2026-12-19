import Foundation

/// A musical snapshot, independent of the Mac's audio buffer, MIDI ports,
/// training history, favorites and input permissions. Save the takes, not
/// the resolved score. Each overdub has its own original voice and mix edits.
struct PerformanceFile: Codable {
    static let pathExtension = "instrupad"
    static let byteLimit = 256 * 1024 * 1024
    private static let identifier = "InstruPad"
    private static let schemaVersion = 1
    let format: String
    let version: Int
    let scene: Scene
    let map: Keymap
    let bpm, bars: Int
    private(set) var master: Double
    let chords: Double
    let splitOctaves, echoBypassed: Bool
    let neural: NeuralSettings
    private(set) var pressure: PressureCurve
    private(set) var flow: FlowSettings
    let arp: ArpSettings
    private(set) var instruments: [PlaybackSound]
    private(set) var takes: [[BeatEvent]]

    enum Failure: LocalizedError {
        case busy, tooLarge, unknown, version, setup, take(Int)
        var errorDescription: String? {
            switch self {
            case .busy: return "Finish or disarm the recording first."
            case .tooLarge: return "This performance exceeds the 256 MB file limit."
            case .unknown: return "Choose an intact InstruPad performance (.instrupad)."
            case .version: return "This performance needs a different version of InstruPad."
            case .setup: return "This performance contains invalid instrument or mixer settings."
            case .take(let index): return "Take \(index + 1) has incomplete or invalid notes."
            }
        }
    }

    @MainActor init(_ studio: Studio) throws {
        guard studio.mayAudition else { throw Failure.busy }
        self.init(committed: studio)
    }

    /// Capture on the studio's owning thread. The Looper exposes completed
    /// passes separately from the open take, so autosave can run mid-overdub
    /// without punching out, dropping held notes or saving a partial pass.
    init(committed studio: Studio) {
        format = Self.identifier
        version = Self.schemaVersion
        scene = studio.scene
        map = studio.keymap
        bpm = studio.loop.bpm
        bars = studio.loop.bars
        master = studio.volume
        chords = studio.chordMix
        splitOctaves = studio.splitOctaves
        echoBypassed = studio.echoBypassed
        neural = studio.neural
        pressure = studio.pressureCurve
        flow = studio.flow
        arp = studio.arp
        instruments = studio.loop.instruments
        takes = studio.loop.snapshot()
    }

    /// Keep the player's volume and touch fit. The lesson recordings carry
    /// expressive note data already, so calibration only affects new input.
    func forPractice(volume: Double, curve: PressureCurve, muteLead index: Int?) throws -> Self {
        var copy = self
        copy.master = volume
        copy.pressure = curve
        if let index {
            guard takes.indices.contains(index) else { throw Failure.setup }
            // Some leads share a take with left-hand chords. Keep the
            // chords audible and append the intact melody as a muted strip.
            let lead = takes[index].filter { $0.hit.playbackInput == .pad }
            guard !lead.isEmpty else { throw Failure.setup }
            if lead.count == takes[index].count {
                copy.instruments[index].mix.muted = true
            } else {
                copy.takes[index].removeAll { $0.hit.playbackInput == .pad }
                copy.takes.append(lead)
                var voice = instruments[index]
                voice.mix.muted = true
                copy.instruments.append(voice)
            }
            // Recorded replies stay in the score. Don't trigger a second
            // partner on top of them as the player fills in the melody.
            copy.flow.enabled = false
        }
        try copy.validate()
        return copy
    }

    /// current.loop keeps bars and takes at the top level for older versions.
    /// Use the same musical schema as Save As, without a JSON intermediate.
    func sessionData() throws -> Data {
        try validate()
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(self)
        guard data.count <= Self.byteLimit else { throw Failure.tooLarge }
        return data
    }

    static func session(from data: Data) throws -> Self {
        guard data.count <= byteLimit else { throw Failure.tooLarge }
        guard data.starts(with: "bplist00".utf8) else { throw Failure.unknown }
        let decoder = PropertyListDecoder()
        guard let snapshot = try? decoder.decode(Self.self, from: data) else {
            // A future schema may replace required fields. Distinguish it
            // from a torn write so recovery leaves the newer file in place.
            struct Header: Decodable { let format: String, version: Int }
            if let header = try? decoder.decode(Header.self, from: data),
               header.format == identifier, header.version != schemaVersion {
                throw Failure.version
            }
            throw Failure.unknown
        }
        try snapshot.validate()
        return snapshot
    }

    // Do all I/O, conversion and validation off the gesture and render queues.
    func write(to url: URL) throws {
        try validate()
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.byteLimit else { throw Failure.tooLarge }
        try data.write(to: url, options: .atomic)
    }

    static func read(from url: URL) throws -> Self {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true else { throw Failure.unknown }
        guard let bytes = info.fileSize, bytes <= byteLimit else { throw Failure.tooLarge }
        let data = try Data(contentsOf: url)
        return try decode(data)
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= byteLimit else { throw Failure.tooLarge }
        guard let result = try? JSONDecoder().decode(Self.self, from: data) else { throw Failure.unknown }
        try result.validate()
        return result
    }

    private func validate() throws {
        guard format == Self.identifier else { throw Failure.unknown }
        guard version == Self.schemaVersion else { throw Failure.version }
        guard (20...300).contains(bpm),
            map.isPlayable, scene.isPlayable, neural.isPlayable,
            (1...4).contains(arp.octaves),
            normalized(master, chords, pressure.light, pressure.full, pressure.sensitivity,
                       arp.gate, arp.swing, arp.spread, arp.glide, flow.mix, flow.fill),
            instruments.count == takes.count, instruments.allSatisfy(\.isPlayable)
        else { throw Failure.setup }
        try Self.validateTakes(takes, bars: bars)
    }

    /// Legacy current.loop files contain just these two fields. Check their
    /// bounds before deriving beats or allocating IDs for the playback score.
    static func validateTakes(_ takes: [[BeatEvent]], bars: Int) throws {
        guard [1, 2, 4, 8, 16].contains(bars) else { throw Failure.setup }
        let end = Double(bars * 4)
        for (i, take) in takes.enumerated() {
            var held = [Int: Int]()
            var last = 0.0
            guard !take.isEmpty else { throw Failure.take(i) }
            for event in take {
                let hit = event.hit
                guard event.beat >= last, event.beat <= end, hit.isPlayable,
                    event.previous?.layers.validVoices ?? true
                else { throw Failure.take(i) }
                last = event.beat
                let mask = hit.layers.soundingSlots
                if let previous = event.previous {
                    guard event.kind == .move, held[hit.id] == previous.layers.soundingSlots else { throw Failure.take(i) }
                    held[hit.id] = mask
                } else {
                    switch event.kind {
                    case .on:
                        guard held[hit.id] == nil else { throw Failure.take(i) }
                        held[hit.id] = mask
                    case .move: guard held[hit.id] == mask else { throw Failure.take(i) }
                    case .off: guard held.removeValue(forKey: hit.id) == mask else { throw Failure.take(i) }
                    }
                }
            }
            guard held.isEmpty else { throw Failure.take(i) }
        }
    }
}

private func normalized(_ values: Double...) -> Bool {
    values.allSatisfy { (0...1).contains($0) }
}

extension Keymap {
    var isPlayable: Bool { pitchNames.indices.contains(root) && (-2...2).contains(octave) }
}

extension SynthDesign {
    var isPlayable: Bool {
        name.utf8.count <= 512 && macros.count == 4 && macros.allSatisfy { (0...1).contains($0) }
            && normalized(cutoff, resonance, sweep, depth)
    }
}

extension Layer {
    var isPlayable: Bool {
        (Scene.patches.indices.contains(patch) || Drum(rawValue: patch) != nil)
            && (-2...2).contains(octave) && (-1...1).contains(pan) && (0...1.25).contains(gain)
            && (design?.isPlayable ?? true)
    }
}

private extension Array where Element == Layer {
    // A release must address the active slots, even after a live mixer edit.
    var soundingSlots: Int {
        indices.reduce(0) { result, i in self[i].enabled ? result | (1 << i) : result }
    }
    var validVoices: Bool { (1...3).contains(count) && allSatisfy(\.isPlayable) }
}

extension Scene {
    var isPlayable: Bool {
        if let palette {
            guard palette.soft.sum().isFinite, palette.soft.min() >= 0, palette.soft.max() <= 1,
                palette.firm.sum().isFinite, palette.firm.min() >= 0, palette.firm.max() <= 1,
                [0, 6].contains(palette.signature.count),
                palette.signature.allSatisfy({ abs($0) <= 10 })
            else { return false }
        }
        return !name.isEmpty && name.utf8.count <= 512 && layers.count == 3
            && layers.validVoices && layers.allSatisfy { Scene.patches.indices.contains($0.patch) && $0.gain <= 1 }
            && normalized(tone, attack, release, vibrato, reverb, delay, feedback, compression, drive)
            && (0...4).contains(delayBeats)
    }
}

extension NeuralSettings {
    var isPlayable: Bool {
        normalized(depth, motion, coupling, tremolo ?? 0, footprintDepth ?? 0, bodyAmount ?? 0,
                   airAmount ?? 0, oscillatorDepth ?? 0, aftertouch.depth)
            && (0...300).contains(stretchLimit ?? 0) && (0...60).contains(fingerDepth ?? 0)
            && (0...2.5).contains(rise ?? 0) && (0...1.5).contains(coast ?? 0)
    }
}

private extension Hit {
    var isPlayable: Bool {
        // Resonator has four consecutive Int32 slots per ID. Leave space
        // above the file's high-water mark for the next live performance.
        takeLevel == nil && (1...100_000_000).contains(id) && (0...160).contains(pitch)
            && normalized(velocity, pressure, slide, x, touch?.level ?? 0, touch?.input ?? 0, flowMix ?? 0)
            && (0...1.75).contains(chordLevel ?? 0)
            && layers.validVoices && (source?.isPlayable ?? true) && (neural?.isPlayable ?? true)
            && (0...1).contains(phrase?.link ?? 0)
            && (0...1).contains(ring ?? 0) && (0...1).contains(stringGain ?? 1)
    }
}

private extension NeuralTone {
    var isPlayable: Bool {
        if let f = footprint {
            guard f.minor > 0, f.major >= f.minor, f.major <= 1000, abs(f.angle) <= 360 else { return false }
        }
        if let a = articulation {
            guard (0...60).contains(a.hz), abs(a.vibratoCents ?? 0) <= 300,
                [a.bloom, a.stroke, a.tremolo, a.pulse, a.vibratoMix ?? 0].allSatisfy({ abs($0) <= 2 })
            else { return false }
            if let lfo = a.lfo {
                guard (0...60).contains(lfo.hz), abs(lfo.depth) <= 2,
                    abs(lfo.wave) <= 2, abs(lfo.quadrature) <= 2 else { return false }
            }
        }
        if let click {
            guard (0...2).contains(click.stage), abs(click.body) <= 2, abs(click.air) <= 2 else { return false }
            if let h = click.harmony, !(0...127).contains(h.bow) || !(0...127).contains(h.wind) { return false }
        }
        // Binary plists can carry NaNs. SIMD min/max may ignore a NaN in
        // one lane, while the sum surfaces it before any audio processing.
        return values.sum().isFinite && values.min() >= -2 && values.max() <= 2 && abs(stretchCents ?? 0) <= 300
            && [speed, area, deep, areaBlend ?? 0, aftertouch ?? 0, handLink ?? 0].allSatisfy { abs($0) <= 8 }
    }
}
