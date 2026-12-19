import Foundation

private func ease(_ x: Double) -> Double {
    let u = unit(x)
    return u * u * (3 - 2 * u)
}

/// One control frame, kept with a recorded note. A missing frame is a v1.1
/// performance and retains the earlier synth response.
struct Articulation: Codable, Equatable {
    var bloom: Float
    var stroke: Float
    var tremolo: Float
    var pulse: Float
    var hz: Float
    var vibratoCents: Float? = nil
    var vibratoMix: Float? = nil
    var lfo: MotionWave? = nil
}

enum MotionMode { case vibrato, continuous, tremolo }

/// Direct position tracking for optional finger vibrato and pressure pulses.
/// The separate motion oscillator can coast while these return to neutral.
private struct Alternation {
    private var direction = 0
    private var pivot: Double, extremum: Double, extremeTime: Double
    private var lastTurn: Double?
    private var travelAtTurn = 0.0
    private var lastMovement: Double, mark: Double
    private var low = 0.0, high = 0.0, halfPeriod = 0.0
    private var confidence = 0.0
    private(set) var strength = 0.0, pulse = 0.5
    var hz: Double { halfPeriod > 0 ? 0.5 / halfPeriod : 0 }
    var center: Double { (high + low) * 0.5 }
    var width: Double { high - low }

    func turning(at now: Double, minimum: Double, limit: Double) -> Bool {
        guard let lastTurn else { return false }
        return now - lastTurn < 0.195 && now - lastMovement < 0.05
            && (minimum...limit).contains(travelAtTurn) && abs(extremum - pivot) < limit
    }

    init(_ value: Double, at time: Double) {
        pivot = value
        extremum = value
        mark = value
        extremeTime = time
        lastMovement = time
    }

    mutating func track(_ value: Double, at time: Double, minimum: Double) {
        if abs(value - mark) > minimum * 0.12 {
            lastMovement = time
            mark = value
        }
        if direction == 0 {
            if abs(value - pivot) >= minimum * 0.38 {
                direction = value > pivot ? 1 : -1
                extremum = value
                extremeTime = time
            }
            return
        }
        let delta = (value - extremum) * Double(direction)
        if delta > 0 {
            extremum = value
            extremeTime = time
        } else if -delta > minimum * 0.32 {
            let distance = abs(extremum - pivot)
            travelAtTurn = distance
            if let lastTurn, distance >= minimum, (0.029...0.225).contains(extremeTime - lastTurn) {
                let interval = extremeTime - lastTurn
                let consistent = halfPeriod == 0 || (0.44...2.2).contains(interval / halfPeriod)
                if consistent {
                    low = min(pivot, extremum)
                    high = max(pivot, extremum)
                    halfPeriod = halfPeriod == 0 ? interval : 0.53 * interval + 0.47 * halfPeriod
                    confidence = min(1, confidence + 0.67)
                } else {
                    confidence = 0
                    halfPeriod = 0
                }
            } else {
                confidence = 0
                halfPeriod = 0
            }
            lastTurn = extremeTime
            pivot = extremum
            direction = -direction
            extremum = value
            extremeTime = time
        }
        guard confidence > 0, let lastTurn else {
            strength = 0
            return
        }
        // Fade out promptly when the hand stops, including at a trough.
        let idle = ease((time - lastMovement - 0.032) / 0.073)
        let late = ease((time - lastTurn - 1.24 * halfPeriod) / max(0.045, halfPeriod))
        let excursion = ease((width / minimum - 0.75) / 1.45)
        strength = confidence * (0.42 + 0.58 * excursion) * (1 - max(idle, late))
        let fraction = unit((value - low) / max(0.0001, width))
        pulse = 0.65 * fraction + 0.35 * ease(fraction)
        if idle >= 1 || late >= 1 {
            self = Alternation(value, at: time)
        }
    }
}

/// State belongs to a physical contact, so changing pitch never resets
/// earned pressure or the rhythm, and reusing a lifted ID always starts fresh.
struct ArticulationTracker {
    private var x, y, force: Alternation
    private var oscillator: MotionLFO
    var measuredHz: Double? { oscillator.measuredHz }
    private var channel = 0
    private var floor: Double
    private var stored = 0.0, effort = 0.0, stroke = 0.0
    private var last: Double
    private var lastPressure = 0.0
    private(set) var anchor: Double?
    private(set) var stabilizedLoad: Double?
    private(set) var rockingNow = false
    private var meanLoad: Double
    private var guardMix = 0.0, manual = 0.0
    private var vertical = false

    init(_ f: PadFinger, at now: Double) {
        x = Alternation(f.x, at: now)
        y = Alternation(f.y, at: now)
        force = Alternation(f.pressure, at: now)
        oscillator = MotionLFO(f, at: now)
        floor = f.pressure
        meanLoad = f.load
        last = now
    }

