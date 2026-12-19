import Foundation
import Observation
import Resonator

/// A missing phrase keeps the sample and strike policy of a pre-2.7 take.
/// The hand number is assigned when resolving a take. Independently recorded
/// gestures never excite each other, even on the same pitch.
struct Phrasing: Codable {
    var link: Float
    var repeated = false
    var hand: Int32 = 0
}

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
    var phrase: Phrasing? = nil
    var blend: LayerBlend? = nil
    var flowPart: FlowPart? = nil
    var chordLevel: Double? = nil
    // Before separate returns, the Duet knob was printed into the layer.
    // A missing value on legacy Duet hits assumes the old factory setting.
    var flowMix: Double? = nil
    // Presentation metadata only. The recording already contains the full
    // pitch, including its register. nil means an unsplit performance.
    var upperRow: Bool? = nil
    // A played step may be several octaves above its source finger.
    // Project that step onto the correct scale lane in a recorded take.
    var arpeggiated: Bool? = nil
    // Playback-only, never stamped into a raw recording. The saved fader
    // belongs to PlaybackSound so old and new gestures behave identically.
    var takeLevel: Double? = nil
    // A Strum crossing carries damping for the outgoing pitch and pick
    // balance for the incoming one. Record both alongside raw pressure.
    var ring: Float? = nil
    var stringGain: Float? = nil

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
    var previous: PreviousMix? = nil
    // Mixer label on the first event of a printed Duet take. The actual
    // patches and expression are already captured in the hits.
    var partner: FlowVoice? = nil
    enum Kind: String, Codable { case on, move, off }

    var repeatAttack: Bool { kind == .move && hit.phrase?.repeated == true }

    // One finger ID may play many separately articulated notes. Use one
    // boundary for recording, note displays, live MPE and MIDI files.
    var startsNote: Bool {
        kind == .on || repeatAttack || (kind == .move && hit.strikes != nil && hit.source?.mode.restrikes == true)
    }
}

func perform(_ event: BeatEvent, on synth: OpaquePointer, only index: Int? = nil) {
    let hit = event.hit
    if let previous = event.previous, event.kind == .move {
        var before = hit
        before.layers = previous.layers
        before.blend = previous.blend
        switchLayers(from: before, to: hit, on: synth)
        return
    }
    let gains = hit.layerGains
    var color = hit.neural?.color
    if color?.bowPitch ?? 0 > 0 {
        // Each slot carries the same two musicians. Share their level across
        // the audible parts so stacking patches doesn't triple the section.
        // Don't let a lower track level bring in MORE bow and breath.
        let voices = hit.takeLevel == nil ? gains : hit.voiceGains
        let weight = Float(1 / max(1, voices.sum()))
        color?.bodyLayer *= weight
        color?.airLayer *= weight
    }
    for (i, layer) in hit.layers.prefix(3).enumerated() where layer.enabled && (index == nil || i == index) {
        let id = Int32(hit.id * 4 + i)
        let midi = Float(hit.soundingPitch + Double(12 * layer.octave))
        let attack = event.kind == .move && (hit.strikes ?? 0) & (1 << i) != 0
        if attack, let openness = hit.ring, hit.source?.mode == .strum {
            rsRing(synth, id, openness)
        }
        if (event.kind == .on || attack), let design = layer.design {
            let part = hit.flowPart != nil ? RSDuet : (hit.playbackInput == .chords ? RSChord : RSLead)
            // Start with the actual recipe, even when the audio thread
            // drains the queue in the middle of a multi-note strike.
            rsSynthOn(
                synth, id, Int32(layer.patch), midi, Float(hit.velocity), Float(hit.pressure),
                Float(hit.slide), Float(gains[i]), Float(layer.pan), Float(hit.touch?.level ?? -1),
                design.shape, part, color != nil, color ?? RSColor(), hit.phrase?.hand ?? -1, hit.phrase?.link ?? 0)
            continue
        }
        if let touch = hit.touch, let color, event.kind != .off {
            // Put motion and its spectrum on the same audio boundary. This
            // also keeps a fast pressure repeat from losing its first frame.
            rsFinger(
                synth, id, event.kind == .on || attack, Int32(layer.patch), midi, Float(hit.velocity),
                Float(hit.pressure), Float(hit.slide), Float(gains[i]), Float(layer.pan), Float(touch.level),
                color, hit.phrase?.hand ?? -1, hit.phrase?.link ?? 0)
            continue
        }
        switch attack ? .on : event.kind {
        case .on:
            if let touch = hit.touch {
                rsTouchOn(
                    synth, id, Int32(layer.patch), midi, Float(hit.velocity), Float(hit.pressure),
                    Float(hit.slide), Float(gains[i]), Float(layer.pan), Float(touch.level))
            } else {
                let part = hit.flowPart != nil ? RSDuet : (hit.playbackInput == .chords ? RSChord : RSLead)
                rsPartOn(
                    synth, id, Int32(layer.patch), midi, Float(hit.velocity), Float(hit.pressure),
                    Float(hit.slide), Float(gains[i]), Float(layer.pan), part)
            }
        case .move:
            if let touch = hit.touch {
                rsTouchMove(synth, id, midi, Float(hit.pressure), Float(hit.slide), Float(touch.level))
            } else {
                rsMove(synth, id, midi, Float(hit.pressure), Float(hit.slide))
                if hit.chordLevel != nil || hit.flowPart == .bed {
                    rsLevel(synth, id, Float(gains[i]), Float(layer.pan))
                }
            }
        case .off: rsOff(synth, id)
        }
        if event.kind != .off, let color { rsColor(synth, id, color) }
    }
}

