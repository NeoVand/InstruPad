import Foundation
import Resonator

struct HandConfig {
    var map = Keymap()
    var layers = Scene.library[0].layers
    var settings = NeuralSettings()
    var free = false
    var pedal = false
    var pitchHeld = false
    /// The two bundled 1.3 performances use their original dynamics.
    var pressureCurve: PressureCurve? = .gentle
    var palette: VoicePalette? = nil
    var blend: LayerBlend? = nil
}

/// Control rate only. Predictions are per contact, shared by all sounding layers.
/// This same path runs on live input, the mouse, tests and the offline audition.
struct HandEngine {
    private struct Voice {
        var hit: Hit
        var guide: NoteGuide
        var sampledAt: Double
        var aftertouch: AftertouchTracker
        var attack: PressureAttack?
    }
    var config = HandConfig()
    private var voices = [Int: Voice]()
    private var held = [Hit]()
    private var model = GestureModel()
    private var anchors = [Int: StretchTracker]()
    private var owner: Int?
    private var previousStage = 0
    private var restingLoad = [Int: Double]()
    private var lastLoadTime = 0.0
    var serial = 1001
    var active: [Int: Hit] { voices.mapValues(\.hit) }

    // Discover's short comparison phrase keeps its clock and contact history.
    mutating func changePreview(to scene: Scene, on ptr: OpaquePointer) {
        config.palette = scene.palette
        config.layers = scene.layers
        config.blend = scene.blend
        for event in remix(config) { perform(event, on: ptr) }
    }

    // Keep the player's pressure history, pedal, MPE channels and pitch
    // anchors intact. Only a slot that changes instrument needs a new voice.
    mutating func remix(_ new: HandConfig) -> [BeatEvent] {
        var edits = [BeatEvent]()
        for (id, var voice) in voices {
            edits.append(voice.hit.remix(new.layers, blend: new.blend))
            voices[id] = voice
        }
        return edits
    }

    mutating func lift() -> [BeatEvent] {
        defer { held.removeAll(keepingCapacity: true) }
        return held.map { BeatEvent(beat: 0, kind: .off, hit: $0) }
    }

