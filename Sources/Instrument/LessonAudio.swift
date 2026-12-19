import Foundation
import Observation

/// Run the real player's short score on its own clock. The preview is
/// local, so the recorded Duet mix, muted chord keys and MIDI stay intact.
extension DuetLessonPhrase {
    private static let base = 110_000_000

    func score(solo: FlowVoice? = nil) -> [BeatEvent] {
        var engine = FlowEngine()
        var serial = Self.base + 32
        var events = [BeatEvent]()
        let seconds = 60 / Double(Self.bpm)
        let transport = FlowTransport(bpm: Self.bpm, anchor: 0)
        let end = solo == nil ? 4.5 : 4.0
        var beat = 0.0
        if let voice = solo {
            // A bar in a comfortable register for each partner. Never
            // substitute a sample for the instrument being demonstrated.
            let style: FlowStyle
            switch voice {
            case .percussion, .wood, .tines, .string: style = .sway
            case .crystal, .orbit, .ember: style = .cascade
            default: style = .ripple
            }
            let sustained = voice == .chamber || voice == .string || voice == .rotor
            let setup = FlowSettings(enabled: true, style: style, voice: voice,
                fill: sustained ? 0.69 : 0.89, mix: voice == .tines ? 0.73 : 0.94, follow: false, tails: false,
                bass: voice != .crystal, latch: true)
            _ = engine.configure(setup, map: map, transport: transport, at: 0)
            guard var seed = call.first else { return [] }
            seed.pitch = Double(72 + Int(seed.pitch) % 12)
            seed.pressure = 0.79
            seed.slide = 0.75
            _ = engine.listen([seed], at: 0)
            _ = engine.listen([], at: 0)
        } else {
            _ = engine.configure(settings, map: map, transport: transport, at: 0)
            for (index, var hit) in call.enumerated() {
                beat = Double(index) * Self.step
                hit.id = Self.base + index
                for i in hit.layers.indices where !hit.layers[i].route.allows(.keys) { hit.layers[i].enabled = false }
                _ = engine.listen([hit], at: beat * seconds)
                events.append(BeatEvent(beat: beat, kind: .on, hit: hit))
                beat += Self.gate
                _ = engine.listen([], at: beat * seconds)
                events.append(BeatEvent(beat: beat, kind: .off, hit: hit))
            }
        }

        func append(_ batch: [BeatEvent], at position: Double) {
            for var event in batch {
                event.beat = position
                // Layer levels already include this study's partner blend.
                // Use the lead bus even if the player's Duet fader is down.
                if solo == .crystal || solo == .wood || solo == .percussion {
                    for i in event.hit.layers.indices {
                        event.hit.layers[i].gain *= solo == .crystal ? 1.55 : 1.24
                    }
                }
                event.hit.input = .keys
                event.hit.flowPart = nil
                event.hit.flowMix = nil
                events.append(event)
            }
        }

        // Advance by the engine's gate/attack deadlines instead of rendering
        // thousands of idle contact frames on the main thread.
        for _ in 0..<96 {
            guard let wait = engine.delay(at: beat * seconds) else { break }
            beat += wait / seconds
            guard beat < end else { break }
            append(engine.advance(at: beat * seconds, serial: &serial), at: beat)
        }
        append(engine.stop(), at: end)
        return events
    }
}

/// Scores for the three editable layer examples. The patches and the note
/// IDs live only here. Their clock follows the instrument without a seek.
enum LayerPractice: Equatable {
    case synth(SynthDesign)
    case filter(SynthDesign)
    case arp(ArpPattern)

    private static let base = 111_000_000

    static func sweep(cutoff: Double, depth: Double, sync: ModSync) -> SynthDesign {
        var design = SynthDesign(name: "Sweep", macros: [0.46, 0, 0.11, 0.32], filter: .low,
                                 cutoff: cutoff, resonance: 0.48, wave: .triangle,
                                 target: .cutoff, depth: depth, rate: .quarter)
        design.syncMode = sync
        return design
    }

    fileprivate var instrument: Layer {
        var layer: Layer
        switch self {
        case .filter(let voice), .synth(let voice):
            layer = Layer(SynthEngine.prism.rawValue, 0.72)
            layer.design = voice
        case .arp:
            layer = Layer(SynthEngine.electric.rawValue, 0.83)
            layer.design = SynthEngine.electric.recipes[0]
        }
        return layer
    }

