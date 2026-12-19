import Foundation
import Resonator

struct HandConfig {
    var map = Keymap()
    var layers = Scene.library[0].layers
    var settings = NeuralSettings()
    var free = false
    var pedal = false
    var pitchHeld = false
    var splitOctaves = false

    // A fresh landing uses the exact midpoint. A held contact must clear a
    // small margin to change register, so rocking at the seam stays in tune.
    func row(at y: Double, previous: Bool? = nil) -> Bool? {
        guard splitOctaves else { return nil }
        guard let previous else { return y >= 0.5 }
        return previous ? y > 0.44 : y >= 0.56
    }
    /// The two bundled 1.3 performances use their original dynamics.
    var pressureCurve: PressureCurve? = .gentle
    var palette: VoicePalette? = nil
    var blend: LayerBlend? = nil
}

extension Hit {
    /// The pedal keeps a note on the mixer after lift. Apply trims and
    /// mutes, but don't fire a new attack on a finger that's no longer down.
    mutating func mixSustained(_ parts: [Layer]) -> BeatEvent? {
        var sustained = layers
        for i in layers.indices where layers[i].enabled {
            guard parts.indices.contains(i), parts[i].enabled, parts[i].route.allows(playbackInput),
                parts[i].patch == layers[i].patch
            else {
                sustained[i].enabled = false
                continue
            }
            sustained[i].gain = parts[i].gain
            sustained[i].pan = parts[i].pan
            sustained[i].design = parts[i].design
        }
        guard sustained != layers else { return nil }
        return remix(sustained, blend: blend)
    }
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
        var brush: StringBrush?
    }
    var config = HandConfig() {
        didSet {
            if !config.settings.enabled || config.settings.depth == 0 || oldValue.settings.lfoSource != config.settings.lfoSource &&
                !(oldValue.settings.lfoSource == .hand && config.settings.lfoSource == .hold) {
                clock = MotionClock()
            }
        }
    }
    var transport = FlowTransport()
    private var clock = MotionClock()
    private var voices = [Int: Voice]()
    private var held = [Hit]()
    private var model = GestureModel()
    private var anchors = [Int: StretchTracker]()
    private var owner: Int?
    private var chord = Set<Int>()
    mutating func setKeys(_ keys: [Hit]) -> Bool {
        let next = Set(keys.lazy.filter { $0.input == .chords }.map { Int($0.pitch.rounded()) % 12 })
        guard next != chord else { return false }
        chord = next
        return owner != nil
    }
    private var previousStage = 0
    private var restingLoad = [Int: Double]()
    private var lastLoadTime = 0.0
    var serial = 1001
    var active: [Int: Hit] { voices.mapValues(\.hit) }

    // Inspect the click-routed load *before* applying the playing curve.
    // Held notes, arp gates and synthesized accompaniment are not fingers.
    fileprivate var fitReading: PressureReading {
        if voices.isEmpty { return .lift }
        guard voices.count == 1, let (id, voice) = voices.first, let touch = voice.hit.touch
        else { return .other }
        return .one(id, touch.input)
    }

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
        for i in held.indices {
            if let edit = held[i].mixSustained(new.layers) { edits.append(edit) }
        }
        return edits
    }

    mutating func lift() -> [BeatEvent] {
        defer { held.removeAll(keepingCapacity: true) }
        return held.map { BeatEvent(beat: 0, kind: .off, hit: $0) }
    }

    mutating func frame(_ contacts: [PadFinger], at time: Double, duet: FlowMeter? = nil) -> [BeatEvent] {
        let map = config.map
        let stepped = !config.free && map.mode.stepped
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
        let previousHarmony = owner.flatMap { voices[$0]?.hit.neural?.click?.harmony }
        var tones = model.predict(fingers, at: time, settings: settings, mode: mode, palette: config.palette)
        if !legacy {
            clock.update(&tones, model: model, settings: settings, transport: transport, duet: duet, at: time)
        }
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
                // The bow has a softer dynamic curve than the lead. Enter
                // underneath the fingertip, then earn the full bow through
                // the travel between clicks. The second click retains its
                // original weight and the DSP still catches brief taps.
                let travel = Float(f.deepPress)
                let body = Float(settings.bodyLevel) * (0.38 + 0.49 * travel + 0.13 * tone.values[6])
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
                if (hit.phrase?.link ?? 0) > 0 || hit.neural?.click?.harmony != nil {
                    hit.phrase = Phrasing(link: 0)
                    hit.neural?.handLink = nil
                    hit.neural?.click = nil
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
                let row = config.row(at: f.y)
                let pitch = Double(map.pitch(map.index(f.x)) + (row == true ? 12 : 0))
                var layers = config.layers
                for i in layers.indices where !layers[i].route.allows(.pad) { layers[i].enabled = false }
                let velocity = touch?.velocity ?? unit(0.35 + z * 0.53 + f.y * 0.15)
                let hit = Hit(
                    id: serial, pitch: pitch, velocity: velocity, pressure: z, slide: f.y, x: f.x, layers: layers,
                    source: map, neural: tones[f.id], touch: touch, input: .pad, phrase: phrase,
                    blend: config.blend, upperRow: row)
                voices[f.id] = Voice(
                    hit: hit, guide: NoteGuide(origin: f.x, map: map), sampledAt: pitch,
                    aftertouch: AftertouchTracker(at: time),
                    attack: nil, brush: map.mode == .strum ? StringBrush(f, at: time) : nil)
                if settings.pressureRepeats.enabled, let curve = config.pressureCurve, phrase != nil {
                    voices[f.id]?.attack = PressureAttack(raw, curve: curve, at: time)
                }
                events.append(BeatEvent(beat: 0, kind: .on, hit: hit))
                continue
            }
            var hit = v.hit
            if let old = hit.source?.mode, old != map.mode, old.stepped && map.mode.stepped {
                hit.source = map
                hit.stringGain = nil
                hit.ring = nil
                v.brush = map.mode == .strum ? StringBrush(f, at: time) : nil
            }
            if let touch {
                let load = model.stabilizedLoad(f.id) ?? touch.input
                let target = settings.aftertouch.amount(load, deep: f.id == owner ? f.deepPress : 0)
                tones[f.id]?.aftertouch = v.aftertouch.follow(target, at: time)
            }
            let previous = hit.pitch
            let wasUpper = hit.upperRow == true
            if !config.pitchHeld && tones[f.id]?.stretchCents == nil {
                let center = model.strokeCenter(f.id)
                let legacyAnchor =
                    legacy && map.mode == .guided && !config.free && config.settings.enabled
                    && config.settings.depth > 0
                hit.upperRow = config.row(at: f.y, previous: hit.upperRow)
                let base = v.guide.update(
                    x: legacyAnchor ? (center ?? f.x) : f.x, map: map, free: config.free, time: time,
                    allowVibrato: mode == .vibrato, strokeCenter: center)
                hit.pitch = base + (hit.upperRow == true ? 12 : 0)
            }
            // A row crossing is discrete even with continuous horizontal
            // tuning. Preserve the voice and let each layer articulate it.
            let crossedRow = wasUpper != (hit.upperRow == true)
            hit.strikes = nil
            if let curve = config.pressureCurve, phrase != nil, settings.pressureRepeats.enabled {
                // In Glide even tiny sensor noise changes the pitch. The
                // pressure recognizer already checks continuous travel.
                let blocked = config.pitchHeld || crossedRow || (stepped && previous != hit.pitch)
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
            } else if (stepped || crossedRow) && previous != hit.pitch {
                let wide = abs(hit.pitch - v.sampledAt) >= 6
                hit.updateStrikes(wide: wide)
                if wide || map.mode.restrikes { v.sampledAt = hit.pitch }
                hit.velocity = touch?.velocity ?? unit(0.26 + 0.61 * z + 0.09 * f.y)
            }
            hit.x = f.x
            hit.slide = f.y
            hit.pressure = z
            hit.touch = touch
            hit.neural = tones[f.id]
            v.brush?.play(&hit, from: previous, finger: f, at: time, chord: chord, free: config.free)
            v.hit = hit
            voices[f.id] = v
            events.append(BeatEvent(beat: 0, kind: .move, hit: hit))
        }
        // Resolve only once the pitch guide has placed every finger. Input
        // ordering and the contact's vibrato can't flip a chord inversion.
        if let owner, var voice = voices[owner], voice.hit.neural?.click != nil,
            let index = events.lastIndex(where: { $0.hit.id == voice.hit.id })
        {
            let others = Set(voices.compactMap { $0.key == owner ? nil : Int($0.value.hit.pitch.rounded()) })
            voice.hit.neural?.click?.harmony = DepthHarmony.voice(
                melody: Int(voice.hit.pitch.rounded()), map: map, chord: chord, neighbors: others,
                from: previousHarmony)
            voices[owner] = voice
            events[index].hit = voice.hit
        }
        return events
    }

    mutating func reset() -> [BeatEvent] {
        let sustained = lift()
        let notes = voices.values.map { BeatEvent(beat: 0, kind: .off, hit: $0.hit) }
        voices.removeAll()
        model = GestureModel()
        clock = MotionClock()
        owner = nil
        chord.removeAll()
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
        var meter: FlowMeter? = nil
        // The physical fingertips drive haptics even when only the arp's
        // individual attacks reach the output, MPE and recorder.
        var contactsOnly = false
        var isArp = false
        var arpStep: Int? = nil
        var arpScore = [Double]()
        var pressureSample: PressureSample? = nil
    }
    private let q = DispatchQueue(label: "music.instrupad.gesture", qos: .userInteractive)
    private let output: Output
    private var engine = HandEngine()
    private var pending = [Change]()
    private var last = [PadFinger]()
    private var measuring = false
    // Establish a boundary on the same queue as real and stationary frames.
    // A contact already down when measurement starts needs to lift first.
    @discardableResult func measurePressure(_ enabled: Bool) -> Bool {
        q.sync {
            measuring = enabled
            for i in pending.indices where pending[i].pressureSample != nil {
                pending[i].pressureSample = nil
            }
            return !last.isEmpty
        }
    }
    private var pressureSample: PressureSample? {
        measuring ? PressureSample(at: processed, reading: engine.fitReading) : nil
    }

    private var lastInput = 0.0, processed = 0.0
    private var clock: DispatchSourceTimer?
    private var duet = FlowEngine()
    private var duetClock: DispatchSourceTimer?
    private var duetDeadline = 0.0
    private var arp = Arpeggiator()
    private var arpClock: DispatchSourceTimer?
    private var arpDeadline = 0.0
    private var arpBeat: LatchedBeat?
    private var layerBeat: LatchedBeat?
    private var gridPrimed = false
    // Main thread only. Do not block F8 corrections on the gesture queue.
    private var hadTransport = false
    private var keys: [Hit] = []
    // The local instrument can free-run with no anchor. An idle MIDI
    // follower must keep sensing every contact but wait to generate notes.
    private var waitingForClock = false
    private var transport: FlowTransport {
        get { engine.transport }
        set { engine.transport = newValue }
    }
    private var costs = [Double]()
    private var index = 0
    // Called and installed only on main.
    var onFrame: (([Change], [Int: Hit]) -> Void)?
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init(_ output: Output) { self.output = output }
    deinit {
        clock?.cancel()
        duetClock?.cancel()
        arpClock?.cancel()
    }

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

    /// Stop can arrive on main before the recorder sees an attack already
    /// sent to audio. Drain through the gesture queue before closing the take.
    /// Leave the live hand intact and the scheduled drain with no duplicates.
    func flushRecording() { drain() }

    func configure(_ config: HandConfig, seed: Int? = nil, stop: Bool = false) {
        q.sync {
            let old = engine.config
            if stop {
                keys.removeAll()
                stopDuet()
                stopArp()
                publish(engine.reset(), at: now, contactsOnly: arp.settings.capturesPad)
                last.removeAll()
                cancelClock()
            } else {
                if old.pedal && !config.pedal {
                    publish(engine.lift(), at: now, contactsOnly: arp.settings.capturesPad)
                }
                if old.layers != config.layers {
                    publish(engine.remix(config), at: now, contactsOnly: arp.settings.capturesPad)
                }
            }
            if let seed { engine.serial = seed }
            engine.config = config
            if old.map != config.map && duet.settings.enabled {
                refreshDuet(duet.settings)
            }
            if !stop {
                followBeat(at: now, changed: old.layers != config.layers ||
                    (arp.settings.capturesPad && old.blend != config.blend))
            }
            if !last.isEmpty
                && (old.pitchHeld != config.pitchHeld || old.splitOctaves != config.splitOctaves
                    || old.free != config.free || old.settings != config.settings
                    || old.map != config.map || old.pressureCurve != config.pressureCurve
                    || old.palette != config.palette || old.blend != config.blend)
            {
                settle()
                startClock()
            }
        }
        drain()
    }

    private var motionBeat: FlowMeter? {
        guard engine.config.settings.lfoSource == .sync, !waitingForClock else { return nil }
        return duet.latchedBeat?.meter(at: processed)
    }

    private func process(_ frame: [PadFinger], start: Double) {
        lastInput = now
        last = frame
        let stamp = frame.first?.timestamp ?? 0
        processed = max(processed, stamp > 0 ? stamp : lastInput)
        let events = engine.frame(frame, at: processed, duet: motionBeat)
        publish(events, at: start, contactsOnly: arp.settings.capturesPad, pressureSample: pressureSample)
        if duet.settings.enabled {
            listen(at: start, repeating: events.contains(where: \.repeatAttack))
        }
        followBeat(at: start, changed: arp.settings.capturesPad)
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
        startClock()
    }

    private func startClock() {
        if clock == nil {
            let timer = DispatchSource.makeTimerSource(queue: q)
            timer.setEventHandler { [weak self] in
                guard let self, !self.last.isEmpty else { return }
                let s = self.engine.config.settings
                let persistent = s.enabled && s.depth > 0 && s.lfoAmount > 0 && s.lfoSource != .hand
                if !persistent && self.now - self.lastInput > 3.2 {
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

    private func settle(keysChanged: Bool = false) {
        var resting = last
        for i in resting.indices {
            resting[i].velocityX = 0
            resting[i].velocityY = 0
        }
        processed = max(processed, now)
        let events = engine.frame(resting, at: processed, duet: motionBeat)
        publish(events, at: processed, contactsOnly: arp.settings.capturesPad, pressureSample: pressureSample)
        if duet.settings.enabled { listen(at: now) }
        followBeat(at: now, changed: keysChanged || arp.settings.capturesPad)
    }

    // Stop/tempo notifications can originate inside the main thread's
    // recording callback. Publish to a later drain, never re-enter it.
    // The first touch reaches the audio thread before its copy reaches
    // the main-thread recorder. Give that attack the same phase as replay.
    func primeGrid(_ armed: Bool) {
        q.sync { gridPrimed = armed }
    }

    func transportChanged(_ snapshot: FlowTransport, following: Bool, seek: Bool = false,
                          setTempo: Bool = false, firstTake: Bool = false) {
        if snapshot.anchor != nil && !hadTransport {
            // Drain any earlier free Arp/Latch commands before Looper
            // publishes its own phase. Further F8 updates stay asynchronous.
            q.sync { transport = snapshot }
        }
        hadTransport = snapshot.anchor != nil
        q.async {
            self.transport = snapshot
            self.waitingForClock = following && snapshot.anchor == nil
            if seek || self.waitingForClock {
                // Old gate deadlines and step counters belong to the old
                // timeline. Keep the hand and keys intact for the re-entry.
                self.stopArp()
                self.stopDuet()
            }
            guard !self.waitingForClock else { return }
            if firstTake && !following && !seek {
                let stamp = self.now
                self.publish(self.duet.enterTake(snapshot, at: stamp), at: stamp)
            }
            if self.duet.settings.enabled { self.refreshDuet(self.duet.settings, setTempo: setTempo) }
            self.followBeat(at: self.now, changed: true)
        }
    }

    func setDuet(_ settings: FlowSettings, keys: [Hit], map: Keymap, transport: FlowTransport) {
        q.sync {
            self.keys = keys
            _ = engine.setKeys(keys)
            self.transport = transport
            refreshDuet(settings, map: map)
            followBeat(at: now)
        }
        drain()
    }

    func keysChanged(_ keys: [Hit]) {
        let stamp = now
        q.sync {
            self.keys = keys
            if engine.setKeys(keys) && !last.isEmpty {
                settle(keysChanged: true)
            } else {
                if duet.settings.enabled { listen(at: stamp) }
                followBeat(at: stamp, changed: true)
            }
        }
        drain()
    }

    func setArp(_ settings: ArpSettings, keys: [Hit], transport: FlowTransport) {
        q.sync {
            let stamp = now
            self.transport = transport
            self.keys = keys
            let wasPad = arp.settings.capturesPad
            if !wasPad && settings.capturesPad {
                publish(engine.lift() + engine.active.values.map { BeatEvent(beat: 0, kind: .off, hit: $0) }, at: stamp)
            }
            refreshArp(at: stamp, settings: settings)
            if wasPad && !settings.capturesPad {
                publish(engine.active.values.map { BeatEvent(beat: 0, kind: .on, hit: $0) }, at: stamp)
            }
        }
        drain()
    }

    // Arp Hold may have no more contact events. Reconcile it even on a
    // button edit, but never retime a held gate on ordinary sensor jitter.
    private func followBeat(at stamp: Double, changed: Bool = false) {
        guard arp.settings.enabled && (changed || arpBeat != duet.latchedBeat) else { return }
        refreshArp(at: stamp)
    }

    private func refreshArp(at stamp: Double, settings: ArpSettings? = nil) {
        // Permit routing and sound edits between Stop and Continue without
        // arming a gate from a resting pad frame or a new keyboard chord.
        guard !waitingForClock || settings != nil else { return }
        let mode = settings ?? arp.settings
        let input = waitingForClock ? [] : (mode.capturesPad ? keys + Array(engine.active.values) : keys)
        // A child clock must not feed back into FlowEngine.configure.
        // An anchor there means a new external transport, which ends a latch.
        arpBeat = waitingForClock ? nil : duet.latchedBeat
        let starts = !arp.running || mode.source != arp.settings.source
        let events = arp.update(mode, transport: arpBeat?.transport ?? transport, exactBPM: arpBeat?.bpm,
                                sources: input, layers: engine.config.layers, blend: engine.config.blend,
                                at: stamp, serial: &engine.serial)
        // A free run starts a fresh phrase. Keep its beat across new notes,
        // rate changes and swing edits, even in the gap between gates.
        if starts && arp.running && arpBeat == nil && transport.anchor == nil && !gridPrimed {
            rsGrid(output.synth.ptr, 0)
        }
        publish(events, at: stamp, isArp: true)
        scheduleArp()
    }

    private func stopArp() {
        arpBeat = nil
        guard arp.running || arpClock != nil else { return }
        let events = arp.stop()
        publish(events, at: now, isArp: true)
        scheduleArp()
    }

    /// A single deadline between attacks, gate releases or pitch glides.
    /// Never poll from a view or rely on UI frame rate to carry a rhythm.
    private func scheduleArp() {
        guard let deadline = arp.deadline else {
            arpClock?.cancel()
            arpClock = nil
            arpDeadline = 0
            return
        }
        guard deadline != arpDeadline else { return }
        arpDeadline = deadline
        if arpClock == nil {
            let timer = DispatchSource.makeTimerSource(flags: .strict, queue: q)
            timer.setEventHandler { [weak self] in
                guard let self, self.arp.running else { return }
                self.arpDeadline = 0
                let stamp = self.now
                let events = self.arp.advance(at: stamp, serial: &self.engine.serial)
                self.publish(events, at: stamp, isArp: true)
                self.scheduleArp()
            }
            arpClock = timer
            timer.resume()
        }
        arpClock?.schedule(deadline: .now() + max(0, deadline - now), leeway: .microseconds(200))
    }

    /// A take now owns these attacks. Stop only the automatic continuation
    /// the performer left behind. Leave fresh gestures and switches intact.
    /// Publish releases now and let the next main drain deliver the mirror:
    /// the wrap may itself have been reached during loop.record.
    func firstReplay(duetRecorded: Bool, arpRecorded: Bool) {
        q.sync {
            if arpRecorded && arp.settings.hold && arp.handsOff { stopArp() }
            if duetRecorded && duet.settings.latch && keys.isEmpty && engine.active.isEmpty {
                stopDuet()
            }
        }
    }

    func cancelDuet() {
        q.sync {
            stopDuet()
            followBeat(at: now)
        }
        drain()
    }

    /// A remote transport stop releases latched generators without cutting
    /// live, unsequenced notes or the separate MPE connection.
    func clockStopped() {
        q.sync {
            guard !waitingForClock else { return }
            stopArp()
            stopDuet()
        }
        drain()
    }

    private func refreshDuet(_ settings: FlowSettings, map: Keymap? = nil, setTempo: Bool = false) {
        let stamp = now
        let events = duet.configure(settings, map: map ?? engine.config.map, transport: transport, at: stamp, setTempo: setTempo)
        publish(events, at: stamp, meter: duet.meter(at: stamp))
        if settings.enabled { listen(at: stamp) }
        else { scheduleDuet() }
    }

    private func stopDuet() {
        guard duet.settings.enabled || duetClock != nil else { return }
        let stamp = now
        let events = duet.stop()
        publish(events, at: stamp, meter: duet.meter(at: stamp))
        scheduleDuet()
    }

    private func listen(at stamp: Double, repeating: Bool = false) {
        guard !waitingForClock else { return }
        let events = duet.listen(Array(engine.active.values) + keys, at: stamp, repeatAttack: repeating)
        publish(events, at: stamp, meter: duet.meter(at: stamp))
        scheduleDuet()
    }

    // Independent of the 17 ms gesture settling timer, which sleeps as
    // soon as the finger lifts. Only the next musical deadline is armed.
    private func scheduleDuet() {
        let stamp = now
        guard let delay = duet.delay(at: stamp) else {
            duetClock?.cancel()
            duetClock = nil
            duetDeadline = 0
            return
        }
        if duetDeadline > 0 && (duetDeadline <= stamp || abs(stamp + delay - duetDeadline) < 0.0005) { return }
        duetDeadline = stamp + delay
        if duetClock == nil {
            let timer = DispatchSource.makeTimerSource(flags: .strict, queue: q)
            timer.setEventHandler { [weak self] in
                guard let self, self.duet.running else { return }
                self.duetDeadline = 0
                let stamp = self.now
                let events = self.duet.advance(at: stamp, serial: &self.engine.serial)
                self.publish(events, at: stamp, meter: self.duet.meter(at: stamp))
                self.followBeat(at: stamp)
                self.scheduleDuet()
            }
            duetClock = timer
            timer.resume()
        }
        duetClock?.schedule(deadline: .now() + delay, leeway: .microseconds(250))
    }

    private func publish(_ events: [BeatEvent], at time: Double, meter: FlowMeter? = nil,
                         contactsOnly: Bool = false, isArp: Bool = false, pressureSample: PressureSample? = nil) {
        // A release between gates has no note off, but still clears the score.
        let clearArp = isArp && !arp.running && arpClock != nil
        guard !events.isEmpty || engine.config.pedal || meter != nil || clearArp || pressureSample != nil else { return }
        if let meter, layerBeat != meter.grid {
            layerBeat = meter.grid
            if let beat = layerBeat, transport.anchor == nil && !waitingForClock && !gridPrimed {
                rsGrid(output.synth.ptr, beat.meter(at: time).beat)
            }
        }
        if !contactsOnly {
            if gridPrimed && !waitingForClock && transport.anchor == nil &&
                events.contains(where: { $0.hit.flowPart == nil && $0.startsNote }) {
                rsGrid(output.synth.ptr, 0)
                gridPrimed = false
            }
            for e in events { perform(e, on: output.synth.ptr) }
        }
        let notify = pending.isEmpty
        pending.append(Change(time: time, events: events, meter: meter, contactsOnly: contactsOnly,
                              isArp: isArp, arpStep: isArp ? arp.playhead : nil,
                              arpScore: isArp ? arp.score : [], pressureSample: pressureSample))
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
