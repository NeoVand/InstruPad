import Foundation

enum ArpSource: String, CaseIterable, Codable {
    case chords = "Chords", keyboard = "Keyboard", touch = "Touch", all = "All"

    var includesPad: Bool { self == .touch || self == .all }
    func accepts(_ input: Routing) -> Bool {
        switch input {
        case .pad: return includesPad
        case .chords: return self != .touch
        case .keys: return self == .keyboard || self == .all
        default: return false
        }
    }

    var hint: String {
        switch self {
        case .chords: return "Hold 1–7 for a run. Play the melody freely on the pad."
        case .keyboard: return "Play a chord or hold several Mac keys. The pad stays free."
        case .touch: return "Press and slide to shape the run. Mac keys play normally."
        case .all: return "Combine fingertips and Mac keys in one pattern."
        }
    }
}

enum ArpRate: String, CaseIterable, Codable {
    case quarter = "1/4", eighth = "1/8", eighthTriplet = "1/8 T", sixteenth = "1/16"
    case sixteenthTriplet = "1/16 T", thirtySecond = "1/32", thirtySecondTriplet = "1/32 T", sixtyFourth = "1/64"

    var stepsPerBeat: Int {
        switch self {
        case .quarter: return 1
        case .eighth: return 2
        case .eighthTriplet: return 3
        case .sixteenth: return 4
        case .sixteenthTriplet: return 6
        case .thirtySecond: return 8
        case .thirtySecondTriplet: return 12
        case .sixtyFourth: return 16
        }
    }
    var triplet: Bool { stepsPerBeat.isMultiple(of: 3) }
}

enum ArpPattern: String, CaseIterable, Codable {
    case up = "Up", down = "Down", bounce = "Up / down", ends = "Repeat ends", random = "Random", played = "As played"
}

enum ArpStyle: String, CaseIterable, Codable {
    case straight = "Straight", converge = "Converge", diverge = "Diverge", pinky = "Pinky", thumb = "Thumb"
}

struct ArpSettings: Equatable, Codable {
    var enabled = false
    var source = ArpSource.chords
    var pattern = ArpPattern.bounce
    var style = ArpStyle.straight
    var rate = ArpRate.eighth
    var octaves = 2
    var hold = false
    var harmonize = true
    var gate = 0.79
    var swing = 0.06
    var spread = 0.24
    var glide = 0.0

    var capturesPad: Bool { enabled && source.includesPad }
    func captures(_ hit: Hit) -> Bool {
        enabled && hit.flowPart == nil && source.accepts(hit.playbackInput)
    }
    var shuffle: Double { rate.triplet ? 0 : unit(swing) / 3 }

    /// An index into the source contacts keeps each note's pressure and pitch expression intact.
    struct Note: Equatable {
        var index: Int
        var pitch: Double
    }

    /// The OP-XY Agent's six patterns and secondary styles. Order, octave
    /// expansion and the outside-in walk are shared by the player and chart.
    func cycle(_ input: [Double], variation: Int = 0) -> [Note] {
        // Visit every real contact before adding any octave copies. A
        // split grip then keeps the upper finger's pitch and expression
        // when the lower finger would transpose onto the same note.
        var seen = Set<Int>()
        var run = [Note]()
        for octave in 0..<max(1, min(4, octaves)) {
            for (index, base) in input.enumerated() {
                let pitch = base + Double(octave * 12)
                guard (0...127).contains(pitch), seen.insert(Int(pitch.rounded())).inserted else { continue }
                run.append(Note(index: index, pitch: pitch))
            }
        }
        guard run.count > 1 else { return run }
        // Wide grips interleave across octaves. Only As played follows
        // the original press order.
        if pattern != .played { run.sort { $0.pitch < $1.pitch } }
        switch pattern {
        case .up, .played: break
        case .down: run.reverse()
        case .bounce: run += run.dropFirst().dropLast().reversed()
        case .ends: run += run.reversed()
        case .random:
            var seed = UInt64(truncatingIfNeeded: variation) &+ 0x66af
            for i in (1..<run.count).reversed() {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                run.swapAt(i, Int(seed >> 32) % (i + 1))
            }
        }
        switch style {
        case .straight: return run
        case .converge, .diverge:
            var order = run.indices.map { i in run[i.isMultiple(of: 2) ? i / 2 : run.count - 1 - i / 2] }
            if style == .diverge { order.reverse() }
            return order
        case .thumb, .pinky:
            let low = style == .thumb
            let root = run.min { low ? $0.pitch < $1.pitch : $0.pitch > $1.pitch }!
            let others = run.filter { $0.pitch != root.pitch }
            if others.isEmpty { return [root] }
            return others.flatMap { low ? [root, $0] : [$0, root] }
        }
    }
}