    mutating func frame(_ contacts: [PadFinger], at time: Double) -> [BeatEvent] {
        let map = config.map
        let stepped = !config.free && (map.mode == .guided || map.mode == .snap)
        let legacy = config.pressureCurve == nil
        let mode: MotionMode = config.pitchHeld || legacy ? .tremolo : (stepped ? .vibrato : .continuous)
        var settings = config.settings
        if settings.tremoloBypassed { settings.tremoloAmount = 0 }
        if legacy { settings.areaMix = 0 }
        // Force Click is one shared signal. Give it to a single finger on
        // the rising edge, before computing bloom, dynamics or neural colour.
        // Compare only local loads, including when measuring the resting hand.
        let stage = legacy ? 0 : min(2, contacts.map(\.pressureStage).max() ?? 0)
        if stage == 0 || !contacts.contains(where: { $0.id == owner }) { owner = nil }
        if stage > 0 && previousStage == 0 {
            func score(_ f: PadFinger) -> Double {
                let increase = max(0, f.load - (restingLoad[f.id] ?? f.load))
                return f.load + 2 * increase
            }
            owner =
                contacts.filter { $0.pressureStage > 0 }.max {
                    score($0) == score($1) ? $0.id > $1.id : score($0) < score($1)
                }?.id
        }
        let fingers = stage > 0 ? contacts.map { $0.routingClick(to: owner) } : contacts
        var tones = model.predict(fingers, at: time, settings: settings, mode: mode, palette: config.palette)
        let bending = mode == .vibrato && settings.enabled && settings.stretchCents > 0
        anchors = anchors.filter { bending && tones[$0.key] != nil }
        let k = 1 - exp(-max(0, time - lastLoadTime) / 0.19)
        lastLoadTime = time
        restingLoad = restingLoad.filter { tones[$0.key] != nil }
        for (contact, f) in zip(contacts, fingers) {
            let previous = restingLoad[f.id] ?? contact.load
            restingLoad[f.id] = previous + k * (contact.load - previous)
            guard var tone = tones[f.id] else { continue }
            if f.id == owner {
                // Give the first click a definite onset and let the neural
                // body/air predictions and load colour the rest of the travel.
                let body = Float(settings.bodyLevel) * (0.68 + 0.19 * Float(f.deepPress) + 0.13 * tone.values[6])
                let air = Float(settings.airLevel) * (0.64 + 0.22 * Float(f.load) + 0.14 * tone.values[3])
                tone.click = ClickLayers(stage: stage, body: body, air: stage == 2 ? air : 0)
                if bending && stage == 2 && previousStage < 2 && anchors[f.id] == nil {
                    anchors[f.id] = StretchTracker()
                }
            }
            if var tracker = anchors[f.id] {
                // A lighter, held bend may outlast its click. Don't let
                // another finger's later click rearm this one at center.
                let cents = tracker.update(f, at: time, limit: settings.stretchCents, eligible: true)
                anchors[f.id] = tracker.locked ? tracker : nil
                if tracker.locked {
                    tone.stretchCents = Float(cents)
                    tone.articulation?.vibratoCents = 0
                    tone.articulation?.vibratoMix = 0
                }
            }
            tones[f.id] = tone
        }
        previousStage = stage
        var events = [BeatEvent]()
        for id in voices.keys where tones[id] == nil {
            var hit = voices.removeValue(forKey: id)!.hit
            if config.pedal {
                // Let the last resonance decay while the pedal holds the
                // voice. A new chord belongs to the fingers still touching.
                if let phrase = hit.phrase, phrase.link > 0 {
                    hit.phrase = Phrasing(link: 0)
                    hit.neural?.handLink = nil
                    hit.strikes = nil
                    events.append(BeatEvent(beat: 0, kind: .move, hit: hit))
                }
                held.append(hit)
                if held.count > 32 { events.append(BeatEvent(beat: 0, kind: .off, hit: held.removeFirst())) }
            } else {
                events.append(BeatEvent(beat: 0, kind: .off, hit: hit))
            }
        }
        for (raw, f) in zip(contacts, fingers) {
            let z = f.pressure
            let touch =
                f.id == HandPipeline.mouse
                ? nil
                : config.pressureCurve.map {
                    TouchDynamics(f, curve: $0, stabilizedLoad: model.stabilizedLoad(f.id))
                }
            if touch != nil {
                // Strike immediately with zero aftertouch, even on a firm landing.
                tones[f.id]?.aftertouch = 0
            }
            let link = tones[f.id]?.handLink == nil ? 0 : Float(unit(settings.coupling) * unit(settings.depth))
            var phrase = touch == nil ? nil : Phrasing(link: link)
            guard var v = voices[f.id] else {
                serial += 2
                let pitch = Double(map.pitch(map.index(f.x)))
                var layers = config.layers
                for i in layers.indices where !layers[i].route.allows(.pad) { layers[i].enabled = false }
                let velocity = touch?.velocity ?? unit(0.35 + z * 0.53 + f.y * 0.15)
                let hit = Hit(
                    id: serial, pitch: pitch, velocity: velocity, pressure: z, slide: f.y, x: f.x, layers: layers,
                    source: map, neural: tones[f.id], touch: touch, input: .pad, phrase: phrase,
                    blend: config.blend)
                voices[f.id] = Voice(
                    hit: hit, guide: NoteGuide(origin: f.x, map: map), sampledAt: pitch,
                    aftertouch: AftertouchTracker(at: time),
                    attack: nil)
                if settings.pressureRepeats.enabled, let curve = config.pressureCurve, phrase != nil {
                    voices[f.id]?.attack = PressureAttack(raw, curve: curve, at: time)
                }
                events.append(BeatEvent(beat: 0, kind: .on, hit: hit))
                continue
            }
            var hit = v.hit
            if let touch {
                let load = model.stabilizedLoad(f.id) ?? touch.input
                let target = settings.aftertouch.amount(load, deep: f.id == owner ? f.deepPress : 0)
                tones[f.id]?.aftertouch = v.aftertouch.follow(target, at: time)
            }
            let previous = hit.pitch
            if !config.pitchHeld && tones[f.id]?.stretchCents == nil {
                let center = model.strokeCenter(f.id)
                let legacyAnchor =
                    legacy && map.mode == .guided && !config.free && config.settings.enabled
                    && config.settings.depth > 0
                hit.pitch = v.guide.update(
                    x: legacyAnchor ? (center ?? f.x) : f.x, map: map, free: config.free, time: time,
                    allowVibrato: mode == .vibrato, strokeCenter: center)
            }
            hit.strikes = nil
            if let curve = config.pressureCurve, phrase != nil, settings.pressureRepeats.enabled {
                // In Glide even tiny sensor noise changes the pitch. The
                // pressure recognizer already checks continuous travel.
                let blocked = config.pitchHeld || (stepped && previous != hit.pitch)
                    || tones[f.id]?.stretchCents != nil || model.rockingNow(f.id)
                if v.attack == nil { v.attack = PressureAttack(raw, curve: curve, at: time) }
                if let velocity = v.attack?.update(
                    raw, curve: curve, at: time, blocked: blocked, feel: settings.pressureRepeats.feel)
                {
                    phrase?.repeated = true
                    hit.velocity = velocity
                }
            } else { v.attack = nil }
            hit.phrase = phrase
            hit.blend = config.blend
            if phrase?.repeated == true {
                hit.updateStrikes(wide: false)
                v.sampledAt = hit.pitch
            } else if stepped && previous != hit.pitch {
                let wide = abs(hit.pitch - v.sampledAt) >= 6
                hit.updateStrikes(wide: wide)
                if wide || map.mode == .snap { v.sampledAt = hit.pitch }
                hit.velocity = touch?.velocity ?? unit(0.26 + 0.61 * z + 0.09 * f.y)
            }
            hit.x = f.x
            hit.slide = f.y
            hit.pressure = z
            hit.touch = touch
            hit.neural = tones[f.id]
            v.hit = hit
            voices[f.id] = v
            events.append(BeatEvent(beat: 0, kind: .move, hit: hit))
        }
        return events
    }