/// Arm on the first note. Each recorded gesture remembers its instrument stack.
@Observable final class Looper {
    private let ptr: OpaquePointer
    var bpm = 96 {
        didSet {
            guard bpm != oldValue && !clockEdit else { return }
            if playing {
                // The dial can move between timer callbacks. Finish that
                // fraction of a beat at the old rate before retiming.
                let stamp = now
                current = max(current, (stamp - anchor) * Double(oldValue) / 60)
                anchor = stamp - current * secondsPerBeat
            }
            onTransport(transport)
            if playing { rsGrid(ptr, position) }
        }
    }
    var bars = 4 {
        didSet {
            if bars != oldValue {
                if paused { stop() }
                clearPadGuide()
            }
        }
    }
    var metronome = false
    var playing = false
    private(set) var paused = false
    var recording = false
    var armed = false {
        didSet { if armed != oldValue { onArm(armed) } }
    }
    var followsClock = false {
        didSet {
            guard oldValue != followsClock else { return }
            if followsClock && (playing || paused) {
                let pending = recording || armed
                stop()
                armed = pending
            } else if !followsClock && !playing {
                armed = false
            }
        }
    }
    var count = 0
    private(set) var revision = 0
    var beats: Int { bars * 4 }
    var secondsPerBeat: Double { 60 / Double(bpm) }
    private let uptime: () -> Double
    private var now: Double { uptime() }
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var anchor = 0.0
    @ObservationIgnored private var clockEdit = false
    @ObservationIgnored private var current = 0.0
    @ObservationIgnored private var next = 0
    @ObservationIgnored private var cycle = 0
    @ObservationIgnored private var lastTick = -1
    @ObservationIgnored private var clickEnd = 0.0
    @ObservationIgnored private var takes: [[BeatEvent]] = []
    // A take is its original gestures AND the non-destructive edits to its
    // sound. Only committed takes go to disk or into an exported score.
    private var undone: [(events: [BeatEvent], sound: PlaybackSound, bars: Int)] = []
    var canUndo: Bool { !recording && !armed && count > 0 }
    var canRedo: Bool { !recording && !armed && !undone.isEmpty }
    @ObservationIgnored private var take: [BeatEvent] = []
    // Survives an early punch-out until this take reaches its first replay.
    @ObservationIgnored private var handoff = (duet: false, arp: false)
    @ObservationIgnored private var held: [Int: Hit] = [:]
    // Track the actual live note stream, including pedaled voices, separately
    // from both playback and the notes owned by the current take.
    @ObservationIgnored private var direct: [Int: Hit] = [:]
    @ObservationIgnored private var punch: (time: Double, count: Int)?
    @ObservationIgnored var strings = StringLights()
    @ObservationIgnored private(set) var sounding: [Int: Hit] = [:]
    private struct Entry {
        var event: BeatEvent
        let track: Int
        var wide = false
    }
    @ObservationIgnored private var timeline: [Entry] = []
    @ObservationIgnored private var edges: [Int] = []
    @ObservationIgnored private var active: [Int: Entry] = [:]
    @ObservationIgnored let duetMonitor = DuetMonitor()
    private(set) var instruments: [PlaybackSound] = []
    var tremoloBypassed = false {
        didSet { if oldValue != tremoloBypassed { revoice(map) } }
    }
    private(set) var hasSolos = false
    private(set) var playerTakes: Set<Int> = []
    // Rehearsal is visual only. Never inject a guide into the event
    // timeline, MPE, a new overdub, haptics or the Metal contact stream.
    private(set) var guideTakes: Set<Int> = []
    private(set) var guidedTake: Int?
    @ObservationIgnored private var lastGuide: Int?
    @ObservationIgnored private var guideLine: PracticeLine?