/// A finger can unload almost completely in the last few sensor frames
/// before lift. Keep a short history for Hold, independent for each finger.
/// Live notes always receive the actual dynamics, even during a fast fade.
private struct ArpLift {
    private struct Sample {
        let time, pressure: Double
        let touch: TouchDynamics
        let tone: NeuralTone?
    }
    private static let window = 0.070
    private var samples = [Sample]()

    mutating func follow(_ hit: Hit, touch: TouchDynamics, at time: Double) {
        // Only keep candidates for the recent maximum. Bound the count
        // too, in case several pressure updates arrive at one timestamp.
        while let last = samples.last, last.touch.level <= touch.level { samples.removeLast() }
        while let first = samples.first, samples.count >= 24 || time - first.time > Self.window {
            samples.removeFirst()
        }
        samples.append(Sample(time: time, pressure: hit.pressure, touch: touch, tone: hit.neural))
    }

    func restorePressure(on hit: inout Hit, at time: Double) {
        guard let end = hit.touch,
              let high = samples.first(where: { (0...Self.window).contains(time - $0.time) }),
              high.touch.input - end.input >= 0.18, end.level < high.touch.level * 0.4 else { return }
        hit.pressure = high.pressure
        hit.touch = high.touch
        hit.neural = high.tone
    }
}

private extension Hit {
    /// Keep the earned bloom and aftertouch. A frozen motion snapshot or
    /// physical click would replay the same bend or accent on every step.
    mutating func releaseArpGesture() {
        strikes = nil
        phrase?.repeated = false
        phrase?.link = 0
        neural?.handLink = nil
        neural?.click = nil
        neural?.stretchCents = nil
        neural?.deep = 0
        neural?.speed = 0
        if let art = neural?.articulation {
            neural?.articulation = Articulation(bloom: art.bloom, stroke: 0, tremolo: 0, pulse: 0.5, hz: 0)
        }
    }
}

/// The arpeggiator uses the gesture queue's monotonic clock. Its output is
/// ordinary note events, so MPE, overdubs and offline bounces hear the same
/// performance. The audio callback does no scheduling or pattern building.
struct Arpeggiator {
    private(set) var settings = ArpSettings()
    private var bpm = Double(FlowTransport().bpm)
    private var clockAnchor: Double?
    private var inputs: [Hit] = []
    private var pressed = Set<Int>()
    private var lifts = [Int: ArpLift]()
    private var layers: [Layer] = []
    private var anchor = 0.0
    private var lastAttack = -Double.infinity
    private var upcoming = 0
    private var step = 0
    private var gateEnd: Double?
    private var slideEnd = 0.0, slideStart = 0.0, slideFrom = 0.0
    private var nextSlide: Double?
    private var targetPitch = 0.0
    private var origin: Int?
    private var previousPitch: Double?
    private var side = 0.0
    private(set) var sounding: Hit?
    private(set) var score = [Double]()
    var running: Bool { !inputs.isEmpty }
    var handsOff: Bool { pressed.isEmpty }
    var playhead: Int? { running ? max(0, step - 1) : nil }
    private var interval: Double { 60 / (bpm * Double(settings.rate.stepsPerBeat)) }
    private func time(_ index: Int) -> Double {
        anchor + (Double(index) + (index.isMultiple(of: 2) ? 0 : settings.shuffle)) * interval
    }
    /// Swing can delay an odd step into the current interval. Check that
    /// step once, even if many bars elapsed between callbacks.
    private func gridIndex(atOrAfter stamp: Double) -> Int {
        let index = max(0, Int(floor((stamp - anchor) / interval)))
        return time(index) < stamp ? index + 1 : index
    }
    var deadline: Double? {
        guard running else { return nil }
        return min(time(upcoming), gateEnd ?? .infinity, nextSlide ?? .infinity)
    }

