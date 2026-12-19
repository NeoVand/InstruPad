import Foundation

enum FlowStyle: String, Codable, CaseIterable {
    case ripple = "Ripple"
    case sway = "Sway"
    case cascade = "Cascade"
    case answer = "Answer"

    var division: Int {
        switch self {
        case .ripple, .answer: return 2
        case .sway: return 3
        case .cascade: return 4
        }
    }

    var hint: String {
        switch self {
        case .ripple: return "A low note and gently unfolding chords"
        case .sway: return "Triplets that lean into the next beat"
        case .cascade: return "Quick, alternating sixteenths"
        case .answer: return "Leave space after a phrase for a melodic reply"
        }
    }
}

enum FlowVoice: String, Codable, CaseIterable {
    case felt = "Felt"
    case drums = "Drums"
    case percussion = "Percussion"
    case ambient = "Ambient"
    case crystal = "Crystal"
    case wood = "Wood"
    case string = "String"
    case tines = "Tines"
    case chamber = "Chamber"
    case rotor = "Rotor"
    case orbit = "Orbit"
    case ember = "Ember"

    var isSynth: Bool {
        switch self {
        case .tines, .chamber, .rotor, .orbit, .ember: return true
        default: return false
        }
    }

    var isRhythm: Bool { self == .drums || self == .percussion }

    var hint: String {
        switch self {
        case .drums: return "Warm kick, brushed snare and closed hat"
        case .percussion: return "Hand drum, wood taps and shaker"
        case .ambient: return "Slow, wide swells that follow your chords"
        case .felt: return "Felt upright and low strings"
        case .crystal: return "Celeste over a soft halo"
        case .wood: return "Marimba and plucked strings"
        case .string: return "Plucked koto and bowed cello"
        case .tines: return "Warm electric piano with quiet inner chord voices"
        case .chamber: return "Bowed harmonies that lean into long phrases"
        case .rotor: return "Wide rotating organ and a soft second manual"
        case .orbit: return "Wavetable bells moving between the speakers"
        case .ember: return "Short, filtered pulses and a syncopated low end"
        }
    }

    func hint(for style: FlowStyle) -> String {
        switch self {
        case .drums:
            switch style {
            case .ripple: return "A relaxed backbeat with soft hats"
            case .sway: return "A rolling triplet shuffle"
            case .cascade: return "Broken kicks and sixteenth-note hats"
            case .answer: return "Brush fills in the gaps you leave"
            }
        case .percussion:
            switch style {
            case .ripple: return "Syncopated hand drum and wood"
            case .sway: return "A lilting three-against-two hand pattern"
            case .cascade: return "Alternating palms and fine shaker strokes"
            case .answer: return "Leave space for a hand drum reply"
            }
        case .ambient:
            switch style {
            case .ripple: return "Hold a chord to open a soft, wide pad"
            case .sway: return "Breathe in and out over two beats"
            case .cascade: return "A high shimmer above sustained harmony"
            case .answer: return "Lift to leave a wash of harmony"
            }
        case .tines, .chamber, .rotor, .orbit, .ember:
            return style == .answer ? "Lift your fingers to hear a reply from " + rawValue : hint
        default: return style.hint
        }
    }

    func bassLayers(gain: Double) -> [Layer] {
        switch self {
        case .felt: return [Layer(17, gain, pan: -0.105), Layer(14, gain * 0.22, pan: 0.07)]
        case .wood: return [Layer(5, gain * 0.58, pan: -0.08), Layer(3, gain * 0.27, pan: 0.06)]
        case .crystal: return [Layer(0, gain * 0.30, pan: -0.07), Layer(10, gain * 0.25, pan: 0.08)]
        case .string: return [Layer(14, gain * 0.56, pan: -0.10), Layer(3, gain * 0.21, pan: 0.10)]
        case .tines, .chamber, .rotor, .orbit, .ember: return synthLayers(bass: true, gain: gain, pan: -0.04)
        default: return []
        }
    }

    func layers(gain: Double, pan: Double) -> [Layer] {
        switch self {
        case .felt: return [Layer(17, gain, pan: pan)]
        case .crystal: return [Layer(10, 0.33 * gain, pan: pan), Layer(0, 0.075 * gain, pan: -pan)]
        case .wood: return [Layer(5, 0.53 * gain, pan: pan), Layer(3, 0.20 * gain, pan: -pan)]
        case .ambient: return [Layer(4, 0.60 * gain, pan: pan)]
        case .drums, .percussion: return []
        case .tines, .chamber, .rotor, .orbit, .ember: return synthLayers(bass: false, gain: gain, pan: pan)
        case .string: return [Layer(3, 0.40 * gain, pan: pan), Layer(14, 0.29 * gain, pan: -pan)]
        }
    }
}

