import Foundation
import Observation
import Resonator

struct Hit: Codable {
    var id: Int
    var pitch, velocity, pressure, slide, x: Double
    var layers: [Layer]
    var source: Keymap? = nil
    // One bit per layer. Plucks can articulate a new note while a bowed
    // layer in the same gesture continues its portamento.
    var strikes: UInt8? = nil
    var neural: NeuralTone? = nil
    var touch: TouchDynamics? = nil
    var input: Routing? = nil

    // Preserve the scale degree for articulation and loop revoicing. Apply
    // the performer's signed deviation only when sounding the note.
    var soundingPitch: Double {
        pitch + Double(neural?.stretchCents ?? neural?.articulation?.vibratoCents ?? 0) / 100
    }
}

struct BeatEvent: Codable {
    var beat: Double
    var kind: Kind
    var hit: Hit
    enum Kind: String, Codable { case on, move, off }
}

func perform(_ event: BeatEvent, on synth: OpaquePointer, only index: Int? = nil) {
    let hit = event.hit
    for (i, layer) in hit.layers.enumerated() where layer.enabled && (index == nil || i == index) {
        let id = Int32(hit.id * 4 + i)
        let midi = Float(hit.soundingPitch + Double(12 * layer.octave))
        let attack = event.kind == .move && (hit.strikes ?? 0) & (1 << i) != 0
        switch attack ? .on : event.kind {
        case .on:
            if let touch = hit.touch {
                rsTouchOn(
                    synth, id, Int32(layer.patch), midi, Float(hit.velocity), Float(hit.pressure),
                    Float(hit.slide), Float(layer.gain), Float(layer.pan), Float(touch.level))
            } else {
                rsOn(
                    synth, id, Int32(layer.patch), midi, Float(hit.velocity), Float(hit.pressure),
                    Float(hit.slide), Float(layer.gain), Float(layer.pan))
            }
        case .move:
            if let touch = hit.touch {
                rsTouchMove(synth, id, midi, Float(hit.pressure), Float(hit.slide), Float(touch.level))
            } else {
                rsMove(synth, id, midi, Float(hit.pressure), Float(hit.slide))
            }
        case .off: rsOff(synth, id)
        }
        if event.kind != .off, let neural = hit.neural { rsColor(synth, id, neural.color) }
    }
}

/// Arm on the first note. Each recorded gesture remembers its instrument stack.
@Observable final class Looper {
    private let ptr: OpaquePointer
    var bpm = 96 { didSet { if playing { anchor = now - current * secondsPerBeat } } }
    var bars = 4
    var metronome = false
    var playing = false
    var recording = false
    var armed = false
    var count = 0
    var beats: Int { bars * 4 }
    var secondsPerBeat: Double { 60 / Double(bpm) }
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var anchor = 0.0
    @ObservationIgnored private var current = 0.0
    @ObservationIgnored private var next = 0
    @ObservationIgnored private var cycle = 0
    @ObservationIgnored private var lastTick = -1
    @ObservationIgnored private var clickEnd = 0.0
    @ObservationIgnored private var takes: [[BeatEvent]] = []
    @ObservationIgnored private var take: [BeatEvent] = []
    @ObservationIgnored private var held: [Int: Hit] = [:]
    @ObservationIgnored private(set) var sounding: [Int: Hit] = [:]
    private struct Entry {
        var event: BeatEvent
        let track: Int
        var wide = false
    }
    @ObservationIgnored private var timeline: [Entry] = []
    @ObservationIgnored private var edges: [Int] = []
    @ObservationIgnored private var active: [Int: Entry] = [:]
    private(set) var instruments: [PlaybackSound] = []
    var score: [BeatEvent] { timeline.map(resolve) }
    var noteEdges: [BeatEvent] { edges.map { resolve(timeline[$0]) } }
    @ObservationIgnored var onSave: () -> Void = {}
    var position: Double { playing ? current.truncatingRemainder(dividingBy: Double(beats)) : 0 }

    init(ptr: OpaquePointer) { self.ptr = ptr }

    func toggleRecord() {
        if recording {
            finish(at: position)
        } else if armed {
            armed = false
        } else if playing || count == 0 {
            armed = true
        } else {
            recording = true
            play()
        }
    }

    func record(_ event: BeatEvent, at time: Double? = nil) {
        if armed && !playing && event.kind == .on {
            armed = false
            recording = true
            play()
            if let time { anchor = time }
        }
        guard recording else { return }
        let beat = min(
            Double(beats) - 0.0001,
            max(take.last?.beat ?? 0, ((time ?? now) - anchor) / secondsPerBeat - Double(cycle * beats)))
        if event.kind != .on && held[event.hit.id] == nil { return }
        held[event.hit.id] = event.kind == .off ? nil : event.hit
        take.append(BeatEvent(beat: beat, kind: event.kind, hit: event.hit))
    }

