import Foundation
import Gesture
import Resonator

enum TouchProfile: String, Codable, CaseIterable {
    case tide = "Tide"
    case breath = "Breath"
    case bow = "Bow"
    case glass = "Glass"
    case reed = "Reed"

    var conditioning: (Double, Double, Double) {
        switch self {
        case .tide: return (0.40, 0.45, 0.36)
        case .breath: return (0.97, 0.10, 0.10)
        case .bow: return (0.12, 0.98, 0.12)
        case .glass: return (0.12, 0.18, 0.98)
        case .reed: return (0.11, 0.20, 0.04)
        }
    }
}

struct NeuralSettings: Equatable, Codable {
    var enabled = true
    var profile: TouchProfile = .tide
    var depth = 0.90
    var motion = 0.58
    var coupling = 0.86
    // Optional additions let v1.1 sessions decode with the new defaults.
    var rise: Double?
    var tremolo: Double?
    var fingerDepth: Double?
    private(set) var footprintDepth: Double?
    private(set) var footprintTarget: TouchProfile?
    private(set) var stretchLimit: Double?
    private(set) var bodyAmount: Double?
    private(set) var airAmount: Double?
    private(set) var routing: MotionRoute?
    private(set) var oscillatorSource: MotionSource?
    var lfoSource: MotionSource {
        get { oscillatorSource ?? .hand }
        set { oscillatorSource = newValue == .hand ? nil : newValue }
    }
    private(set) var oscillatorDepth: Double?
    private(set) var oscillatorRate: MotionRate?
    private(set) var coast: Double?
    private(set) var aftertouchCurve: AftertouchCurve? = nil
    private(set) var repeats: PressureRepeats? = nil
    private(set) var muteTremolo: Bool? = nil
    var tremoloBypassed: Bool {
        get { muteTremolo == true }
        set { muteTremolo = newValue ? true : nil }
    }
    var pressureRepeats: PressureRepeats {
        get { repeats ?? PressureRepeats() }
        set { repeats = newValue }
    }
    var aftertouch: AftertouchCurve {
        get { aftertouchCurve ?? AftertouchCurve() }
        set { aftertouchCurve = newValue }
    }
    var lfoRoute: MotionRoute {
        get { routing ?? .flow }
        set { routing = newValue }
    }
    var lfoAmount: Double {
        get { unit(oscillatorDepth ?? 0.78) }
        set { oscillatorDepth = unit(newValue) }
    }
    var lfoRate: MotionRate {
        get { oscillatorRate ?? .follow }
        set { oscillatorRate = newValue }
    }
    var lfoRelease: Double {
        get { min(1.5, max(0.08, coast ?? 0.48)) }
        set { coast = newValue }
    }
    var bodyLevel: Double {
        get { unit(bodyAmount ?? 0.68) }
        set { bodyAmount = unit(newValue) }
    }
    var airLevel: Double {
        get { unit(airAmount ?? 0.57) }
        set { airAmount = unit(newValue) }
    }
    var stretchCents: Double {
        get { min(300, max(0, stretchLimit ?? 200)) }
        set { stretchLimit = newValue }
    }
    var areaMix: Double {
        get { unit(footprintDepth ?? 0.80) }
        set { footprintDepth = unit(newValue) }
    }
    var areaProfile: TouchProfile {
        get {
            let chosen = footprintTarget ?? .breath
            return chosen == profile ? (profile == .breath ? .glass : .breath) : chosen
        }
        set { footprintTarget = newValue }
    }
    var vibratoCents: Double {
        get { min(60, max(0, fingerDepth ?? 0)) }
        set { fingerDepth = newValue }
    }
    var riseSeconds: Double {
        get { min(2.5, max(0.4, rise ?? 1.3)) }
        set { rise = newValue }
    }
    var tremoloAmount: Double {
        get { unit(tremolo ?? 0.94) }
        set { tremolo = newValue }
    }
}

struct ClickLayers: Codable, Equatable {
    var stage: Int
    var body, air: Float
    var harmony: DepthHarmony? = nil
}