    mutating func reset() -> [BeatEvent] {
        let sustained = lift()
        let notes = voices.values.map { BeatEvent(beat: 0, kind: .off, hit: $0.hit) }
        voices.removeAll()
        model = GestureModel()
        owner = nil
        anchors.removeAll()
        restingLoad.removeAll()
        previousStage = 0
        return sustained + notes
    }
}

/// All mutable performance state belongs to q. The sensor thread only enqueues.
/// The main thread drains a copy for MIDI, recording and drawing after sound
/// submission. A synchronous configuration change drains earlier frames too.
final class HandPipeline: @unchecked Sendable {
    static let mouse = Int.min
    struct Change {
        var time: Double
        var events: [BeatEvent]
    }
    private let q = DispatchQueue(label: "music.instrupad.gesture", qos: .userInteractive)
    private let output: Output
    private var engine = HandEngine()
    private var pending = [Change]()
    private var last = [PadFinger]()
    private var lastInput = 0.0, processed = 0.0
    private var clock: DispatchSourceTimer?
    private var costs = [Double]()
    private var index = 0
    // Called and installed only on main.
    var onFrame: (([Change], [Int: Hit]) -> Void)?
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init(_ output: Output) { self.output = output }
    deinit { clock?.cancel() }

    var p95: Double? {
        let values = q.sync { costs }.sorted()
        return values.isEmpty ? nil : values[Int(ceil(Double(values.count) * 0.95)) - 1]
    }

    func submit(_ frame: [PadFinger]) {
        let start = now
        q.async { self.process(frame, start: start) }
    }

    func sync(_ frame: [PadFinger]) {
        let start = now
        q.sync { process(frame, start: start) }
        drain()
    }

    func configure(_ config: HandConfig, seed: Int? = nil, stop: Bool = false) {
        q.sync {
            let old = engine.config
            if stop {
                publish(engine.reset(), at: now)
                last.removeAll()
                cancelClock()
            } else {
                if old.pedal && !config.pedal { publish(engine.lift(), at: now) }
                if old.layers != config.layers { publish(engine.remix(config), at: now) }
            }
            if let seed { engine.serial = seed }
            engine.config = config
            if !last.isEmpty
                && (old.pitchHeld != config.pitchHeld || old.free != config.free || old.settings != config.settings
                    || old.map != config.map || old.pressureCurve != config.pressureCurve
                    || old.palette != config.palette || old.blend != config.blend)
            {
                settle()
            }
        }
        drain()
    }

    private func process(_ frame: [PadFinger], start: Double) {
        lastInput = now
        last = frame
        let stamp = frame.first?.timestamp ?? 0
        processed = max(processed, stamp > 0 ? stamp : lastInput)
        publish(engine.frame(frame, at: processed), at: start)
        if frame.isEmpty {
            cancelClock()
            return
        }
        output.markGesture()
        let elapsed = (now - start) * 1000
        if costs.count < 256 {
            costs.append(elapsed)
        } else {
            costs[index] = elapsed
            index = (index + 1) % 256
        }
        if clock == nil {
            let timer = DispatchSource.makeTimerSource(queue: q)
            timer.setEventHandler { [weak self] in
                guard let self, !self.last.isEmpty else { return }
                if self.now - self.lastInput > 3.2 {
                    self.cancelClock()
                } else if self.now - self.processed >= 0.015 {
                    self.settle()
                }
            }
            timer.schedule(
                deadline: .now() + .milliseconds(17), repeating: .milliseconds(17), leeway: .milliseconds(1))
            clock = timer
            timer.resume()
        }
    }

    private func cancelClock() {
        clock?.cancel()
        clock = nil
    }

    private func settle() {
        var resting = last
        for i in resting.indices {
            resting[i].velocityX = 0
            resting[i].velocityY = 0
        }
        processed = max(processed, now)
        publish(engine.frame(resting, at: processed), at: processed)
    }

    private func publish(_ events: [BeatEvent], at time: Double) {
        guard !events.isEmpty || engine.config.pedal else { return }
        for e in events { perform(e, on: output.synth.ptr) }
        let notify = pending.isEmpty
        pending.append(Change(time: time, events: events))
        if notify { DispatchQueue.main.async { [weak self] in self?.drain() } }
    }

    private func drain() {
        let batch = q.sync { () -> ([Change], [Int: Hit])? in
            guard !pending.isEmpty else { return nil }
            defer { pending = [] }
            return (pending, engine.active)
        }
        if let batch { onFrame?(batch.0, batch.1) }
    }
}
