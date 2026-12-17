import Resonator
import SwiftUI

/// One fixed identity per control bank, including the two places each layer appears.
enum Bank: Equatable {
    case chrome, motion, sound, transport, pressure, effects, mixer, neural, layers
    case layer(Int)

    var legend: Color { .pearl }

    // Light, reflection and shadow. The same spectral signature identifies
    // an instrument at its selector, pan dial, mute lamp and mixer fader.
    private var glass: (Int, Int, Int) {
        switch self {
        case .sound: return (0x80dbff, 0x2ba4f4, 0x123454)
        case .pressure, .layer(1): return (0xffc479, 0xf08a31, 0x613316)
        case .layer(2): return (0xd7b0ff, 0xa06aec, 0x402656)
        case .effects, .mixer: return (0x77f9ce, 0x1cdab1, 0x14423c)
        case .transport: return (0x88d5ff, 0x389ac9, 0x223e53)
        case .layer(0): return (0x62edff, 0x0dceec, 0x0d3d55)
        default: return (0x65f7eb, 0x15c9c2, 0x073745)
        }
    }
    var light: Color { Color(hex: glass.0) }
    var gem: Color { Color(hex: glass.1) }
    var shade: Color { Color(hex: glass.2) }

    fileprivate var channel: Circuit {
        switch self {
        case .chrome, .mixer: return .master
        case .neural: return .expression
        case .layers, .sound: return .voices
        case .motion: return .motion
        case .transport: return .transport
        case .pressure: return .pressure
        case .effects: return .wet
        case .layer(0): return .a
        case .layer(1): return .b
        case .layer: return .c
        }
    }
}

private enum BankKey: EnvironmentKey { static let defaultValue = Bank.chrome }
extension EnvironmentValues {
    var bank: Bank {
        get { self[BankKey.self] }
        set { self[BankKey.self] = newValue }
    }
}

enum Circuit: Int, CaseIterable {
    case a, b, c, master, voices, attack, release, vibrato
    case transport, beat, wet, echo, feedback, drive, reverb, compression
    case motion, speed, lfo, tremolo, finger
    case pressure, raw, level, bloom, body, air, pull
    case expression, hand, blend
}

enum LightSource {
    case bank
    case dial(String)
    case signal(Circuit)

    func circuit(in bank: Bank) -> Circuit {
        switch self {
        case .bank: return bank.channel
        case .signal(let signal): return signal
        case .dial(let label):
            switch label {
            case "Light": return .raw
            case "Sense", "Full": return .level
            case "Bloom": return .bloom
            case "Body": return .body
            case "Air": return .air
            case "Pull": return .pull
            case "Motion": return .speed
            case "Hand link": return .hand
            case "Area blend": return .blend
            case "Depth" where bank == .motion, "Fade": return .lfo
            case "Finger vib": return .finger
            case "Tremolo": return .tremolo
            case "Attack": return .attack
            case "Release": return .release
            case "Vibrato": return .vibrato
            case "Echo": return .echo
            case "Feedback": return .feedback
            case "Reverb": return .reverb
            case "Compress": return .compression
            case "Drive": return .drive
            default: return bank.channel
            }
        }
    }
}

/// The audio callback only publishes meter samples. The main thread joins them
/// with current gestures and the recorded expression in loop playback.
private struct GestureLight {
    let previousTone, previousWave: Int?
    var expression = ExpressionDisplay()
    var toneID, waveID: Int?
    var raw = 0.0, level = 0.0, bloom = 0.0, body = 0.0, air = 0.0, pull = 0.0
    var speed = 0.0, lfo = 0.0, tremolo = 0.0, finger = 0.0, blend = 0.0
    var loudest: NeuralTone?
    var strongest: MotionWave?
    var pressure = -1.0, depth = 0.0
    var touchCount = 0
    var furthestLeft = 1.0, furthestRight = 0.0

