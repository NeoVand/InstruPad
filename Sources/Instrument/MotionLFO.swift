import Foundation

enum MotionRoute: String, Codable, CaseIterable {
    case flow = "Flow"
    case tone = "Tone"
    case pan = "Pan"
    case pulse = "Pulse"

    var next: Self {
        switch self {
        case .flow: return .tone
        case .tone: return .pan
        case .pan: return .pulse
        case .pulse: return .flow
        }
    }
}

enum MotionRate: String, Codable, CaseIterable {
    case half = "½×"
    case follow = "1×"
    case double = "2×"

    var factor: Double {
        switch self {
        case .half: return 0.5
        case .follow: return 1
        case .double: return 2
        }
    }
}

/// Store the two signed oscillator outputs with the note. Replaying a take
/// then follows its original phase, routing and dynamics, including the tail.
struct MotionWave: Codable, Equatable {
    let route: MotionRoute
    let hz, depth: Float
    let wave, quadrature: Float
    var tone: Float { route == .tone || route == .flow ? wave : 0 }
    var pan: Float { route == .flow ? 0.42 * quadrature : (route == .pan ? wave : 0) }
    var pulse: Float { route == .pulse ? wave : 0 }
}

/// Exact step for two cascaded low-pass filters. The first instant of a
/// motion starts at zero slope and irregular contact intervals don't change
/// the response. The same envelope drives the display on its own clock.
struct MotionEnvelope {
    private var drive: Double
    private(set) var value: Double

    init(_ start: Double = 0) {
        drive = start
        value = start
    }

    mutating func follow(_ target: Double, dt: Double, tau: Double) {
        guard drive != target || value != target else { return }
        let step = dt / tau
        let decay = exp(-step)
        let residual = (drive - target) * decay
        value = target + (value - target) * decay + residual * step
        drive = target + residual
        if max(abs(value - target), abs(residual)) < 0.0001 {
            self = MotionEnvelope(target)
        }
    }
}

/// Detect turns in absolute pad coordinates. Pressure, contact size, sensor
/// velocity and the number of pressure callbacks never count as a stroke.
private struct StrokeAxis {
    var extreme, extremeTime, peakStart: Double
    var direction = 0.0
    var turnTime: Double?
    var turn = 0.0
    var period = 0.0
    var previousHalf = 0.0
    var span = 0.0
    var mark, moved: Double

    init(_ p: Double, _ t: Double) {
        extreme = p
        mark = p
        moved = t
        extremeTime = t
        peakStart = t
    }

    mutating func sample(_ p: Double, _ t: Double, _ minimum: Double, _ maximum: Double) {
        if abs(p - mark) > minimum * 0.11 {
            mark = p
            moved = t
        }
        if direction == 0 {
            guard abs(p - extreme) > minimum * 0.40 else { return }
            direction = p > extreme ? 1 : -1
        }
        let delta = (p - extreme) * direction
        if abs(delta) <= minimum * 0.025 && t - peakStart <= 0.026 {
            // At six samples per cycle the two samples either side of a
            // peak may tie. Date it midway instead of picking a side based
            // on sensor noise or floating point roundoff.
            extremeTime = 0.5 * (peakStart + t)
        } else if delta > 0 {
            extreme = p
            extremeTime = t
            peakStart = t
        } else if delta < -minimum * 0.31 {
            let half = extremeTime - (turnTime ?? extremeTime)
            let width = abs(extreme - turn)
            if (0.030...0.65).contains(half), (minimum...maximum).contains(width) {
                // The first two opposing extrema give us a tempo. Subsequent
                // turns refine it even when the player leans into one side.
                let consistent = period > 0 && (0.48...2.05).contains(2 * half / period)
                let full = consistent ? half + previousHalf : 2 * half
                period = consistent ? 0.46 * period + 0.54 * full : full
                previousHalf = half
                span = width
            } else {
                period = 0
                span = 0
            }
            turnTime = extremeTime
            turn = extreme
            direction = -direction
            extreme = p
            extremeTime = t
            peakStart = t
        }
    }

    func strength(_ t: Double, _ minimum: Double, _ maximum: Double) -> Double {
        guard let turnTime, period > 0, t - turnTime <= 0.69 * period + 0.018,
            t - moved < min(0.135, 0.038 + 0.105 * period), abs(extreme - turn) <= maximum
        else { return 0 }
        return 1 - exp(-(span - 0.65 * minimum) / 0.015)
    }
}