struct FlowSettings: Equatable, Codable {
    var enabled = false
    var style = FlowStyle.ripple
    var voice = FlowVoice.felt
    var fill = 0.62
    var mix = 0.60
    var follow = true
    var tails = true
    var bass = true
    var latch = false
    var response = FlowResponse.natural

    var followsTaps: Bool { follow && !latch }
}

extension FlowSettings {
    /// Older sessions carry the complete mix but predate the latch switch.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            enabled: try values.decode(Bool.self, forKey: .enabled),
            style: try values.decode(FlowStyle.self, forKey: .style),
            voice: try values.decode(FlowVoice.self, forKey: .voice),
            fill: try values.decode(Double.self, forKey: .fill),
            mix: try values.decode(Double.self, forKey: .mix),
            follow: try values.decode(Bool.self, forKey: .follow),
            tails: try values.decode(Bool.self, forKey: .tails),
            bass: try values.decode(Bool.self, forKey: .bass),
            latch: try values.decodeIfPresent(Bool.self, forKey: .latch) ?? false,
            response: try values.decodeIfPresent(FlowResponse.self, forKey: .response) ?? .natural)
    }
}

enum FlowPart: String, Codable { case bass, line, reply, rhythm, bed }

/// A snapshot is safe to send to the gesture queue. Never read observable
/// transport state or touch AppKit while deciding what to sound next.
struct FlowTransport: Equatable {
    var bpm = 96
    var anchor: Double?
}

struct FlowMeter {
    var bpm = 96.0
    var confidence = 0.0
    var beat = 0.0
    var time = 0.0
    var running = false
    var latchedChord: [Int] = []
    var sustained: [Int] = []
    var upcoming: [FlowMotif.Note] = []
    var grid: LatchedBeat?
}

/// Estimate the next occupied slot from recent rhythms, including alternating
/// long/short pairs. Compare in beats so the estimate follows tempo changes.
/// Reserve just one slot. A missed entrance is space to answer, not an
/// instruction to keep playing an imaginary rhythm.
struct FlowRhythm {
    private var attacks = [Double]()

    mutating func hear(at beat: Double) {
        if let last = attacks.last {
            if beat - last < 0.17 { return }
            if beat - last > 2.5 { attacks.removeAll(keepingCapacity: true) }
        }
        if attacks.count == 9 { attacks.removeFirst() }
        attacks.append(beat)
    }

    var nextAttack: Double? {
        let n = attacks.count
        guard n >= 4 else { return nil }
        for period in 1...min(4, (n - 1) / 2) {
            let end = n - 1
            var matches = true
            for k in 0..<max(2, period) {
                let i = end - k
                let recent = attacks[i] - attacks[i - 1]
                let earlier = attacks[i - period] - attacks[i - period - 1]
                if abs(recent - earlier) > min(0.14, 0.21 * earlier) {
                    matches = false
                    break
                }
            }
            guard matches else { continue }
            let duration = attacks[n - period] - attacks[end - period]
            return attacks[end] + duration
        }
        return nil
    }

    func reserved(_ beat: Double) -> Bool {
        guard let nextAttack else { return false }
        return abs(beat - nextAttack) < 0.15
    }
}

/// Event-driven. The same clock and decisions run in the live instrument
/// and in the offline listening study. All times are in uptime seconds.
struct FlowEngine {
    private struct Voice {
        var hit: Hit
        let end: Double
    }
    private(set) var settings = FlowSettings()
    private var transport = FlowTransport()
    private var pulse = FlowPulse()
    private var rhythm = FlowRhythm()
    private var music = FlowHarmony()
    private var dynamics = FlowDynamics()
    private var motif = FlowMotif()
    private var map = Keymap()
    private var voices = [Voice]()
    private var held = [Int]()
    private var fingers = Set<Int>()
    private var resumeUntil = -Double.infinity
    private var chord = [Int]()
    private var leadID: Int?
    private var lead = 60
    private var primaryX = 0.5
    private var padEnergy = 0.0
    private var energy = 0.0, height = 0.5
    private var lastLevelTime = 0.0
    private var previousAttack = -Double.infinity
    private var lastMove = -Double.infinity
    private var lastOn = -Double.infinity
    private var lifted: Double?
    private var busy = 0.0
    private var nextStep = 0
    private var bassAt: Int?
    private var responses = 0
    private var opening: Double?
    private(set) var running = false

    private var bpm: Double { transport.anchor != nil ? Double(transport.bpm) : pulse.bpm }
    private var division: Double {
        if settings.voice.isRhythm { return settings.style == .sway ? 3 : 4 }
        return Double(settings.style.division)
    }
    private var tailBeats: Double {
        settings.tails ? (settings.style == .answer ? 2.5 : 1.1 + 0.75 * unit(settings.fill)) : 0
    }