    mutating func add(_ hit: Hit) {
        // Older takes can contain neural expression without calibration data.
        // Keyboard events have neither and must never trigger pressure lights.
        guard hit.touch != nil || hit.neural != nil else { return }
        touchCount += 1
        furthestLeft = min(furthestLeft, hit.x)
        furthestRight = max(furthestRight, hit.x)
        raw = max(raw, hit.touch?.input ?? hit.pressure)
        level = max(level, hit.touch?.level ?? hit.pressure)
        guard let tone = hit.neural else { return }
        expression.include(tone, level: hit.touch?.level ?? hit.pressure)
        // Hold the same display source when two fingers are nearly tied.
        // Their actual note modulation always remains independent.
        let weight = hit.pressure + (hit.id == previousTone ? 0.045 : 0)
        if weight > pressure {
            loudest = tone
            toneID = hit.id
            pressure = weight
        }
        body = max(body, Double(tone.click?.body ?? 0))
        air = max(air, Double(tone.click?.air ?? 0))
        pull = max(pull, abs(Double(tone.stretchCents ?? 0)) / 150)
        blend = max(blend, Double(tone.areaBlend ?? 0))
        speed = max(speed, Double(tone.speed))
        guard let detail = tone.articulation else { return }
        speed = max(speed, Double(detail.stroke))
        bloom = max(bloom, Double(detail.bloom))
        tremolo = max(tremolo, Double(detail.tremolo) * (0.45 + 0.55 * Double(detail.pulse)))
        finger = max(finger, Double(detail.vibratoMix ?? 0))
        if let wave = detail.lfo {
            let strength = Double(wave.depth) * (hit.id == previousWave ? 1.12 : 1)
            if strength > depth {
                strongest = wave
                waveID = hit.id
                depth = strength
            }
            lfo = max(lfo, Double(wave.depth) * 0.64 + Double(wave.wave) * 0.36)
        }
    }
}

/// A separate observation target for each signal keeps changes local. A fading
/// echo, for example, never invalidates the pitch menus or the playing surface.
@Observable private final class Lamp {
    var intensity = 0.0
}

@Observable final class ConsoleLights {
    private let lamps = Circuit.allCases.map { _ in Lamp() }
    // Only the narrow rail inside the expression glass observes these points.
    struct Point: Equatable {
        let x, strength, width: Double
        let stage: Int
        init(_ hit: Hit) {
            x = unit(hit.x)
            strength = sqrt(unit(hit.touch?.level ?? hit.velocity))
            width = unit(Double(hit.neural?.area ?? 0.25))
            stage = hit.neural?.click?.stage ?? 0
        }
    }
    private(set) var points = [Point]()
    struct Reading: Equatable {
        let input, level, aftertouch: Double
        init?(_ hit: Hit) {
            guard let touch = hit.touch else { return nil }
            input = touch.input
            level = touch.level
            aftertouch = Double(hit.neural?.aftertouch ?? 0)
        }
    }
    private(set) var contacts = [Reading]()
    private(set) var motion = MotionDisplay()
    private(set) var expression = ExpressionDisplay()
    @ObservationIgnored private var expressionFilter = ExpressionDisplayFilter()
    @ObservationIgnored private var motionFilter = MotionDisplayFilter()
    @ObservationIgnored private var toneID: Int?
    @ObservationIgnored private var waveID: Int?
    @ObservationIgnored private var previousTime: Double?
    @ObservationIgnored private var elapsed = 1.0
    @ObservationIgnored private var pending = [Point]()
    @ObservationIgnored private var lastHitIDs = Set<Int>()
    @ObservationIgnored private var currentIDs = Set<Int>()

    subscript(_ circuit: Circuit) -> Double { lamps[circuit.rawValue].intensity }

    private func send(_ channel: Circuit, _ value: Double, decay: Double = 0) {
        let lamp = lamps[channel.rawValue]
        // Preserve the original 32 ms falloff at any display cadence.
        let tail = decay > 0 ? lamp.intensity * pow(decay, elapsed) : 0
        let target = max(unit(value), tail)
        let light = (target * 96).rounded(.down) / 96
        if lamp.intensity != light { lamp.intensity = light }
    }