    private func clearPadGuide() {
        guidedTake = nil
        lastGuide = nil
        guideLine = nil
    }

    func showPadGuide(for index: Int?) {
        guard let index else {
            guidedTake = nil
            return
        }
        guard guideTakes.contains(index), takes.indices.contains(index) else { return }
        if lastGuide != index {
            let line = PracticeLine(events: takes[index], beats: beats)
            guard !line.isEmpty else { return }
            guideLine = line
            lastGuide = index
        }
        guidedTake = index
    }

    func togglePadGuide() {
        if guidedTake != nil {
            showPadGuide(for: nil)
        } else {
            let muted = guideTakes.filter { instruments[$0].mix.muted }.max()
            showPadGuide(for: lastGuide ?? muted ?? guideTakes.max())
        }
    }

    func padCues(map: Keymap, split: Bool) -> [PracticeCue] {
        guard guidedTake != nil, playing || paused, let guideLine else { return [] }
        return guideLine.cues(at: position, map: map, split: split)
    }

    var score: [BeatEvent] {
        timeline.compactMap { isTakeAudible($0.track) ? resolve($0) : nil }
    }
    var noteEdges: [BeatEvent] {
        edges.compactMap {
            let entry = timeline[$0]
            guard isTakeAudible(entry.track) else { return nil }
            var event = resolve(entry)
            if event.startsNote { event.kind = .on }
            return event
        }
    }
    @ObservationIgnored var onBeforeStop: () -> Void = {}
    @ObservationIgnored var onSave: () -> Void = {}
    @ObservationIgnored var onWillReplace: () -> Void = {}
    @ObservationIgnored var onMixChange: () -> Void = {}
    @ObservationIgnored var onBeforeRecord: () -> Void = {}
    @ObservationIgnored var onArm: (Bool) -> Void = { _ in }
    @ObservationIgnored var onTransport: (FlowTransport) -> Void = { _ in }
    @ObservationIgnored var startTempo: () -> Int? = { nil }
    @ObservationIgnored var onFirstReplay: (_ duet: Bool, _ arp: Bool) -> Void = { _, _ in }
    var transport: FlowTransport { FlowTransport(bpm: bpm, anchor: playing ? anchor : nil) }
    var position: Double { playing || paused ? current.truncatingRemainder(dividingBy: Double(beats)) : 0 }
    // The transport buttons can arrive between two timer callbacks. Read
    // the same clock as the recorder, preserving an exact seek downbeat
    // when subtracting the anchor rounds just below the requested beat.
    private var playhead: Double { max(current, (now - anchor) / secondsPerBeat) }
    private var captureEnd: Double { min(Double(beats), playhead - Double(cycle * beats)) }