/// One clock per contact. The oscillator runs from elapsed time between
/// reversals. Phase is steered gently toward the hand, never reset at a turn.
struct MotionLFO {
    private var x, y: StrokeAxis
    private var vertical = false
    private var phase = 0.0, outputPhase = 0.0, hz = 0.0
    private var envelope = MotionEnvelope()
    private var last: Double
    private var fadeProgress = 0.0, tailDepth = 0.0
    private(set) var tracking = false
    var measuredHz: Double? { tracking ? hz : nil }

    init(_ f: PadFinger, at time: Double) {
        x = StrokeAxis(f.x, time)
        y = StrokeAxis(0.63 * f.y, time)
        last = time
    }

    mutating func advance(_ f: PadFinger, at time: Double, settings: NeuralSettings) -> MotionWave? {
        let dt = max(0, time - last)
        last = time
        guard settings.enabled, settings.depth > 0, settings.lfoAmount > 0, settings.motion > 0,
            dt <= 0.20
        else {
            self = MotionLFO(f, at: time)
            return nil
        }
        let minimum = 0.0042 * (1.5 - 0.93 * settings.motion)
        x.sample(f.x, time, minimum, 0.078)
        y.sample(0.63 * f.y, time, minimum, 0.23)
        let a = x.strength(time, minimum, 0.078)
        let b = y.strength(time, minimum, 0.23)
        if a > b * 1.35 { vertical = false }
        if b > a * 1.35 { vertical = true }
        let axis = vertical ? y : x
        let intensity = vertical ? b : a
        tracking = intensity > 0
        let ratio = settings.lfoRate.factor
        var step = hz * dt
        if tracking, let turn = axis.turnTime {
            let starting = hz == 0
            let speed = min(12, 1 / axis.period)
            let target = (axis.direction < 0 ? 0.25 : 0.75) + (time - turn) * speed
            if starting {
                hz = speed
                phase = target
                outputPhase = target * ratio
                step = 0
            } else {
                hz += (speed - hz) * (1 - exp(-dt / 0.075))
                let error = target - (phase + step)
                let correction = (error - error.rounded()) * (1 - exp(-dt / 0.095))
                step += max(-0.30 * step, min(0.30 * step, correction))
            }
            let targetDepth = settings.lfoAmount * min(1, intensity * settings.motion * 2.1)
            // Retain the ~97 ms rise to 90% strength. Never credit a long
            // gap before the first detected reversal to the new oscillator.
            envelope.follow(
                targetDepth, dt: starting ? min(dt, 1.0 / 60) : dt, tau: targetDepth > envelope.value ? 0.025 : 0.052)
            tailDepth = envelope.value
            fadeProgress = 0
        } else {
            // Accumulate progress so lengthening a running fade never
            // jumps back to the louder start of its envelope.
            fadeProgress += dt / settings.lfoRelease
            guard hz > 0, fadeProgress < 1 else {
                envelope = MotionEnvelope()
                hz = 0
                return nil
            }
            envelope = MotionEnvelope(tailDepth * (0.5 + 0.5 * cos(.pi * fadeProgress)))
        }
        phase += step
        phase -= floor(phase)
        // Keep fast double-time gestures below 14 Hz even during correction.
        outputPhase += min(14 * dt, step * ratio)
        outputPhase -= floor(outputPhase)
        let angle = 2 * Double.pi * outputPhase
        let depth = envelope.value
        return MotionWave(
            route: settings.lfoRoute, hz: Float(min(14, hz * ratio)), depth: Float(depth),
            wave: Float(depth * sin(angle)), quadrature: Float(depth * cos(angle)))
    }
}

enum MotionSource: String, Codable, CaseIterable {
    case hand = "Hand", hold = "Hold", sync = "Sync"

    var next: Self {
        switch self {
        case .hand: return .hold
        case .hold: return .sync
        case .sync: return .hand
        }
    }

    var hint: String {
        switch self {
        case .hand: return "Each finger sets its own rhythm. Fade controls how long it coasts."
        case .hold: return "Rock one finger to lead all touches. The rhythm carries across lifts until you leave Hold."
        case .sync: return "At 1×, follow each beat of the loop, latched Duet or tempo dial."
        }
    }
}