    /// Release tails belong to the engine. Only one arp gate is ever open.
    private mutating func closeGate() -> [BeatEvent] {
        gateEnd = nil
        nextSlide = nil
        origin = nil
        guard let hit = sounding else { return [] }
        sounding = nil
        return [BeatEvent(beat: 0, kind: .off, hit: hit)]
    }

    mutating func stop() -> [BeatEvent] {
        inputs.removeAll()
        pressed.removeAll()
        lifts.removeAll()
        lastAttack = -.infinity
        previousPitch = nil
        score.removeAll()
        step = 0
        return closeGate()
    }

    private mutating func holdTouches(_ live: [Hit], ids: Set<Int>, at stamp: Double) -> BeatEvent? {
        for hit in live where hit.playbackInput == .pad {
            if let touch = hit.touch { lifts[hit.id, default: ArpLift()].follow(hit, touch: touch, at: stamp) }
        }
        guard !pressed.isSubset(of: ids) else { return nil }
        for i in inputs.indices {
            let id = inputs[i].id
            guard pressed.contains(id), !ids.contains(id), inputs[i].playbackInput == .pad else { continue }
            lifts.removeValue(forKey: id)?.restorePressure(on: &inputs[i], at: stamp)
            inputs[i].releaseArpGesture()
        }
        // Let an open gate release its bend or click in place. Only future
        // steps use the recovered pressure, so lift can't cause a level jump.
        guard let origin, pressed.contains(origin), !ids.contains(origin), var active = sounding,
              let tone = active.neural else { return nil }
        let art = tone.articulation
        guard tone.click != nil || tone.stretchCents != nil || art?.lfo != nil
                || (art?.vibratoCents ?? 0) != 0 || (art?.vibratoMix ?? 0) > 0
                || (art?.tremolo ?? 0) > 0 || (art?.stroke ?? 0) > 0 else { return nil }
        active.releaseArpGesture()
        sounding = active
        return BeatEvent(beat: 0, kind: .move, hit: active)
    }