    init(ptr: OpaquePointer, uptime: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) {
        self.ptr = ptr
        self.uptime = uptime
    }

    func toggleRecord() {
        if armed || recording { onBeforeStop() }
        else {
            duetMonitor.clear(on: ptr)
            onBeforeRecord()
        }
        // Start a new overdub from the downbeat, never halfway through a
        // paused bar. A blank or cancelled take keeps the redo stack.
        if paused { stop() }
        if recording {
            // A punch-out can beat the timer to the wrap. Catch up before
            // closing held notes or picking the current cycle's next event.
            tick()
            if recording { finish(at: position) }
        } else if armed {
            armed = false
        } else if followsClock || playing || count == 0 {
            armed = true
        } else {
            recording = true
            play()
        }
    }

    func record(_ event: BeatEvent, at time: Double? = nil) {
        // A finger planted before arming can start a take on its next
        // pressure attack or pluck. Capture a complete voice at that moment.
        // Unstamped keyboard events and timestamped sensor events must cross
        // a pending wrap before the armed/recording decision, on the same clock.
        let stamp = time ?? now
        strings.receive(event, at: stamp)
        if armed && !playing && !followsClock && event.hit.flowPart == nil && event.startsNote {
            play(at: stamp)
        }
        // A voice on the downbeat may reach the recorder just before its
        // 3 ms UI timer. Put that voice on the correct side of the wrap.
        if playing, recording || armed || handoff.duet || handoff.arp,
            stamp >= anchor + Double((cycle + 1) * beats) * secondsPerBeat
        {
            tick()
        }
        // Cross the boundary before tracking the event. A new note one
        // frame after the downbeat must land once at its actual offset.
        if playing, event.hit.flowPart == nil, event.hit.arpeggiated != true {
            if trackDirect(event, at: stamp) { return }
        } else if let punch, stamp < punch.time {
            // A queued gate from the old bar must not claim a handoff.
            return
        }
        guard recording else { return }
        let starts = event.kind == .move && event.startsNote && held[event.hit.id] == nil
        let beat = min(
            Double(beats) - 0.0001,
            max(take.last?.beat ?? 0, (stamp - anchor) / secondsPerBeat - Double(cycle * beats)))
        if event.kind != .on && !starts && held[event.hit.id] == nil { return }
        held[event.hit.id] = event.kind == .off ? nil : event.hit
        var captured = event
        captured.beat = beat
        if starts {
            captured.kind = .on
            captured.hit.ring = nil
            captured.previous = nil
        }
        if captured.kind == .on {
            if captured.hit.flowPart != nil { handoff.duet = true }
            if captured.hit.arpeggiated == true { handoff.arp = true }
        }
        take.append(captured)
    }

    // Copy the latest expression, never the most recent attack or mix
    // transition. These events go into the take only, not the live synth.
    private func carry(_ hit: Hit, at index: Int) {
        var voice = hit
        voice.strikes = nil
        voice.ring = nil
        voice.phrase?.repeated = false
        held[voice.id] = voice
        take.insert(BeatEvent(beat: 0, kind: .on, hit: voice), at: index)
    }

    // Return true when a timestamped event belongs to the pickup, not the
    // new pass. The gesture queue may deliver the last pre-wrap frame after
    // a keyboard event or the transport timer has already opened the take.
    private func trackDirect(_ event: BeatEvent, at time: Double) -> Bool {
        let id = event.hit.id
        switch event.kind {
        case .on: direct[id] = event.hit
        case .move:
            if direct[id] != nil || event.startsNote { direct[id] = event.hit }
        case .off: direct[id] = nil
        }
        guard let punch, time <= punch.time else { return false }
        if let i = take.prefix(punch.count).firstIndex(where: { $0.hit.id == id }) {
            take.remove(at: i)
            self.punch?.count -= 1
            held[id] = nil
        } else if time == punch.time {
            return false
        }
        if let hit = direct[id] {
            carry(hit, at: 0)
            self.punch?.count += 1
        }
        return true
    }