/// Keep the actual predictions and modulation with the note for playback.
struct NeuralTone: Codable, Equatable {
    var values: SIMD16<Float>
    var speed, area, deep: Float
    var articulation: Articulation? = nil
    var footprint: ContactFootprint? = nil
    var areaBlend: Float? = nil
    /// Non-nil while the second click pins the note, including unison.
    var stretchCents: Float? = nil
    var click: ClickLayers? = nil
    // Stored with each frame. Older takes keep their original voicing.
    var aftertouch: Float? = nil
    // Preserve the original hand for the display. Two overlapping solo
    // overdubs must never look like fingers that influenced each other.
    var handLink: Float? = nil
    var partials: SIMD8<Float> {
        var result = SIMD8<Float>.zero
        withUnsafeMutableBytes(of: &result) { buf in
            rsMotionSpectrum(color, buf.bindMemory(to: Float.self).baseAddress!)
        }
        return result / max(1, result.max())
    }

    var color: RSColor {
        let v = values
        let lfo = articulation?.lfo
        return RSColor(
            mix: v[15], energy: v[0], focus: v[1], grain: v[2], air: v[3], width: v[4], vibrato: v[5], body: v[6],
            h1: v[7], h2: v[8], h3: v[9], h4: v[10], h5: v[11], h6: v[12], h7: v[13], h8: v[14],
            bloom: articulation?.bloom ?? 0, speed: articulation?.stroke ?? 0,
            tremolo: articulation?.tremolo ?? 0, pulse: articulation?.pulse ?? 0,
            manual: stretchCents == nil ? (articulation?.vibratoMix ?? 0) : 1,
            bodyLayer: click?.body ?? 0, airLayer: click?.air ?? 0,
            motionTone: lfo?.tone ?? 0, motionPan: lfo?.pan ?? 0, motionPulse: lfo?.pulse ?? 0,
            aftertouch: aftertouch ?? 0,
            bowPitch: Float(click?.harmony?.bow ?? 0), windPitch: Float(click?.harmony?.wind ?? 0))
    }

    static func predict(_ features: [Float], depth: Double) -> SIMD16<Float> {
        precondition(features.count == 28)
        var out = SIMD16<Float>(repeating: Float(depth))
        withUnsafeMutableBytes(of: &out) { bytes in
            gestureInfer(features, bytes.bindMemory(to: Float.self).baseAddress!)
        }
        return out
    }
}

/// The pad measures a fitted ellipse, with no distinction between orientations
/// separated by half a turn. Filter the doubled angle weighted by eccentricity
/// so an almost round contact can't flip an elongated one through 180 degrees.
struct ContactResponse {
    private var direction = SIMD2<Double>.zero
    private var size = 0.0
    private var landing: Double?
    private var lastShape: Double?
    private var rollOrigin: SIMD2<Double>?
    private var calibratingUntil = 0.0
    private var lastAxis = -Double.infinity
    private(set) var roll = 0.0
    private(set) var footprint: ContactFootprint?
    private(set) var amount = 0.0

    // A change in the ellipse's heading lets even one stationary fingertip
    // explore the second profile. Either hand can roll in either direction.
    private mutating func followRoll(anisotropy: Double, now: Double, step: Double) {
        let length = hypot(direction.x, direction.y)
        let confidence = min(anisotropy, length)
        var target = 0.0
        if confidence > 0.12 {
            let axis = direction / length
            if now - lastAxis > 0.055 { calibratingUntil = now + 0.040 }
            lastAxis = now
            if now < calibratingUntil || rollOrigin == nil { rollOrigin = axis }
            if let origin = rollOrigin {
                // A 4° dead zone absorbs normal contact jitter. The doubled
                // angle takes the short way across the ±90° sensor seam.
                let cosine = origin.x * axis.x + origin.y * axis.y
                let turn = 0.5 * acos(min(1, max(-1, cosine)))
                let t = unit((turn - 0.07) / 0.43)
                target = 0.58 * t * t * (3 - 2 * t) * unit((confidence - 0.12) / 0.21)
            }
        } else if now - lastAxis < 0.055 {
            return  // bridge short dropouts without chasing a circular ellipse
        } else {
            rollOrigin = nil
        }
        if roll != target { roll += (target - roll) * (1 - exp(-step / 0.032)) }
        if roll < 0.0001 { roll = 0 }
    }