/// A shared clock belongs to the performance, never to a particular finger ID.
/// Only genuine reversals can teach Hold a new rate. No synthetic contacts,
/// pressure pulses, or repeat attacks are injected into the gesture model.
struct MotionClock {
    private var source = MotionSource.hand
    private var phase = 0.0
    private var baseHz = 0.0
    private var last: Double?
    private var strength = MotionEnvelope()
    private var leader: Int?
    private var learnedAt: Double?
    private var previousRate = 0.0

    mutating func update(
        _ tones: inout [Int: NeuralTone], model: GestureModel, settings s: NeuralSettings,
        transport: FlowTransport, duet: FlowMeter?, at time: Double
    ) {
        guard s.enabled, s.depth > 0 else {
            self = MotionClock()
            return
        }
        let dt = max(0, time - (last ?? time))
        last = time
        let ratio = s.lfoRate.factor
        let capture = s.lfoSource == .hold && source == .hand && time - (learnedAt ?? -.infinity) < 1.5
        if source != s.lfoSource && !capture {
            self = MotionClock()
            last = time
        }
        source = s.lfoSource
        var target: Double?
        if source == .sync {
            baseHz = Double(transport.bpm) / 60
            if let anchor = transport.anchor {
                // Follow tempo edits and changes to a playing loop without
                // jumping to an arbitrary phase on the next sensor report.
                target = (time - anchor) * baseHz * ratio
            } else if let duet, duet.running {
                baseHz = duet.bpm / 60
                target = duet.beat * ratio
            }
        } else {
            var candidate: (id: Int, wave: MotionWave)?
            for (id, tone) in tones {
                guard let wave = tone.articulation?.lfo, model.measuredHz(id) != nil,
                    wave.depth > 0.12 * Float(s.lfoAmount) else { continue }
                if let best = candidate,
                    best.id == leader || (id != leader && (best.wave.depth > wave.depth ||
                        (best.wave.depth == wave.depth && best.id < id))) { continue }
                candidate = (id, wave)
            }
            if let (id, wave) = candidate, let speed = model.measuredHz(id) {
                leader = id
                baseHz = baseHz == 0 || source == .hand ? speed
                    : baseHz + (speed - baseHz) * (1 - exp(-dt / 0.055))
                learnedAt = time
                let angle = atan2(Double(wave.wave), Double(wave.quadrature)) / (2 * .pi)
                target = angle
                if source == .hand {
                    phase = angle
                    previousRate = Double(wave.hz)
                    strength = MotionEnvelope(Double(wave.depth))
                }
            } else if source == .hand {
                // Capture a coasting waveform at its current phase and level,
                // including the release envelope, without treating it as
                // evidence of a new tempo.
                if let leader, let tail = tones[leader]?.articulation?.lfo {
                    phase = atan2(Double(tail.wave), Double(tail.quadrature)) / (2 * .pi)
                    previousRate = Double(tail.hz)
                    strength = MotionEnvelope(Double(tail.depth))
                } else {
                    phase += dt * previousRate
                    phase -= floor(phase)
                    strength = MotionEnvelope()
                    leader = nil
                }
            }
            guard source == .hold else { return }
        }

        let speed = min(14, baseHz * ratio)
        guard speed > 0, s.lfoAmount > 0 else {
            strength = MotionEnvelope()
            for id in tones.keys { tones[id]?.articulation?.lfo = nil }
            return
        }
        let starting = previousRate == 0 || dt > 0.20
        phase += dt * previousRate
        if let target {
            let error = target - phase
            phase += (error - error.rounded()) * (starting ? 1 : 1 - exp(-dt / 0.074))
        }
        phase -= floor(phase)
        previousRate = speed
        if starting { strength = MotionEnvelope() }
        strength.follow(s.lfoAmount, dt: min(dt, 1.0 / 30), tau: 0.032)
        let depth = strength.value
        let angle = 2 * Double.pi * phase
        let wave = MotionWave(
            route: s.lfoRoute, hz: Float(speed), depth: Float(depth),
            wave: Float(depth * sin(angle)), quadrature: Float(depth * cos(angle)))
        for id in tones.keys { tones[id]?.articulation?.lfo = depth > 0 ? wave : nil }
    }
}