    func play(at time: Double? = nil) {
        guard !playing && !followsClock else { return }
        let stamp = time ?? now
        // The first played note and an explicit Play share this downbeat.
        // While armed the player can still change or cancel Duet's latch.
        // Check the underlying history because canRedo is false while armed.
        if armed && !paused && takes.isEmpty && undone.isEmpty,
            let tempo = startTempo(), (20...300).contains(tempo)
        {
            setClockTempo(tempo)
        }
        start(at: stamp, beat: paused ? current : 0)
    }

    // Publish tempo and beat origin together. A separate tempo notification
    // would briefly retime the live players before the start or seek.
    @discardableResult private func setClockTempo(_ value: Int) -> Bool {
        guard value != bpm else { return false }
        clockEdit = true
        defer { clockEdit = false }
        bpm = value
        return true
    }

    /// Only Start, Continue and Song Position seek. Ordinary F8 clock
    /// corrections move the time origin without replaying the current notes.
    func follow(_ beat: ClockBeat) {
        let seek = beat.seek || !playing
        if seek && playing {
            timer?.invalidate()
            if recording {
                finish(at: captureEnd)
                armed = true
            }
            silence()
        }
        let changed = setClockTempo(Int(beat.bpm.rounded()))
        if seek {
            start(at: beat.time, beat: beat.position)
        } else {
            let origin = beat.time - beat.position * secondsPerBeat
            // Reject sub-millisecond jitter while retaining fractional tempo.
            if changed || abs(origin - anchor) > 0.001 {
                anchor = origin
                onTransport(transport)
                // A timestamped F8 can arrive late. Move the modulation
                // grid to its current phase without replaying any notes or
                // dipping back into a cycle that already finished.
                let corrected = beat.position + max(0, now - beat.time) / secondsPerBeat
                let phase = max(Double(cycle * beats), corrected)
                rsGrid(ptr, phase.truncatingRemainder(dividingBy: Double(beats)))
            }
        }
    }