    var latchedBeat: LatchedBeat? {
        guard settings.enabled && settings.latch && running && transport.anchor == nil else { return nil }
        return pulse.grid
    }

    func meter(at time: Double) -> FlowMeter {
        FlowMeter(
            bpm: bpm, confidence: pulse.confidence, beat: beat(at: time), time: time, running: running,
            latchedChord: settings.latch ? chord : [],
            sustained: settings.voice == .ambient ? voices.map { Int($0.hit.pitch) } : [],
            upcoming: motif.plan, grid: latchedBeat)
    }

    private func beat(at time: Double) -> Double {
        if let anchor = transport.anchor { return max(0, (time - anchor) * bpm / 60) }
        return pulse.beat(at: time)
    }

    // The bass sits just behind the downbeat to let the finger speak first.
    // Upper notes lean into and out of a phrase by a few milliseconds.
    private func scheduled(_ step: Int) -> Double {
        let beat = Double(step) / division
        let slot = step % (Int(division) * 4)
        if settings.voice.isRhythm {
            let offbeat = !slot.isMultiple(of: Int(division))
            let lag = offbeat ? (slot.isMultiple(of: 2) ? 0.003 : 0.011) : (slot % (2 * Int(division)) == 0 ? 0 : 0.009)
            let pocket = settings.voice == .percussion ? 0.006 : 0.002
            let lean = offbeat ? pocket * (1 + 0.5 * sin(Double(step) * 1.7)) : 0
            return beat + (lag + lean) * bpm / 60
        }
        let seconds = slot == 0 ? 0.028 : (slot < 3 ? 0 : (slot.isMultiple(of: 2) ? 0.006 : 0.013))
        let offset = settings.voice.isSynth ? dynamics.lag(beat: beat, style: settings.style) : 0
        return beat + seconds * bpm / 60 + offset
    }

    /// Solve only as far as the next attack, gate or tail. Phase correction
    /// bends the local tempo slightly, so refine the estimate twice.
    func delay(at time: Double) -> Double? {
        guard running else { return nil }
        var deadline = min(scheduled(nextStep), motif.next ?? .infinity)
        for voice in voices { deadline = min(deadline, voice.end) }
        if let lifted { deadline = min(deadline, lifted + tailBeats) }
        var target = time
        for _ in 0..<3 { target += (deadline - beat(at: target)) * 60 / bpm }
        return max(0.0003, min(target, opening ?? .infinity) - time)
    }

    private mutating func release(where end: (Hit) -> Bool) -> [BeatEvent] {
        var events: [BeatEvent] = []
        voices.removeAll { voice in
            guard end(voice.hit) else { return false }
            events.append(BeatEvent(beat: 0, kind: .off, hit: voice.hit))
            return true
        }
        return events
    }

    mutating func stop() -> [BeatEvent] {
        resumeUntil = -.infinity
        running = false
        opening = nil
        motif = FlowMotif()
        lifted = nil
        leadID = nil
        held.removeAll()
        fingers.removeAll()
        chord.removeAll()
        return release { _ in true }
    }

    // Even completely dry, detached taps can establish a shared pulse.
    // A silence stops the scheduler immediately without erasing that beat.
    private mutating func rest(at time: Double) -> [BeatEvent] {
        let events = stop()
        resumeUntil = time + (2.8 - tailBeats) * 60 / bpm
        return events
    }

    /// Give a running latch the first bar of a new take, even if both
    /// hands are up. Re-articulate at the new origin so the recorder sees
    /// complete, balanced notes. Regular playback and seeks still reset.
    mutating func enterTake(_ clock: FlowTransport, at time: Double) -> [BeatEvent] {
        guard latchedBeat != nil, clock.anchor != nil else { return [] }
        transport = clock
        rhythm = FlowRhythm()
        motif = FlowMotif()
        dynamics = FlowDynamics()
        music.beginPhrase()
        bassAt = nil
        responses = 0
        lastOn = -.infinity
        let position = beat(at: time)
        nextStep = Int(floor(position * division)) + 1
        music.harmonize(map, beat: position, held: [lead], chord: chord)
        if settings.voice.isRhythm || settings.voice == .ambient {
            opening = time + (settings.voice.isRhythm ? 0.003 : 0.035)
        } else {
            opening = settings.bass && settings.style != .answer && chord.isEmpty ? time + 0.058 : nil
        }
        return release { _ in true }
    }