    mutating func update(
        _ f: PadFinger, at now: Double, speed: Double, settings: NeuralSettings, mode: MotionMode = .vibrato
    ) -> Articulation {
        let dt = max(0, now - last)
        last = now
        // A low-travel trackpad can still express a small deliberate increase
        // above the lightest contact. The absolute path also works on a firm landing.
        floor = min(floor, f.pressure)
        let absolute = ease((f.pressure - 0.43) / 0.46)
        let lean = 0.96 * ease((f.pressure - floor - 0.025) / 0.29)
        let pressure = max(absolute, lean, sqrt(unit(f.deepPress)))
        // The peak follower bridges the gaps in a pressure tremolo. A rapid
        // jab alone cannot charge a full crescendo. Easing off lets it close.
        // A stationary pad can pause callbacks indefinitely. Only credit a
        // long silent interval to the pressure that preceded it.
        let interval = dt > 0.08 ? 1.0 / 60 : dt
        if dt > interval { integrate(lastPressure, dt: dt - interval, rise: settings.riseSeconds) }
        integrate(pressure, dt: interval, rise: settings.riseSeconds)
        lastPressure = pressure
        // Tangential motion has a separate, fast transient response.
        stroke = speed + (stroke - speed) * exp(-dt / (speed > stroke ? 0.012 : 0.055))
        let threshold = 1.55 - 0.95 * settings.motion
        let minimum = 0.0035 * threshold
        x.track(f.x, at: now, minimum: mode == .tremolo ? 0.006 * threshold : minimum)
        y.track(f.y, at: now, minimum: mode == .tremolo ? 0.009 * threshold : minimum / 0.63)
        force.track(f.pressure, at: now, minimum: 0.055)
        meanLoad += (f.load - meanLoad) * (1 - exp(-dt / 0.105))
        if mode != .tremolo {
            return rock(f, at: now, dt: dt, minimum: minimum, settings: settings, mode: mode)
        }
        // Pitch lock (B) and performances with the original articulation.
        oscillator = MotionLFO(f, at: now)
        stabilizedLoad = nil
        rockingNow = false
        guardMix = 0
        manual = 0
        let axes = [x, y, force]
        let candidate = axes.indices.max { axes[$0].strength < axes[$1].strength } ?? 0
        // A diagonal stroke should not keep switching phase between axes.
        if axes[channel].strength < 0.72 * axes[candidate].strength { channel = candidate }
        let master = axes[channel]
        let spatial = channel != 2
        let amount = master.strength * settings.tremoloAmount * (spatial ? min(1, settings.motion * 4) : 1)
        anchor = amount > 0.22 && x.strength > 0.25 && x.width < 0.086 && abs(f.x - x.center) < 0.052 ? x.center : nil
        return Articulation(
            bloom: Float(ease(stored)), stroke: Float(stroke), tremolo: Float(amount),
            pulse: Float(master.pulse), hz: amount > 0.05 ? Float(master.hz) : 0)
    }

    private mutating func rock(
        _ f: PadFinger, at now: Double, dt: Double, minimum: Double, settings: NeuralSettings, mode: MotionMode
    ) -> Articulation {
        let wave = oscillator.advance(f, at: now, settings: settings)
        // Compare travel in pad widths. Keep the dominant axis on diagonals
        // so alternating X/Y measurements can't reverse pitch mid-cycle.
        let lateral = x.width * x.strength
        let upright = 0.63 * y.width * y.strength
        if lateral > 1.4 * upright { vertical = false }
        if upright > 1.4 * lateral { vertical = true }
        let axis = vertical ? y : x
        let excursion = vertical ? 0.63 * (f.y - y.center) : f.x - x.center
        let span = axis.width * (vertical ? 0.63 : 1)
        let compact = (1 - ease((span - 0.055) / 0.027)) * (1 - ease((abs(excursion) - 0.032) / 0.016))
        let rocking = min(1, axis.strength * 1.4) * compact
        anchor =
            mode == .vibrato && x.strength > 0.15 && x.width < 0.078
                && abs(f.x - x.center) < max(0.023, x.width * 0.73) ? x.center : nil

        // Rolling off the pad of a fingertip shrinks its contact area. Catch
        // that confound on the first turn, before a full period is available.
        // A slow change of actual weight still comes through while rocking.
        let turning =
            x.turning(at: now, minimum: minimum, limit: 0.08)
            || y.turning(at: now, minimum: minimum / 0.63, limit: 0.127)
        let protection = turning || oscillator.tracking ? 1 : rocking
        rockingNow = protection > 0.15
        guardMix += (protection - guardMix) * (1 - exp(-dt / (protection > guardMix ? 0.009 : 0.048)))
        stabilizedLoad = guardMix > 0.001 ? f.load + (meanLoad - f.load) * guardMix : nil
        if protection > 0.15 { force = Alternation(f.pressure, at: now) }
        let tremolo = force.strength * settings.tremoloAmount * (1 - guardMix)

        // Guided and Snap keep a scale centre. Free pitch already includes
        // horizontal travel. A manual bend replaces the patch LFO smoothly.
        let target = mode == .vibrato && settings.vibratoCents > 0 ? rocking * min(1, settings.motion * 4) : 0
        manual += (target - manual) * (1 - exp(-dt / 0.013))
        if manual < 0.001 || mode != .vibrato { manual = 0 }
        let bend = span > 0 ? settings.vibratoCents * manual * tanh(excursion / 0.021) : 0
        let rate = manual > 0.05 ? axis.hz : tremolo > 0.05 ? force.hz : 0
        return Articulation(
            bloom: Float(ease(stored)), stroke: Float(stroke), tremolo: Float(tremolo),
            pulse: Float(force.pulse), hz: Float(rate), vibratoCents: Float(bend), vibratoMix: Float(manual),
            lfo: wave)
    }

    private mutating func integrate(_ pressure: Double, dt: Double, rise: Double) {
        effort = max(pressure, effort * exp(-dt / 0.36))
        if effort > stored {
            stored = min(effort, stored + dt * (0.4 + 0.6 * effort) / rise)
        } else {
            stored = effort + (stored - effort) * exp(-dt / 0.18)
        }
    }
}