    /// Hold remembers the full grip through a staggered release. A new grip
    /// after lifting every finger replaces it without resetting the clock.
    mutating func update(
        _ next: ArpSettings, transport clock: FlowTransport, exactBPM: Double? = nil,
        sources: [Hit], layers parts: [Layer], blend: LayerBlend? = nil, at stamp: Double, serial: inout Int
    ) -> [BeatEvent] {
        var events = [BeatEvent]()
        if settings.source != next.source || !next.enabled { events += stop() }
        // A latched Duet retains the fractional tempo it learned from
        // attacks. Rounding it here would drift across a long held grip.
        let tempo = exactBPM.flatMap { $0.isFinite && $0 >= 1 ? $0 : nil } ?? Double(max(1, clock.bpm))
        let speedChanged = bpm != tempo
        let timeChanged = speedChanged || clockAnchor != clock.anchor
            || next.rate != settings.rate || next.shuffle != settings.shuffle
        let oldInterval = interval
        let oldNext = time(upcoming)
        settings = next
        bpm = tempo
        clockAnchor = clock.anchor
        guard next.enabled else { return events }
        let live = sources.filter(next.captures)
        let ids = Set(live.map(\.id))
        let wasRunning = running
        if next.hold && next.capturesPad {
            if let release = holdTouches(live, ids: ids, at: stamp) { events.append(release) }
        } else if !lifts.isEmpty {
            lifts.removeAll(keepingCapacity: true)
        }
        if next.hold && !pressed.isEmpty && ids.isSubset(of: pressed) {
            for hit in live {
                if let i = inputs.firstIndex(where: { $0.id == hit.id }) { inputs[i] = hit }
            }
        } else if !next.hold || !live.isEmpty {
            // The pad and Mac keyboard allocate IDs independently. Keep
            // their combined press order, sorting only simultaneous arrivals.
            inputs = inputs.compactMap { old in
                pressed.contains(old.id) ? live.first { $0.id == old.id } : nil
            }
            inputs += live.filter { !pressed.contains($0.id) }.sorted { $0.id < $1.id }
        }
        pressed = ids
        if !running { return events + stop() }

        if !wasRunning {
            // Start directly beneath the hand, then join the loop's grid.
            anchor = clock.anchor ?? stamp
            upcoming = 0
        } else if timeChanged {
            if let loop = clock.anchor {
                anchor = loop
                // Joining a latch or changing tempo can move a future
                // step into the past. Keep small MIDI phase corrections
                // and deadlines already due on the original clock.
                let moved = time(upcoming)
                let overtaken = (speedChanged || exactBPM != nil) && oldNext - stamp > 1e-6 && moved <= stamp
                if abs(moved - oldNext) > 0.45 * interval || overtaken {
                    upcoming = gridIndex(atOrAfter: max(stamp + 0.002, lastAttack + 0.34 * interval))
                }
            } else {
                let remaining = max(0, (oldNext - stamp) / oldInterval)
                anchor += stamp + remaining * interval - time(upcoming)
            }
            if speedChanged && oldNext > stamp {
                // Keep the open gate and any glide at the same musical
                // phase while the tempo pivots around this instant.
                let ratio = interval / oldInterval
                if let end = gateEnd, end > stamp { gateEnd = stamp + (end - stamp) * ratio }
                if let move = nextSlide, slideEnd > stamp {
                    slideStart = stamp + (slideStart - stamp) * ratio
                    slideEnd = stamp + (slideEnd - stamp) * ratio
                    nextSlide = min(move, slideEnd)
                }
            }
        }
        // Hold keeps each finger's depth. Follow the scene's mix even
        // between gates and before the next contact frame.
        if next.capturesPad {
            for i in inputs.indices where inputs[i].blend != blend && inputs[i].playbackInput == .pad {
                inputs[i].blend = blend
            }
        }
        let changedLayers = parts != layers
        if changedLayers { layers = parts }
        if var active = sounding, changedLayers || (active.playbackInput == .pad && active.blend != blend) {
            events.append(active.remix(pannedParts(), blend: blend))
            sounding = active
        }
        if var hit = sounding, let contact = live.first(where: { $0.id == origin }), contact.touch != nil {
            // Keep the current step's pitch anchor while pressure, vibrato,
            // click layers and aftertouch continue at the full touch rate.
            hit.pressure = contact.pressure
            hit.touch = contact.touch
            hit.neural = contact.neural
            hit.slide = contact.slide
            hit.x = contact.x
            hit.upperRow = contact.upperRow
            sounding = hit
            events.append(BeatEvent(beat: 0, kind: .move, hit: hit))
        }
        return events + advance(at: stamp, serial: &serial)
    }

    private func pannedParts() -> [Layer] {
        var parts = layers
        for i in parts.indices { parts[i].pan += side * (1 - abs(parts[i].pan)) }
        return parts
    }