    mutating func configure(_ new: FlowSettings, map: Keymap, transport: FlowTransport, at time: Double, setTempo: Bool = false)
        -> [BeatEvent]
    {
        let old = settings
        let newTuning = map != self.map && !map.changesOnlyStroke(from: self.map)
        let restart = newTuning || (transport.anchor == nil) != (self.transport.anchor == nil)
        let resetClock = setTempo || transport.bpm != self.transport.bpm || !new.latch && new.follow != old.follow
        self.transport = transport
        settings = new
        if newTuning { music = FlowHarmony() }
        self.map = map
        if !new.enabled || restart || new.fill <= 0 || new.mix <= 0 {
            return stop()
        }
        let changedReply = old.response != new.response || old.shapesReply != new.shapesReply
        if changedReply || old.style != new.style || old.voice != new.voice {
            motif = FlowMotif()
        }
        if old.latch != new.latch {
            resumeUntil = -.infinity
            if !new.latch && held.isEmpty { return stop() }
            if running && new.latch {
                // Take over the current pulse, even during a short reply.
                lifted = nil
                busy = 0
                rhythm = FlowRhythm()
                pulse.freeze(at: time)
            }
        }
        if resetClock { pulse.setTempo(transport.bpm, at: time) }
        if running && (old.style != new.style || old.voice != new.voice) {
            nextStep = Int(floor(beat(at: time) * division)) + 1
            opening = new.voice == .ambient && lifted == nil ? time + 0.010 : nil
            if new.voice == .ambient { padEnergy = energy }
            bassAt = nil
            responses = 0
        }
        if !new.tails && lifted != nil { return stop() }
        return release { hit in
            let low = hit.flowPart == .bass || (hit.flowPart == .bed && hit.pitch < 48)
                || (hit.flowPart == .rhythm && [19, 22].contains(hit.layers.first?.patch ?? 0))
            return (low && !new.bass) || old.style != new.style || old.voice != new.voice
                || (changedReply && hit.flowPart == .reply)
        }
    }

    private mutating func answerMelody(at time: Double, occupied: [Int]) {
        guard settings.shapesReply, motif.listening else { return }
        let at = beat(at: time)
        var guide = music
        guide.harmonize(map, beat: at, held: occupied, chord: chord)
        motif.answer(at: at, bpm: bpm, settings: settings, map: map, harmony: guide.harmony,
                     occupied: occupied + voices.map { Int($0.hit.pitch) })
    }