    mutating func follow(_ f: PadFinger, now: Double, step: Double) {
        var product = 195 * unit(f.area)
        if let shape = f.footprint {
            product = shape.major * shape.minor
            let anisotropy = log(shape.major / shape.minor)
            let axis = SIMD2(cos(2 * shape.angle), sin(2 * shape.angle)) * anisotropy
            let k = lastShape == nil ? 1 : 1 - exp(-step / 0.024)
            direction += (axis - direction) * k
            followRoll(anisotropy: anisotropy, now: now, step: step)
            size += (product - size) * k
            let ratio = exp(hypot(direction.x, direction.y))
            footprint = ContactFootprint(
                major: sqrt(size * ratio), minor: sqrt(size / ratio), angle: 0.5 * atan2(direction.y, direction.x))
            lastShape = now
        } else if let lastShape, now - lastShape < 0.055 {
            // Bridge a missing shape report, never a missing finger.
            product = size
        } else {
            footprint = nil
            lastShape = nil
            if rollOrigin != nil || roll > 0 { followRoll(anisotropy: 0, now: now, step: step) }
        }
        // Follow both absolute area and the change since this finger landed.
        // Use the unclipped product so a broad thumb can still articulate.
        if product > 0 {
            let initial = landing ?? product
            let relative = tanh(1.4 * log(product / initial))
            let t = unit((sqrt(product) - 5.5) / 9.0 + 0.19 * relative)
            let target = t * t * (3 - 2 * t)
            amount += (target - amount) * (landing == nil ? 1 : 1 - exp(-step / 0.036))
            landing = initial
        } else {
            amount *= exp(-step / 0.036)
        }
    }
}

/// Causal gesture history. All time constants are in seconds so the same
/// gesture has a similar response at different hardware sample rates.
struct GestureModel {
    private struct Motion {
        var tracker: ArticulationTracker
        var contact = ContactResponse()
        var x, y, z, born, time: Double
        var vx = 0.0, vy = 0.0, speed = 0.0, load = 0.0, travel = 0.0, shake = 0.0
    }
    private var previous = [Int: Motion]()
    func strokeCenter(_ id: Int) -> Double? { previous[id]?.tracker.anchor }
    func stabilizedLoad(_ id: Int) -> Double? { previous[id]?.tracker.stabilizedLoad }
    func measuredHz(_ id: Int) -> Double? { previous[id]?.tracker.measuredHz }
    func rockingNow(_ id: Int) -> Bool { previous[id]?.tracker.rockingNow == true }
    private var lastSpan = 0.0, lastTime = 0.0