    func score(_ map: Keymap) -> [BeatEvent] {
        let chord = map.scale.harmony(0)
        let root = 48 + map.root
        let layer = instrument
        func key(_ index: Int, _ pitch: Int) -> Hit {
            Hit(id: Self.base + index, pitch: Double(pitch), velocity: 0.72, pressure: 0.62, slide: 0.5,
                x: 0.5, layers: [layer], source: map, input: .keys)
        }
        let intervals: [Int]
        let step: Double
        switch self {
        case .filter:
            // Repeated sixteenths make the contrast audible. Note keeps
            // striking the dark part of the wave. Grid opens across keys.
            let figure = [0, 0, 0, 0, 0, chord[1], 0, chord[2]]
            intervals = figure + figure
            step = 0.25
        case .synth:
            intervals = [0, chord[1], chord[2], 12, chord[2], chord[1], chord[2], 0]
            step = 0.5
        case .arp(let pattern):
            // At 60 BPM the real scheduler's seconds are directly in
            // beats. Keep its swing, gate and pan for one complete cycle.
            var arp = Arpeggiator()
            var serial = Self.base + 32
            let config = ArpSettings(enabled: true, source: .keyboard, pattern: pattern, harmonize: false)
            let keys = map.chord(0).enumerated().map { key($0.offset, $0.element) }
            var events = arp.update(config, transport: FlowTransport(bpm: 60), sources: keys,
                                    layers: [layer], at: 0, serial: &serial)
            let end = Double(arp.score.count) / Double(config.rate.stepsPerBeat)
            for _ in 0..<(arp.score.count * 2) {
                guard let at = arp.deadline, at < end else { break }
                for var event in arp.advance(at: at, serial: &serial) {
                    event.beat = at
                    events.append(event)
                }
            }
            return events
        }
        return intervals.enumerated().flatMap { i, interval in
            let hit = key(i, root + interval)
            let beat = Double(i) * step
            return [BeatEvent(beat: beat, kind: .on, hit: hit),
                    BeatEvent(beat: beat + step * 0.84, kind: .off, hit: hit)]
        }
    }
}

/// Only the lesson's note IDs are released when the sheet is dismissed.
/// Schedule the next distinct change, sleeping through the gaps.
@Observable final class LessonAudio {
    private(set) var playing = false
    private(set) var cue: Int?
    // The pointer in the Trackpad lesson follows the event just sent to
    // the synth, including guided-note hysteresis and click ownership.
    struct Contact {
        let x, pitch, pressure: Double
        let stage: Int
    }
    private(set) var contact: Contact?
    private(set) var waitingForReply = false
    @ObservationIgnored private weak var owner: Studio?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var start = 0.0
    @ObservationIgnored private var score = [BeatEvent]()
    @ObservationIgnored private var held = [Int: Hit]()
    @ObservationIgnored private var index = 0
    @ObservationIgnored private var attacks = 0
    @ObservationIgnored private(set) var practice: LayerPractice?
    @ObservationIgnored private(set) var seconds = 60 / Double(DuetLessonPhrase.bpm)

    deinit { timer?.invalidate() }

    func play(_ score: [BeatEvent], on studio: Studio, practice: LayerPractice? = nil) {
        stop()
        guard !score.isEmpty, studio.mayPlayLesson else { return }
        owner = studio
        self.score = score
        self.practice = practice
        seconds = 60 / (practice == nil ? Double(DuetLessonPhrase.bpm) : studio.liveBPM)
        index = 0
        attacks = 0
        playing = true
        start = ProcessInfo.processInfo.systemUptime
        advance()
    }

    /// Dial gestures use the same smooth in-place edits as live keyboard
    /// voices. Only a new arpeggio pattern starts over at the first step.
    func revise(_ old: LayerPractice, to next: LayerPractice) {
        guard playing, practice == old, let owner, owner.mayPlayLesson else { return }
        switch (old, next) {
        case (.arp, .arp):
            play(next.score(owner.keymap), on: owner, practice: next)
        case (.filter, .filter), (.synth, .synth):
            let layers = [next.instrument]
            practice = next
            for i in index..<score.count { score[i].hit.layers = layers }
            for var hit in held.values {
                let edit = hit.remix(layers)
                perform(edit, on: owner.audio.synth.ptr)
                held[hit.id] = hit
            }
        default: stop()
        }
    }

    // Preserve the position inside the current gate when the tempo changes.
    func retimePractice() {
        guard let owner, practice != nil, playing, index < score.count else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let beat = (now - start) / seconds
        seconds = 60 / owner.liveBPM
        start = now - beat * seconds
        timer?.invalidate()
        advance()
    }

    func stop() {
        guard playing else { return }
        timer?.invalidate()
        timer = nil
        if let owner {
            for hit in held.values {
                perform(BeatEvent(beat: 0, kind: .off, hit: hit), on: owner.audio.synth.ptr)
            }
        }
        held.removeAll()
        score.removeAll()
        practice = nil
        contact = nil
        cue = nil
        waitingForReply = false
        owner = nil
        playing = false
    }

    private func advance() {
        guard let owner, owner.mayPlayLesson else { return stop() }
        let time = ProcessInfo.processInfo.systemUptime - start
        if time - score[index].beat * seconds > 0.12 { return stop() }
        while index < score.count && score[index].beat * seconds <= time + 0.0001 {
            let event = score[index]
            index += 1
            perform(event, on: owner.audio.synth.ptr)
            held[event.hit.id] = event.kind == .off ? nil : event.hit
            if let touch = event.hit.touch {
                contact = event.kind == .off ? nil : Contact(
                    x: event.hit.x, pitch: event.hit.pitch, pressure: touch.input,
                    stage: event.hit.neural?.click?.stage ?? 0)
            }
            if event.kind == .on {
                cue = attacks
                waitingForReply = false
                attacks += 1
            } else if held.isEmpty {
                cue = nil
                waitingForReply = practice == nil && attacks == DuetLessonPhrase.initial.count
            }
        }
        guard index < score.count else { return stop() }
        let interval = max(0.0001, score[index].beat * seconds - time)
        let wake = Timer(timeInterval: interval, repeats: false) { [weak self] _ in self?.advance() }
        timer = wake
        RunLoop.main.add(wake, forMode: .common)
    }
}