    /// The lead goes to the synth before this method runs. A contact stream,
    /// an on-screen key and a physical key all have distinct stable voice IDs.
    mutating func listen(_ inputs: [Hit], at time: Double, repeatAttack: Bool = false) -> [BeatEvent] {
        guard settings.enabled, settings.fill > 0, settings.mix > 0 else { return [] }
        let human = inputs.filter { $0.flowPart == nil }
        guard !human.isEmpty else {
            if running && lifted == nil {
                answerMelody(at: time, occupied: [])
                leadID = nil
                held = []
                fingers.removeAll(keepingCapacity: true)
                responses = 0
                if settings.latch {
                    // Keep the actual keys free, not an invented sustained
                    // finger. Even a tap shorter than the opening delay counts.
                    return energy > 0.012 ? [] : stop()
                }
                if !settings.tails { return rest(at: time) }
                lifted = beat(at: time)
                opening = nil
            }
            return []
        }
        var events = [BeatEvent]()
        if let lifted, beat(at: time) - lifted >= tailBeats { events += rest(at: time) }
        let first = !running
        let parts = human.filter { $0.input == .chords }
        let melody = human.filter { $0.input != .chords }
        guard
            let primary = (melody.isEmpty ? parts : melody).max(by: { a, b in
                if (a.input == .pad) != (b.input == .pad) { return b.input == .pad }
                return a.pitch == b.pitch ? a.id < b.id : a.pitch < b.pitch
            })
        else { return [] }
        let note = Int(primary.pitch.rounded())
        let step = leadID == primary.id && note != lead && map.mode.stepped
        let newStrike = first || !fingers.contains(primary.id) || repeatAttack || step
        let changed = note != lead || leadID != primary.id
        let attack = newStrike || human.contains { !fingers.contains($0.id) }
        let oldChord = chord
        if !settings.latch || !parts.isEmpty {
            chord = parts.map { Int($0.pitch.rounded()) }.sorted()
        }
        let oldHeld = held
        held = human.map { Int($0.pitch.rounded()) }.sorted()
        fingers.removeAll(keepingCapacity: true)
        for hit in human { fingers.insert(hit.id) }
        if settings.shapesReply, !first {
            if oldChord != chord && !chord.isEmpty && motif.answering(at: beat(at: time)) {
                motif = FlowMotif()
                events += release { $0.flowPart == .reply }
            }
            // A number key can remain held under the entire exchange.
            // Its top voice must never become part of the melody.
            if melody.isEmpty {
                answerMelody(at: time, occupied: held)
            } else if motif.answering(at: beat(at: time)) {
                events += release { $0.flowPart == .reply }
            }
        }
        if settings.latch && !first && oldChord == chord {
            // Let every lead note sound immediately. Only explicit chord
            // changes redirect the phrase. The voicer still checks the
            // real hand for collisions when choosing the next note.
            if settings.shapesReply, !melody.isEmpty {
                motif.hear(primary, at: beat(at: time), repeatAttack: repeatAttack, map: map)
            }
            express(primary, at: time)
            return events
        }
        if first {
            if time > resumeUntil {
                pulse = FlowPulse()
                rhythm = FlowRhythm()
                music.beginPhrase()
                dynamics = FlowDynamics()
                previousAttack = -Double.infinity
                lastOn = -Double.infinity
                busy = 0
                energy = 0
                padEnergy = 0
                bassAt = nil
            }
            if time > resumeUntil || (settings.followsTaps && transport.anchor == nil) {
                pulse.strike(at: time, bpm: transport.bpm)
            }
            running = true
            nextStep = Int(floor(beat(at: time) * division)) + 1
        } else if newStrike && settings.followsTaps && transport.anchor == nil {
            pulse.strike(at: time, bpm: transport.bpm)
        }
        if settings.shapesReply, !melody.isEmpty {
            motif.hear(primary, at: beat(at: time), repeatAttack: repeatAttack, map: map)
        }
        if newStrike {
            let onset = beat(at: time)
            if !settings.latch {
                rhythm.hear(at: onset)
                dynamics.hear(beat: onset, strength: primary.touch?.level ?? primary.pressure)
            }
            // If the free-running grid arrived a little before the hand,
            // catch the new bar with the player instead of waiting a beat.
            if settings.voice.isRhythm || settings.voice == .ambient {
                let nearGrid = onset * division - floor(onset * division) < 0.25
                if first && (settings.voice == .ambient || nearGrid) {
                    opening = time + (settings.voice.isRhythm ? 0.003 : 0.035)
                }
            } else if settings.bass && settings.style != .answer && chord.isEmpty,
                bassAt != Int(onset / 4), first || onset.truncatingRemainder(dividingBy: 4) < 0.31,
                opening == nil
            {
                opening = time + 0.058
            }
        }
        if attack || changed || oldChord != chord || oldHeld != held {
            let interval = time - previousAttack
            if interval > 0.085 && (newStrike || (leadID == primary.id && changed)) {
                busy = settings.latch ? 0 : 0.54 * busy + 0.46 * unit(1.45 - interval * bpm / 36)
                music.hear(note)
                previousAttack = time
            }
            lastMove = time
            let reentry = lifted != nil
            let harmonyChanged = oldChord != chord
            let playing = held
            let answerFinished = settings.style == .answer && (reentry || newStrike || harmonyChanged)
            if harmonyChanged && settings.voice == .ambient && !chord.isEmpty { opening = time + 0.028 }
            events += release { hit in
                if hit.flowPart == .rhythm { return false }
                if hit.flowPart == .bed { return answerFinished }
                return (reentry && hit.flowPart == .reply) || harmonyChanged
                    || playing.contains { !FlowHarmony.clear(Int(hit.pitch), of: $0) }
            }
        }
        lead = note
        leadID = primary.id
        lifted = nil
        primaryX = primary.x
        height = unit(primary.slide)
        express(primary, at: time)
        if settings.voice == .ambient,
            first || oldChord != chord && !chord.isEmpty || settings.style == .answer && attack
        {
            music.harmonize(map, beat: beat(at: time), held: held, chord: chord)
        }
        return events
    }

    private mutating func express(_ primary: Hit, at time: Double) {
        // The calibrated level protects a feather touch. Aftertouch opens
        // the arrangement without a loud block chord at first contact.
        let touch = unit(primary.touch?.level ?? primary.pressure)
        let level = unit(sqrt(touch) * (0.91 + 0.23 * Double(primary.neural?.aftertouch ?? 0)))
        // Let a bowed release carry into the response. The final sensor
        // sample just before lift is often almost silent.
        let decay = exp(-max(0, time - lastLevelTime) / 0.48)
        // Keep the established backing level through stray light touches.
        // Stronger gestures can still accent the groove, and Mix stays live.
        let floor = settings.latch ? min(0.58, energy) : 0
        energy = max(floor, level, energy * decay)
        if settings.voice == .ambient {
            // Hold enough energy from a passing note for the bow to speak.
            padEnergy = max(energy, padEnergy * pow(decay, 0.38))
        }
        lastLevelTime = time
    }