    private func start(at time: Double, beat: Double) {
        handoff = (false, false)
        direct.removeAll(keepingCapacity: true)
        paused = false
        if armed {
            recording = true
            armed = false
        }
        current = beat
        cycle = Int(beat) / beats
        next = 0
        // A seek or resume between beats waits for the next real click.
        lastTick = beat == beat.rounded(.down) ? -1 : Int(beat)
        anchor = time - beat * secondsPerBeat
        let offset = beat.truncatingRemainder(dividingBy: Double(beats))
        // Let the gesture queue give up its free-running clock first. The
        // shared phase must reach the synth before any chased or new notes.
        playing = true
        onTransport(transport)
        guard playing else { return }
        rsGrid(ptr, offset)
        if offset > 0 { chase(through: offset) }
        let timer = Timer(timeInterval: 0.003, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    func pause() {
        // External transport owns Continue. Stopping a recording commits
        // its held notes and disarms the next pass as Stop always has.
        guard !followsClock, !armed, !recording else { return stop() }
        guard playing else { return }
        halt(keepPosition: true)
    }

    func stop() {
        if armed || recording { onBeforeStop() }
        halt(keepPosition: false)
    }

    private func halt(keepPosition: Bool) {
        timer?.invalidate()
        timer = nil
        if recording { finish(at: captureEnd) }
        handoff = (false, false)
        direct.removeAll(keepingCapacity: true)
        let wasPlaying = playing
        // Preserve the absolute beat, including elapsed loop cycles. A
        // resumed MIDI sender must send Song Position + Continue at a wrap.
        current = keepPosition ? playhead : 0
        paused = keepPosition
        playing = false
        armed = false
        silence()
        if wasPlaying { onTransport(transport) }
    }

    func undo() {
        guard canUndo else { return }
        stop()
        onWillReplace()
        undone.append((takes.removeLast(), instruments.removeLast(), bars))
        rebuild()
    }

    func redo() {
        guard canRedo else { return }
        stop()
        onWillReplace()
        let restored = undone.removeLast()
        if takes.isEmpty { bars = restored.bars }
        takes.append(restored.events)
        instruments.append(restored.sound)
        rebuild()
    }

    func load(_ tracks: [[BeatEvent]], persist: Bool = true, instruments saved: [PlaybackSound]? = nil) {
        stop()
        if persist { onWillReplace() }
        undone.removeAll()
        clearPadGuide()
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

    /// Commit a rendered partner without restarting the transport. Adding a
    /// track at the end preserves every prior playback ID, including overdubs
    /// whose original finger IDs collided.
    @discardableResult
    func appendDuet(_ events: [BeatEvent], revision expected: Int, adopting draft: UUID? = nil) -> Bool {
        guard revision == expected, !armed, !recording, !playerTakes.isEmpty, !events.isEmpty,
            events.allSatisfy({ $0.hit.flowPart != nil }),
            (try? PerformanceFile.validateTakes([events], bars: bars)) != nil,
            events.contains(where: { $0.kind == .on && $0.beat < Double(beats) && $0.hit.layerGains.max() > 0 })
        else { return false }

        // Catch up the original score and the monitor together before
        // switching ownership. This may include a wrap and a handoff.
        if playing { tick() }
        guard revision == expected, !armed, !recording else { return false }
        onWillReplace()
        let adopted = duetMonitor.detach(draft, on: ptr)
        let index = takes.count
        var sound = PlaybackSound()
        sound.mix.solo = hasSolos
        undone.removeAll()
        takes.append(events)
        instruments.append(sound)
        makeScore()
        count = takes.count
        if playing { chase(through: position, only: index, adopting: adopted) }
        // A voice that ended exactly at the handoff must not ring forever.
        for id in adopted where sounding[id] == nil {
            for slot in 0..<3 { rsOff(ptr, Int32(id * 4 + slot)) }
        }
        onSave()
        return true
    }

    func isTakeAudible(_ index: Int) -> Bool {
        guard instruments.indices.contains(index) else { return false }
        let strip = instruments[index].mix
        return strip.level > 0 && !strip.muted && (!hasSolos || strip.solo)
    }

    func setTakeMix(_ strip: TakeMix, at index: Int) {
        guard instruments.indices.contains(index), (0...1).contains(strip.level) else { return }
        var updated = instruments
        updated[index].mix = strip
        setInstruments(updated)
    }

    func setTakeScene(_ scene: Scene?, at index: Int) {
        guard instruments.indices.contains(index), scene?.isPlayable ?? true else { return }
        var updated = instruments
        var sound = PlaybackSound()
        sound.mix = instruments[index].mix
        sound.mix.pinned = scene != nil
        if let scene {
            sound.change(from: scene, to: scene, replacing: Set(scene.layers.indices))
        }
        updated[index] = sound
        setInstruments(updated)
    }

    func resetTakeMix() {
        var updated = instruments
        for i in updated.indices { updated[i].mix = TakeMix() }
        setInstruments(updated)
    }

    func clearSolos() {
        var updated = instruments
        for i in updated.indices { updated[i].mix.solo = false }
        setInstruments(updated)
    }

    // Only the takes that exist when the change is made follow the new sound.
    // An overdub can still have its own instrumentation.
    func changeSound(from old: Scene, to scene: Scene, replacing slots: Set<Int>) {
        guard playing || paused, count > 0, !slots.isEmpty || old.layers != scene.layers || old.layerMode != scene.layerMode
        else { return }
        var mix = instruments
        for i in mix.indices where !mix[i].mix.pinned {
            mix[i].change(from: old, to: scene, replacing: slots)
        }
        setInstruments(mix)
    }

    func restoreInstruments() {
        var original = Array(repeating: PlaybackSound(), count: instruments.count)
        for i in original.indices { original[i].mix = instruments[i].mix }
        setInstruments(original)
    }

    // A seek chases the whole score. Inserting a partner repositions the
    // cursor just as far, but never touches the other players' voices.
    private func chase(through beat: Double, only track: Int? = nil, adopting ids: Set<Int> = []) {
        next = 0
        while next < timeline.count && timeline[next].event.beat <= beat {
            let entry = timeline[next]
            next += 1
            if let track, entry.track != track { continue }
            active[entry.event.hit.id] = entry.event.kind == .off ? nil : entry
        }
        for (id, entry) in active where isTakeAudible(entry.track) {
            if let track, entry.track != track { continue }
            if ids.contains(id) { sounding[id] = resolve(entry).hit }
            else { chase(entry) }
        }
    }

    // Chase the latest pressure and pitch without replaying old attacks,
    // previous mixer transitions or the last repeated strike.
    private func chase(_ entry: Entry) {
        var event = resolve(entry)
        event.kind = .on
        event.previous = nil
        event.hit.strikes = nil
        sounding[event.hit.id] = event.hit
        perform(event, on: ptr)
    }

    private func setInstruments(_ mix: [PlaybackSound]) {
        guard instruments != mix else { return }
        let previous = instruments
        instruments = mix
        hasSolos = mix.contains { $0.mix.solo }
        // Keep following muted notes in active, but don't feed a silent
        // player to the synth, the touch display, or the stereo export.
        for (id, entry) in active {
            if !isTakeAudible(entry.track) {
                if let prior = sounding.removeValue(forKey: id) {
                    var quiet = prior
                    quiet.layers = []
                    switchLayers(from: prior, to: quiet, on: ptr)
                }
            } else if let prior = sounding[id] {
                guard previous[entry.track] != mix[entry.track] else { continue }
                let hit = resolve(entry).hit
                switchLayers(from: prior, to: hit, on: ptr)
                sounding[id] = hit
            } else {
                chase(entry)
            }
        }
        onMixChange()
    }

    private func resolve(_ entry: Entry) -> BeatEvent {
        var event = entry.event
        let source = event.hit.source ?? Keymap(scale: .major, mode: .glide)
        if event.hit.flowPart != .rhythm { event.hit.pitch = map.adapt(event.hit.pitch, from: source) }
        if let harmony = event.hit.neural?.click?.harmony, map.scale != source.scale || map.root != source.root {
            let adapted = DepthHarmony(
                bow: Int(map.adapt(Double(harmony.bow), from: source).rounded()),
                wind: Int(map.adapt(Double(harmony.wind), from: source).rounded()))
            let melody = Int(event.hit.pitch.rounded())
            event.hit.neural?.click?.harmony = map.scale == source.scale && (36...77).contains(adapted.bow)
                && (58...90).contains(adapted.wind) ? adapted : DepthHarmony.voice(melody: melody, map: map)
        }
        event.hit.phrase?.hand = Int32(entry.track + 1)
        let level = instruments[entry.track].mix.level
        if level < 1 { event.hit.takeLevel = level }
        if let previous = event.previous, !instruments[entry.track].isOriginal {
            // A playback override must affect both sides of a recorded edit.
            // Otherwise a muted layer could leave its replacement hanging.
            var before = event.hit
            before.layers = previous.layers
            before.blend = previous.blend
            instruments[entry.track].apply(to: &before, wide: false)
            event.previous = PreviousMix(layers: before.layers, blend: before.blend)
        }
        instruments[entry.track].apply(to: &event.hit, wide: entry.wide)
        if tremoloBypassed { event.hit.neural?.articulation?.tremolo = 0 }
        return event
    }

    private func silence() {
        duetMonitor.silence(on: ptr)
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
        punch = nil
        guard !take.isEmpty else { return }
        for hit in held.values {
            take.append(BeatEvent(beat: max(take.last?.beat ?? 0, beat), kind: .off, hit: hit))
        }
        held.removeAll()
        onWillReplace()
        undone.removeAll()
        takes.append(take)
        instruments.append(PlaybackSound())
        take = []
        rebuild()
        next = timeline.firstIndex(where: { $0.event.beat > beat }) ?? timeline.endIndex
    }

    @ObservationIgnored private var map = Keymap()
    func revoice(_ map: Keymap) {
        self.map = map
        for (id, entry) in active where isTakeAudible(entry.track) {
            var hit = resolve(entry).hit
            hit.strikes = nil
            sounding[id] = hit
            perform(BeatEvent(beat: 0, kind: .move, hit: hit), on: ptr)
        }
    }
    private func makeScore() {
        duetMonitor.clear(on: ptr)
        defer { revision &+= 1 }
        hasSolos = instruments.contains { $0.mix.solo }
        // A single planted finger can start multiple overdubs. Reassign
        // collisions from the top of the available signed layer-ID range.
        var used = Set<Int>()
        var spare = Int(Int32.max) / 4
        timeline = takes.enumerated().flatMap { track, events in
            var ids = [Int: Int]()
            return events.map { event -> Entry in
                var entry = Entry(event: event, track: track)
                let id = event.hit.id
                if ids[id] == nil {
                    if used.insert(id).inserted {
                        ids[id] = id
                    } else {
                        while used.contains(spare) { spare -= 1 }
                        used.insert(spare)
                        ids[id] = spare
                    }
                }
                entry.event.hit.id = -ids[id]!
                return entry
            }
        }.sorted { $0.event.beat < $1.event.beat }
        edges.removeAll(keepingCapacity: true)
        var players = Set<Int>()
        var guides = Set<Int>()
        var sampledAt: [Int: Double] = [:]
        for i in timeline.indices {
            // A held live note can cross the loop boundary. Its recorded copy
            // has its own voice IDs until the original finger lifts.
            let event = timeline[i].event
            let hit = event.hit
            if event.kind != .move || event.startsNote { edges.append(i) }
            // A switch to a sampled instrument needs the interval since its
            // last sample start, even if the original layer was a synth.
            if event.kind == .on {
                if hit.flowPart == nil {
                    players.insert(timeline[i].track)
                    if hit.playbackInput == .pad && hit.arpeggiated != true { guides.insert(timeline[i].track) }
                }
                sampledAt[hit.id] = hit.pitch
            } else if event.kind == .off {
                sampledAt[hit.id] = nil
            } else if hit.strikes != nil, let origin = sampledAt[hit.id] {
                let wide = abs(hit.pitch - origin) >= 6
                timeline[i].wide = wide
                if wide || hit.source?.mode.restrikes == true { sampledAt[hit.id] = hit.pitch }
            }
        }
        playerTakes = players
        guideTakes = guides
        // Takes only append or undo from the end. Loading a replacement,
        // even one with matching indices, always clears the cached part.
        if let lastGuide, !guides.contains(lastGuide) { clearPadGuide() }
    }
    private func rebuild() {
        makeScore()
        count = takes.count
        onSave()
    }

    private func tick() {
        current = playhead
        let round = Int(current) / beats
        if round > cycle {
            if recording { finish(at: Double(beats)) }
            silence()
            if armed {
                armed = false
                recording = true
                // Only a quantized overdub inherits held notes. Blank
                // takes and generated Duet/Arp gates need a fresh onset.
                if !takes.isEmpty {
                    for id in direct.keys.sorted() {
                        if let hit = direct[id] { carry(hit, at: take.count) }
                    }
                    punch = (anchor + Double(round * beats) * secondsPerBeat, take.count)
                }
            }
            cycle = round
            next = 0
            // Dotted periods do not necessarily divide the loop length.
            // Re-enter at the local beat, including timer overshoot.
            rsGrid(ptr, position)
            // Consume before notifying: releasing live gates may synchronously
            // send note-offs back to the recorder on this same downbeat.
            let parts = handoff
            handoff = (false, false)
            if parts.duet || parts.arp {
                onFirstReplay(parts.duet, parts.arp)
                guard playing else { return }
            }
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
            next += 1
            active[entry.event.hit.id] = entry.event.kind == .off ? nil : entry
            guard isTakeAudible(entry.track) else { continue }
            let e = resolve(entry)
            if e.hit.source?.mode == .strum { strings.receive(e, at: now) }
            perform(e, on: ptr)
            sounding[e.hit.id] = e.kind == .off ? nil : e.hit
        }
        duetMonitor.advance(to: position, on: ptr)
    }
}
