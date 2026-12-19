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

/// Only the lesson's note IDs are released when the sheet is dismissed.
/// Schedule the next distinct change, sleeping through the gaps.
@Observable final class LessonAudio {
    private(set) var playing = false
    private(set) var cue: Int?
    private(set) var waitingForReply = false
    @ObservationIgnored private weak var owner: Studio?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var start = 0.0
    @ObservationIgnored private var score = [BeatEvent]()
    @ObservationIgnored private var held = [Int: Hit]()
    @ObservationIgnored private var index = 0
    @ObservationIgnored private var attacks = 0
    private let seconds = 60 / Double(DuetLessonPhrase.bpm)

    deinit { timer?.invalidate() }

    func play(_ score: [BeatEvent], on studio: Studio) {
        stop()
        guard !score.isEmpty, studio.mayPlayLesson else { return }
        owner = studio
        self.score = score
        index = 0
        attacks = 0
        playing = true
        start = ProcessInfo.processInfo.systemUptime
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
            if event.kind == .on {
                cue = attacks
                waitingForReply = false
                attacks += 1
            } else if held.isEmpty {
                cue = nil
                waitingForReply = attacks == DuetLessonPhrase.initial.count
            }
        }
        guard index < score.count else { return stop() }
        let interval = max(0.0001, score[index].beat * seconds - time)
        let wake = Timer(timeInterval: interval, repeats: false) { [weak self] _ in self?.advance() }
        timer = wake
        RunLoop.main.add(wake, forMode: .common)
    }
}