    mutating func advance(at time: Double, serial: inout Int) -> [BeatEvent] {
        guard running else { return [] }
        let position = beat(at: time)
        if let lifted, position + 0.0001 >= lifted + tailBeats { return rest(at: time) }
        var events: [BeatEvent] = []
        voices.removeAll { voice in
            guard voice.end <= position + 0.0001 else { return false }
            events.append(BeatEvent(beat: 0, kind: .off, hit: voice.hit))
            return true
        }
        let first = opening.map { time >= $0 - 0.0001 } ?? false
        if first { opening = nil }
        let step = Int(floor((position + 0.0001) * division))
        let grid = step >= nextStep && position + 0.0001 >= scheduled(step)
        if grid { nextStep = step + 1 }
        let planned = motif.take(at: position, bpm: bpm)
        if planned == nil && (motif.answering(at: position) || (motif.hasPhrase && !settings.latch)) { return events }
        guard planned != nil || first || (grid && opening == nil) else { return events }
        let beat = planned?.beat ?? Double(step) / division
        // A stalled device never replays a backlog of attacks.
        guard planned != nil || first || (position - scheduled(step)) * 60 / bpm < 0.050,
            time - lastOn >= 0.069, (planned?.strength ?? energy) > 0.012
        else { return events }
        let gap = (time - lastMove) * bpm / 60
        let style = settings.style
        let fill = unit(settings.fill)
        let bar = Int(beat / 4)
        let slot = step % (4 * Int(division))
        if settings.voice.isRhythm {
            let after = lifted.map { position - $0 }
            if style == .answer && after == nil && gap < 1.25 { return events }
            if style == .answer && rhythm.reserved(beat) { return events }
            if let after, style == .answer && after < 0.20 { return events }
            let strokes = Drum.pattern(
                hand: settings.voice == .percussion, style: style, bar: bar, slot: slot,
                fill: fill, low: settings.bass, height: height, energy: energy, busy: busy,
                answering: style == .answer && after != nil)
            for (piece, accent) in strokes {
                let tail = after.map { unit((tailBeats - $0) / max(0.5, tailBeats * 0.68)) } ?? 1
                if tail < 0.19 || (after ?? 0) > 0.57 && piece.isLow { continue }
                // The drummer remembers where the player regularly lands
                // and leaves those attacks free of decorative ghost strokes.
                if accent < 0.40 && rhythm.reserved(beat) { continue }
                let presence = min(1, energy * 1.5) * tail
                // Accent a player landing on the beat. Give a busy right
                // hand space by pulling its inner subdivisions back.
                let support = gap < 0.10 ? 1.08 : 1 - 0.14 * busy
                let gain = piece.level * unit(settings.mix) * presence * support
                serial += 2
                let hit = Hit(
                    id: serial, pitch: Double(piece.lane), velocity: unit(accent * (0.48 + 0.66 * energy)),
                    pressure: energy, slide: height, x: primaryX, layers: [Layer(piece.rawValue, gain, pan: piece.pan)],
                    source: map, input: .chords, flowPart: .rhythm, flowMix: settings.mix)
                voices.append(Voice(hit: hit, end: position + piece.gate * bpm / 60))
                events.append(BeatEvent(beat: 0, kind: .on, hit: hit))
                lastOn = time
            }
            return events
        }
        if settings.voice == .ambient {
            if style == .answer {
                if let lifted {
                    guard position - lifted >= 0.24, lifted + tailBeats - position > 0.55 else { return events }
                } else if gap < 1.5 { return events }
            }
            events += swell(at: position, serial: &serial)
            lastOn = time
            return events
        }
        // A regular sequence of short taps can carry the same left-hand
        // rhythm as legato playing. Only bridge a known gap if the next
        // entrance is still at least a third of a beat away.
        let bridge =
            lifted != nil && style != .answer && gap >= 0.40 && gap < 0.85
            && (rhythm.nextAttack ?? -.infinity) - beat >= 0.34
        let answering = planned != nil || (lifted != nil && !bridge)
        let remaining = lifted.map { $0 + tailBeats - position } ?? .infinity
        let replyLimit = style == .answer ? 1 + Int(4 * fill) : (fill >= 0.88 ? 2 : 1)
        // A staccato articulation isn't an invitation to play a new line.
        // Wait through normal spaces between taps and leave a full release.
        if let lifted, !bridge, planned == nil {
            let wait = style == .answer ? 0.30 : 0.58 + 0.20 * (1 - fill)
            guard style == .answer || slot != 0,
                position - lifted >= wait, remaining >= 0.39,
                responses < replyLimit, style == .answer || gap > 1.05
            else { return events }
        }
        let density = unit(fill * (0.54 + 0.40 * height + 0.46 * energy))
        let downbeat = step.isMultiple(of: Int(division))
        // Hand the bass back to the partner once the physical chord ends.
        // Its notes remain as a harmonic instruction while latched.
        let chordSounding = !chord.isEmpty && (!settings.latch || chord.allSatisfy(held.contains))
        let bassDue =
            settings.bass && lifted == nil && !chordSounding && style != .answer && lead >= 40
            && bar != bassAt && (first || (downbeat && slot <= Int(division) && gap > 0.03))
            && (fill >= 0.20 || (bar.isMultiple(of: 2) && fill >= 0.07))
        let phrasing = settings.voice.accompaniment(at: beat)
        if !bassDue && planned == nil {
            guard !first, gap > 0.21 + 0.24 * busy, time - lastMove > 0.11,
                !rhythm.reserved(beat)
            else { return events }
            if style == .answer && !answering && gap < 1.5 { return events }
            let threshold = priority(slot: slot, bar: bar, answering: answering) + (bridge ? 0.13 : 0)
            // The number row supplies a single harmonic instruction. Its
            // three or four sounding voices still constrain pitch spacing,
            // but only extra melody fingers should thin out the rhythm.
            let extraFingers = max(0, held.count - (chordSounding ? chord.count : 0) - 1)
            let reduction = 0.10 * Double(extraFingers) + busy * unit(1.3 - gap) * 0.38
            let space = answering || style == .answer ? 0.0 : phrasing.space
            guard density >= max(0.12, threshold + reduction + space) else { return events }
        }
        music.harmonize(map, beat: beat, held: settings.latch ? [lead] : held, chord: chord)
        let part: FlowPart
        let pitch: Int
        if let planned {
            part = .reply
            pitch = planned.pitch
            events += release { $0.flowPart == .reply }
        } else if bassDue, let low = music.bass(below: lead, held: held) {
            part = .bass
            pitch = low
            bassAt = bar
            events += release {
                $0.flowPart == .bass || Int($0.pitch) - low < 7 || !FlowHarmony.clear(low, of: Int($0.pitch))
            }
        } else {
            guard !first && !bassDue else { return events }
            let ringing = voices.map { Int($0.hit.pitch) }
            guard
                let pick = music.pick(
                    map: map, lead: lead, held: held, ringing: ringing,
                    bass: voices.first(where: { $0.hit.flowPart == .bass }).map { Int($0.hit.pitch) },
                    position: height, style: style,
                    beat: beat, answering: answering,
                    final: answering && (responses + 1 >= replyLimit || remaining <= 0.40 + 1 / division),
                    registerOffset: answering || style == .answer ? 0 : phrasing.register)
            else { return events }
            part = answering ? .reply : .line
            pitch = pick
        }

        // Let strings overlap until the next change of pedal. The short
        // sixteenth-note texture gets a lighter hand and a shorter pedal.
        let bass = part == .bass
        let toBar = 4 - beat.truncatingRemainder(dividingBy: 4)
        let sustain = style == .cascade ? 0.78 : (style == .sway ? 1.12 : 1.65)
        let gate = planned?.gate ?? (bass ? toBar - 0.12 : (answering ? 0.91 : min(sustain, max(0.42, toBar - 0.10))))
        let accent = bass ? 1.0 : (downbeat ? 0.94 : 0.82)
        let space = answering ? 0.82 * pow(0.76, Double(responses)) : (bridge ? 0.70 : (style == .cascade ? 0.81 : 1))
        let force = planned?.strength ?? energy
        let level = unit(force * min(1, 2.15 * force) * (planned == nil ? accent * space : 0.71))
        // Pressure drives gain. Don't cube the gesture by also driving
        // velocity and force over their full ranges on every subdivision.
        // The hand may only be holding a chord while the partner sings.
        // Do not duck the response as if it were competing with the lead.
        let registerGain = !chord.isEmpty && pitch > lead && planned == nil ? 0.66 : 1.0
        let partner = settings.voice
        let shape = partner.isSynth ? dynamics.accent(beat: beat, bass: bass, answering: answering) : 1
        let gain = unit(settings.mix) * level * (bass ? 0.93 : 1.02) * registerGain * shape
        let pan = max(-0.24, min(0.24, Double(pitch - 58) * 0.009))
        let double = !bass && partner.harmonizes && !answering && style != .cascade && downbeat
            && slot.isMultiple(of: 2 * Int(division)) && density > 0.42 && gap > 0.72 && busy < 0.42
        let harmony = double ? music.companion(to: pitch, lead: lead,
            occupied: held + voices.map { Int($0.hit.pitch) }, below: partner != .rotor) : nil
        let trim = harmony == nil ? gain : 0.86 * gain
        let layers = bass ? partner.bassLayers(gain: trim) : partner.layers(gain: trim, pan: pan)
        let lane = (0..<map.count).min { abs(map.pitch($0) - pitch) < abs(map.pitch($1) - pitch) } ?? 0
        serial += 2
        let hit = Hit(
            id: serial, pitch: Double(pitch), velocity: 0.37 + 0.26 * level,
            pressure: 0.40 + 0.15 * level, slide: bass ? 0.25 : 0.26 + 0.24 * height, x: map.center(lane),
            layers: layers, source: map, input: .chords, flowPart: part, flowMix: settings.mix)
        voices.append(Voice(hit: hit, end: beat + partner.duration(gate, bass: bass)))
        lastOn = time
        if answering { responses += 1 }
        events.append(BeatEvent(beat: 0, kind: .on, hit: hit))
        if let harmony {
            serial += 2
            var inner = hit
            inner.id = serial
            inner.pitch = Double(harmony)
            inner.velocity *= 0.86
            let lane = (0..<map.count).min { abs(map.pitch($0) - harmony) < abs(map.pitch($1) - harmony) } ?? 0
            inner.x = map.center(lane)
            inner.layers = partner.layers(gain: trim * 0.57, pan: -pan + 0.11)
            voices.append(Voice(hit: inner, end: beat + 0.87 * gate))
            events.append(BeatEvent(beat: 0, kind: .on, hit: inner))
        }
        return events
    }