    @MainActor func sample(_ s: Studio, at time: Double) {
        elapsed = min(12, max(0, time - (previousTime ?? time - 0.032)) / 0.032)
        previousTime = time
        let meters = rsLights(s.audio.synth.ptr)
        let master = sqrt(max(0, s.peak))
        let a = sqrt(Double(meters.a) * 3.5)
        let b = sqrt(Double(meters.b) * 3.5)
        let c = sqrt(Double(meters.c) * 3.5)
        let voices = max(a, b, c)
        let echo = sqrt(Double(meters.echo) * 16)
        let reverb = sqrt(Double(meters.reverb) * 9)
        let compression = sqrt(Double(meters.compression) * 6)
        send(.master, master)
        send(.a, a)
        send(.b, b)
        send(.c, c)
        send(.voices, voices)
        send(.echo, echo)
        send(.feedback, echo * sqrt(s.scene.feedback))
        send(.reverb, reverb)
        send(.compression, compression)
        send(.drive, voices * sqrt(s.scene.drive))
        send(.wet, max(echo, reverb, compression, voices * s.scene.drive))

        var touch = GestureLight(previousTone: toneID, previousWave: waveID)
        currentIDs.removeAll(keepingCapacity: true)
        pending.removeAll(keepingCapacity: true)
        for hit in s.hits.values {
            pending.append(Point(hit))
            currentIDs.insert(hit.id)
            touch.add(hit)
        }
        for hit in s.loop.sounding.values {
            pending.append(Point(hit))
            currentIDs.insert(hit.id)
            touch.add(hit)
        }
        if pending != points { swap(&points, &pending) }
        let touches = s.hits.values.compactMap(Reading.init)
        if contacts != touches { contacts = touches }
        toneID = touch.toneID
        waveID = touch.waveID
        let display = motionFilter.sample(touch.loudest?.partials, wave: touch.strongest, elapsed: elapsed * 0.032)
        if motion != display { motion = display }
        let dials = expressionFilter.sample(touch.expression, elapsed: elapsed * 0.032)
        if expression != dials { expression = dials }
        send(.attack, currentIDs.isSubset(of: lastHitIDs) ? 0 : 1, decay: 0.85)
        send(.release, lastHitIDs.isSubset(of: currentIDs) ? (currentIDs.isEmpty ? voices : 0) : 1, decay: 0.88)
        swap(&currentIDs, &lastHitIDs)
        send(.vibrato, max(touch.finger, sqrt(s.scene.vibrato) * voices))
        let beat = s.loop.playing ? exp(-7 * s.loop.position.truncatingRemainder(dividingBy: 1)) : 0
        send(.beat, beat)
        send(.transport, max(beat, s.auditioning ? master : 0))

        let body = max(s.clicks.light(1, at: time), touch.body)
        let air = max(s.clicks.light(2, at: time), touch.air)
        send(.raw, touch.raw)
        send(.level, sqrt(touch.level))
        send(.pressure, max(body, air, 0.35 * touch.raw + 0.65 * sqrt(touch.level)))
        send(.body, body)
        send(.air, air)
        send(.pull, touch.pull)
        send(.bloom, touch.bloom)
        send(.lfo, touch.lfo)
        send(.tremolo, touch.tremolo)
        send(.finger, touch.finger)
        send(.speed, touch.speed, decay: 0.76)
        send(.motion, max(touch.lfo, touch.speed, touch.tremolo), decay: 0.71)
        send(.hand, touch.touchCount > 1 ? 0.4 + touch.furthestRight - touch.furthestLeft : 0)
        send(.blend, touch.blend)
        send(.expression, max(touch.speed, touch.blend, sqrt(touch.level), body, air))
    }
}

struct ReactiveLight<Content: View>: View {
    @Environment(ConsoleLights.self) private var lights: ConsoleLights?
    @Environment(\.bank) private var bank
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let source: LightSource
    var meter = false
    @ViewBuilder var content: (Double) -> Content

    var body: some View {
        let intensity = lights?[source.circuit(in: bank)] ?? 0
        content(intensity * (reduceMotion && !meter ? 0.42 : 1))
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