    mutating func predict(
        _ contacts: [PadFinger], at now: Double, settings s: NeuralSettings, mode: MotionMode = .vibrato,
        palette: VoicePalette? = nil
    ) -> [Int: NeuralTone] {
        guard !contacts.isEmpty else {
            self = GestureModel()
            return [:]
        }
        var left = 1.0
        var right = 0.0
        var high = 0.0
        var low = 1.0
        var group = 0.0
        var broad = 0.0
        for f in contacts {
            left = min(left, f.x)
            right = max(right, f.x)
            high = max(high, f.y)
            low = min(low, f.y)
            group += f.pressure
            broad = max(broad, unit((f.area - 0.66) / 0.31))
        }
        group /= Double(contacts.count)
        let span = right - left
        let dt = max(0.002, now - lastTime)
        let sameHand = previous.count == contacts.count && contacts.allSatisfy { previous[$0.id] != nil }
        let opening = sameHand ? tanh((span - lastSpan) / dt * s.motion) : 0
        lastSpan = span
        lastTime = now
        let (air, bow, glass) = s.profile.conditioning
        let link = s.coupling
        // Summarize the linked hand features before individual notes are
        // separated for recording. Never feed the display back into the model.
        let reach = min(1, hypot(span, (high - low) * 0.63))
        let linkActivity =
            contacts.count > 1 && link > 0 && s.enabled && s.depth > 0
            ? Float(unit(link) * (0.26 + 0.74 * reach)) : nil
        var next = [Int: Motion]()
        var result = [Int: NeuralTone]()
        for f in contacts {
            let z = f.pressure
            let last = previous[f.id]
            let p =
                last
                ?? Motion(
                    tracker: ArticulationTracker(f, at: now), x: f.x, y: f.y, z: z, born: now, time: now, load: z)
            let step = min(0.15, max(0.002, now - p.time))
            let vx = f.velocityX != 0 ? f.velocityX : (f.x - p.x) / step
            let vy = f.velocityY != 0 ? f.velocityY : (f.y - p.y) / step
            let magnitude = hypot(vx, vy)
            let speed = tanh(max(0, magnitude - 0.012) * 1.85 * s.motion)
            var tracker = p.tracker
            let expression = tracker.update(f, at: now, speed: speed, settings: s, mode: mode)
            let rhythm = Double(expression.tremolo)
            let accent = rhythm * (Double(expression.pulse) - 0.5)
            let frequency = rhythm * unit((Double(expression.hz) - 2) / 10)
            let dx = speed * vx / max(0.001, magnitude)
            let dy = speed * vy / max(0.001, magnitude)
            let rise = tanh((z - p.z) / (step * 11))
            let accel = tanh((speed - p.speed) / (step * 28))
            let load = z + (p.load - z) * exp(-step / 0.125)
            let travel = speed + (p.travel - speed) * exp(-step / 0.09)
            // Reversals accumulate, a long one-way slide doesn't.
            let reverse = max(0, -(p.vx * dx + p.vy * dy))
            let shake = unit(p.shake * exp(-step / 0.19) + 1.45 * sqrt(reverse))
            let age = unit((now - p.born) / 1.1)
            let count = Double(contacts.count - 1) / 9
            var neighbor = 0.0
            for other in contacts where f.id != other.id {
                neighbor = max(neighbor, unit(1 - hypot(f.x - other.x, f.y - other.y) * 2.8))
            }
            let handWeight = z + link * (group - z)
            let features: [Double] = [
                f.x, f.y, z, f.area, f.deepPress, speed, 0.5 + 0.5 * dx, 0.5 + 0.5 * dy, 0.5 + 0.5 * rise,
                0.5 + 0.5 * accel,
                load, travel, shake, age, count * link, span * link, neighbor * link, (high - low) * link,
                0.5 + 0.5 * opening * link, handWeight, broad * link, air, bow, glass,
                Double(expression.bloom), rhythm, 0.5 + accent, frequency,
            ]
            var contact = p.contact
            contact.follow(f, now: now, step: step)
            var input = features.map { Float(unit($0)) }
            if let palette {
                let conditioning = palette.conditioning(pressure: z)
                for i in 0..<3 { input[21 + i] += (conditioning[i] - input[21 + i]) * 0.82 }
            }
            var v = NeuralTone.predict(input, depth: s.enabled ? s.depth : 0)
            let mix = s.enabled && s.depth > 0 ? s.areaMix : 0
            let blend = Float((contact.amount + (1 - contact.amount) * contact.roll) * mix)
            if blend > 0 {
                // Ask the same network how this gesture would sound in the
                // second profile. Blend its timbre on the existing voice.
                // Keep level, pitch modulation and neural depth unchanged.
                let destination = s.areaProfile.conditioning
                input[21] = Float(destination.0)
                input[22] = Float(destination.1)
                input[23] = Float(destination.2)
                let other = NeuralTone.predict(input, depth: s.depth)
                let original = v
                let difference = other - original
                v += difference * blend
                v[0] = original[0]
                v[5] = original[5]
                // Body and air also steer Rise, Morph and the click layers.
                // Roll changes the spectrum without moving the layer gains.
                if contact.roll > 0 {
                    let area = Float(contact.amount * mix)
                    v[3] = original[3] + difference[3] * area
                    v[6] = original[6] + difference[6] * area
                }
            }
            result[f.id] = NeuralTone(
                values: v, speed: Float(speed), area: Float(f.area), deep: Float(f.deepPress),
                articulation: expression, footprint: contact.footprint, areaBlend: blend,
                handLink: linkActivity)
            next[f.id] = Motion(
                tracker: tracker, contact: contact, x: f.x, y: f.y, z: z, born: p.born, time: now, vx: dx, vy: dy,
                speed: speed,
                load: load, travel: travel, shake: shake)
        }
        previous = next
        return result
    }
}