    /// A single touch draws the same voicings as the chord row, rooted
    /// under the finger. A second finger takes control of the pitch set.
    private func notes() -> [ArpSettings.Note] {
        var pitches = inputs.map(\.pitch)
        if settings.harmonize, inputs.count == 1, let first = inputs.first,
            first.playbackInput == .pad, let map = first.source
        {
            let start = Int(first.pitch.rounded())
            let degree = ((start - map.root) % 12 + 12) % 12
            let steps = map.scale.steps
            if let index = steps.firstIndex(of: degree) {
                let voicing = map.scale.harmony(index % 7)
                for tone in voicing.dropFirst().prefix(2) {
                    let interval = (tone - voicing[0] + 12) % 12
                    pitches.append(Double(start + interval))
                }
            } else {
                // Free bends can land outside the scale. Keep the played
                // pitch, with two nearby in-key companions.
                let options = (2...11).filter { steps.contains((degree + $0) % 12) }
                for target in [4, 7] {
                    if let interval = options.min(by: { abs($0 - target) < abs($1 - target) }) {
                        pitches.append(Double(start + interval))
                    }
                }
            }
        }
        var run = settings.cycle(pitches)
        if settings.pattern == .random && !run.isEmpty && step >= run.count {
            run = settings.cycle(pitches, variation: step / run.count)
        }
        return run
    }

    mutating func advance(at stamp: Double, serial: inout Int) -> [BeatEvent] {
        guard running else { return [] }
        var events = [BeatEvent]()
        if let gateEnd, stamp >= gateEnd { events += closeGate() }
        if stamp >= time(upcoming) {
            events += closeGate()
            let run = notes()
            guard !run.isEmpty else { return events + stop() }
            score = run.map(\.pitch)
            // Play once after a late callback and leave room for the attack.
            lastAttack = stamp
            upcoming = gridIndex(atOrAfter: stamp + 0.34 * interval)
            let index = step % run.count
            let selected = run[index]
            var hit = inputs[min(selected.index, inputs.count - 1)]
            origin = hit.id
            serial += 2
            hit.id = serial
            hit.arpeggiated = true
            // The clock supplies these attacks and gates, not the sweep
            // that selected a pitch. Don't print its damper or attenuation.
            hit.ring = nil
            hit.stringGain = nil
            hit.strikes = nil
            hit.phrase?.repeated = false
            // The contact's strike is fixed at landing, but each new
            // step is a fresh attack at the current calibrated pressure.
            if let touch = hit.touch { hit.velocity = touch.velocity }
            side = (step.isMultiple(of: 2) ? -1 : 1) * unit(settings.spread)
            hit.layers = pannedParts()
            let input = hit.playbackInput
            for i in hit.layers.indices where !hit.layers[i].route.allows(input) { hit.layers[i].enabled = false }
            let span = time(upcoming) - stamp
            let length = max(0.008, span * max(0.08, unit(settings.gate)))
            gateEnd = stamp + length
            targetPitch = selected.pitch
            hit.pitch = targetPitch
            // A portamento is made of recorded pitch moves, not chromatic
            // re-strikes. A fresh grip resets the glide's starting pitch.
            let duration = min(length * 0.86, span * unit(settings.glide))
            if let from = previousPitch, duration > 0.009, abs(targetPitch - from) > 0.01 {
                slideFrom = from
                slideStart = stamp
                slideEnd = stamp + duration
                nextSlide = min(slideEnd, stamp + 0.005)
                hit.pitch = from
            }
            previousPitch = targetPitch
            sounding = hit
            step += 1
            events.append(BeatEvent(beat: 0, kind: .on, hit: hit))
        } else if let move = nextSlide, stamp >= move, var hit = sounding {
            let t = unit((stamp - slideStart) / (slideEnd - slideStart))
            hit.pitch = slideFrom + (targetPitch - slideFrom) * (t * t * (3 - 2 * t))
            nextSlide = stamp < slideEnd ? min(slideEnd, stamp + 0.005) : nil
            sounding = hit
            events.append(BeatEvent(beat: 0, kind: .move, hit: hit))
        }
        return events
    }
}