    /// Fill reveals a rhythm from its strongest notes out. Raising the dial
    /// preserves the pulse already under the hand instead of moving every hit.
    private func priority(slot: Int, bar: Int, answering: Bool) -> Double {
        if answering { return (settings.style == .answer ? 0.12 : 0.39) + 0.14 * Double(responses) }
        switch settings.style {
        case .ripple:
            let even = [0.80, 0.27, 0.75, 0.48, 0.36, 0.66, 0.44, 0.87]
            let odd = [0.80, 0.27, 0.45, 0.73, 0.36, 0.47, 0.76, 0.64]
            return (bar.isMultiple(of: 2) ? even : odd)[slot]
        case .sway:
            return [0.72, 0.82, 0.29, 0.45, 0.92, 0.52, 0.38, 0.70, 0.52, 0.62, 0.94, 0.75][slot]
        case .cascade:
            return [
                0.39, 0.55, 0.32, 0.86, 0.40, 0.74, 0.59, 0.90,
                0.29, 0.80, 0.52, 0.78, 0.37, 0.62, 0.49, 0.91,
            ][slot]
        case .answer:
            return [0.73, 0.94, 0.65, 0.78, 0.32, 0.73, 0.48, 0.88][slot]
        }
    }
}

extension FlowEngine {
    /// A pad is one sustained section. Retain voice IDs on shared pitches,
    /// breathe the remaining voices together, and only replace moving tones.
    private mutating func swell(at position: Double, serial: inout Int) -> [BeatEvent] {
        let style = settings.style
        if lifted != nil && !voices.isEmpty { return [] }
        if lifted == nil || music.harmony.isEmpty {
            music.harmonize(map, beat: position, held: settings.latch ? [lead] : held, chord: chord)
        }
        let notes = music.cloud(
            held: held, ringing: voices.map { Int($0.hit.pitch) }, low: settings.bass,
            style: style, fill: settings.fill)
        var events = release { !notes.contains(Int($0.pitch)) }
        let swing = style == .sway ? 0.8 - 0.2 * cos(.pi * position) : 1
        let level = unit(padEnergy * 1.32) * settings.mix * swing / sqrt(Double(max(1, notes.count)))
        for pitch in notes {
            let pan = pitch < 48 ? -0.10 : pitch < 60 ? -0.52 : 0.52
            let layers = settings.voice.layers(gain: level * (pitch < 48 ? 0.84 : 1), pan: pan)
            if let index = voices.firstIndex(where: { Int($0.hit.pitch) == pitch }) {
                var old = voices[index].hit
                old.layers = layers
                old.flowMix = settings.mix
                old.slide = height
                old.pressure = 0.28 + 0.24 * padEnergy
                voices[index].hit = old
                events.append(BeatEvent(beat: 0, kind: .move, hit: old))
            } else {
                serial += 2
                let hit = Hit(
                    id: serial, pitch: Double(pitch), velocity: 0.45, pressure: 0.28 + 0.24 * padEnergy,
                    slide: height, x: primaryX, layers: layers, source: map,
                    input: .chords, flowPart: .bed, flowMix: settings.mix)
                voices.append(Voice(hit: hit, end: .infinity))
                events.append(BeatEvent(beat: 0, kind: .on, hit: hit))
            }
        }
        return events
    }
}