    func play() {
        guard !playing else { return }
        if armed {
            recording = true
            armed = false
        }
        current = 0
        cycle = 0
        next = 0
        lastTick = -1
        anchor = now
        playing = true
        let timer = Timer(timeInterval: 0.003, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if recording { finish(at: position) }
        playing = false
        armed = false
        silence()
    }

    func undo() {
        stop()
        if !takes.isEmpty {
            takes.removeLast()
            instruments.removeLast()
        }
        rebuild()
    }

    func load(_ tracks: [[BeatEvent]], persist: Bool = true, instruments saved: [PlaybackSound]? = nil) {
        stop()
        takes = tracks
        if let saved, saved.count == tracks.count {
            instruments = saved
        } else {
            instruments = Array(repeating: PlaybackSound(), count: tracks.count)
        }
        if persist {
            rebuild()
        } else {
            makeScore()
            count = takes.count
        }
    }

    func snapshot() -> [[BeatEvent]] { takes }

    // Only the takes that exist when the change is made follow the new sound.
    // An overdub can still have its own instrumentation.
    func changeSound(from old: Scene, to scene: Scene, replacing slots: Set<Int>) {
        guard playing, count > 0, !slots.isEmpty || old.layers != scene.layers else { return }
        var mix = instruments
        for i in mix.indices {
            mix[i].change(from: old, to: scene, replacing: slots)
        }
        setInstruments(mix)
    }

    func restoreInstruments() {
        setInstruments(Array(repeating: PlaybackSound(), count: takes.count))
    }

    private func setInstruments(_ mix: [PlaybackSound]) {
        guard instruments != mix else { return }
        instruments = mix
        // No seek, transport restart, or scan of the recorded motion data.
        for (id, entry) in active {
            guard let prior = sounding[id] else { continue }
            let hit = resolve(entry).hit
            switchLayers(from: prior, to: hit, on: ptr)
            sounding[id] = hit
        }
    }

    private func resolve(_ entry: Entry) -> BeatEvent {
        var event = entry.event
        let source = event.hit.source ?? Keymap(scale: .major, mode: .glide)
        event.hit.pitch = map.adapt(event.hit.pitch, from: source)
        instruments[entry.track].apply(to: &event.hit, wide: entry.wide)
        return event
    }

    private func silence() {
        for hit in sounding.values {
            perform(BeatEvent(beat: 0, kind: .off, hit: hit), on: ptr)
        }
        sounding.removeAll()
        active.removeAll()
        rsOff(ptr, -1)
        clickEnd = 0
    }

    private func finish(at beat: Double) {
        recording = false
        guard !take.isEmpty else { return }
        for hit in held.values {
            take.append(BeatEvent(beat: max(take.last?.beat ?? 0, beat), kind: .off, hit: hit))
        }
        held.removeAll()
        takes.append(take)
        instruments.append(PlaybackSound())
        take = []
        rebuild()
        next = timeline.firstIndex(where: { $0.event.beat > beat }) ?? timeline.endIndex
    }

    @ObservationIgnored private var map = Keymap()
    func revoice(_ map: Keymap) {
        self.map = map
        for (id, entry) in active {
            var hit = resolve(entry).hit
            hit.strikes = nil
            sounding[id] = hit
            perform(BeatEvent(beat: 0, kind: .move, hit: hit), on: ptr)
        }
    }
    private func makeScore() {
        timeline = takes.enumerated().flatMap { track, events in
            events.map { Entry(event: $0, track: track) }
        }.sorted { $0.event.beat < $1.event.beat }
        edges.removeAll(keepingCapacity: true)
        var sampledAt: [Int: Double] = [:]
        for i in timeline.indices {
            // A held live note can cross the loop boundary. Its recorded copy
            // has its own voice IDs until the original finger lifts.
            let event = timeline[i].event
            let hit = event.hit
            if event.kind != .move { edges.append(i) }
            timeline[i].event.hit.id = -hit.id
            // A switch to a sampled instrument needs the interval since its
            // last sample start, even if the original layer was a synth.
            if event.kind == .on {
                sampledAt[hit.id] = hit.pitch
            } else if event.kind == .off {
                sampledAt[hit.id] = nil
            } else if hit.strikes != nil, let origin = sampledAt[hit.id] {
                let wide = abs(hit.pitch - origin) >= 6
                timeline[i].wide = wide
                if wide || hit.source?.mode == .snap { sampledAt[hit.id] = hit.pitch }
            }
        }
    }
    private func rebuild() {
        makeScore()
        count = takes.count
        onSave()
    }

    private func tick() {
        current = max(0, (now - anchor) / secondsPerBeat)
        let round = Int(current) / beats
        if round > cycle {
            if recording { finish(at: Double(beats)) }
            silence()
            if armed {
                armed = false
                recording = true
            }
            cycle = round
            next = 0
        }
        if clickEnd > 0 && current >= clickEnd {
            rsOff(ptr, -1)
            clickEnd = 0
        }
        if lastTick != Int(current) {
            lastTick = Int(current)
            if metronome {
                rsOn(ptr, -1, 5, lastTick % 4 == 0 ? 97 : 89, 0.79, 0.6, 0.5, 0.4, 0)
                clickEnd = current + 0.05
            }
        }
        while next < timeline.count && timeline[next].event.beat <= position {
            let entry = timeline[next]
            let e = resolve(entry)
            perform(e, on: ptr)
            sounding[e.hit.id] = e.kind == .off ? nil : e.hit
            active[e.hit.id] = e.kind == .off ? nil : entry
            next += 1
        }
    }
}
