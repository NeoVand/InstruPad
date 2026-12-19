import Foundation
import Resonator

let pitchNames = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"]
func noteName(_ n: Int) -> String { pitchNames[(n % 12 + 12) % 12] + String(n / 12 - 1) }
func unit(_ n: Double) -> Double { min(1, max(0, n)) }

enum Scale: String, CaseIterable, Codable {
    case majorPent = "Major pentatonic"
    case minorPent = "Minor pentatonic"
    case major = "Major"
    case minor = "Natural minor"
    case blues = "Blues"
    case dorian = "Dorian"
    case lydian = "Lydian"
    case mixolydian = "Mixolydian"
    case harmonic = "Harmonic minor"
    case hirajoshi = "Hirajoshi"
    case whole = "Whole tone"
    case chromatic = "Chromatic"

    var steps: [Int] {
        switch self {
        case .majorPent: return [0, 2, 4, 7, 9]
        case .minorPent: return [0, 3, 5, 7, 10]
        case .major: return [0, 2, 4, 5, 7, 9, 11]
        case .minor: return [0, 2, 3, 5, 7, 8, 10]
        case .blues: return [0, 3, 5, 6, 7, 10]
        case .dorian: return [0, 2, 3, 5, 7, 9, 10]
        case .lydian: return [0, 2, 4, 6, 7, 9, 11]
        case .mixolydian: return [0, 2, 4, 5, 7, 9, 10]
        case .harmonic: return [0, 2, 3, 5, 7, 8, 11]
        case .hirajoshi: return [0, 2, 3, 7, 8]
        case .whole: return [0, 2, 4, 6, 8, 10]
        case .chromatic: return Array(0...11)
        }
    }
    var parent: Scale {
        if steps.count == 7 { return self }
        return [.blues, .minorPent, .hirajoshi].contains(self) ? .minor : .major
    }
}

enum PitchMode: String, CaseIterable, Codable {
    case guided = "Guided"
    case glide = "Glide"
    case snap = "Snap"
    case free = "Free"
    case strum = "Strum"

    /// Snap and Strum start a complete new note on every settled crossing.
    /// Guided can keep a bow singing underneath a separate plucked layer.
    var restrikes: Bool { self == .snap || self == .strum }
    var stepped: Bool { self == .guided || restrikes }
}

struct Keymap: Equatable, Codable {
    static let keys = Array("ASDFGHJKL;'").map(String.init)
    var root = 2
    var octave = 0
    var scale = Scale.majorPent
    var mode = PitchMode.guided
    /// Switching from Guided to Strum changes the next crossing without
    /// dropping a held chord or resetting the accompaniment clock.
    func changesOnlyStroke(from old: Self) -> Bool {
        mode != old.mode && mode.stepped && old.mode.stepped &&
            scale == old.scale && root == old.root && octave == old.octave
    }

    var count: Int { Self.keys.count }
    var start: Int { 48 + root + 12 * octave }

    func pitch(_ index: Int, in selected: Scale? = nil) -> Int {
        let steps = (selected ?? scale).steps
        return start + 12 * (index / steps.count) + steps[index % steps.count]
    }

    func index(_ x: Double) -> Int { min(count - 1, Int(unit(x) * Double(count))) }
    func center(_ i: Int) -> Double { (Double(i) + 0.5) / Double(count) }

    /// Land perfectly in tune, then allow subtle vibrato near the starting
    /// point. Gradually forget the landing offset as the finger crosses a lane.
    func bend(_ x: Double, from origin: Double, free: Bool = false) -> Double {
        let lane = Double(count)
        let first = index(origin)
        if mode.stepped && !free { return Double(pitch(index(x))) }
        let distance = (x - origin) * lane
        let offset = (origin - center(first)) * lane * max(0, 1 - abs(distance))
        let p = unit(x) * lane - 0.5 - offset
        let i = min(count - 1, max(0, Int(floor(p))))
        let frac = p - Double(i)
        let curved = mode == .free || free || frac < 0 ? frac : frac - 0.108 * sin(frac * 2 * .pi)
        return Double(pitch(i)) + curved * Double(pitch(i + 1) - pitch(i))
    }
}

enum Routing: String, CaseIterable, Codable {
    case both = "All inputs"
    case melody = "Melody"
    case pad = "Surface only"
    case keys = "Keyboard only"
    case chords = "Chords only"
    func allows(_ input: Routing) -> Bool {
        self == .both || input == self || (self == .melody && input != .chords) || (self == .keys && input == .chords)
    }
}

struct Layer: Equatable, Codable {
    static let struck = [2, 3, 5, 10, 17, 18, SynthEngine.electric.rawValue]
    var patch: Int
    var gain: Double
    var octave: Int
    var pan: Double
    var enabled: Bool
    var route: Routing
    var design: SynthDesign? = nil

    init(_ patch: Int, _ gain: Double, _ octave: Int = 0, pan: Double = 0, route: Routing = .both, on: Bool = true) {
        self.patch = patch
        self.gain = gain
        self.octave = octave
        self.pan = pan
        self.route = route
        enabled = on
    }
    var name: String {
        if let design { return design.name }
        return Scene.patches[patch]
    }
}

struct Scene: Equatable, Codable {
    static let chordTrim = 0.55
    static let patches = InstrumentNames([
        "Halo", "Prism", "Velvet", "Koto", "Drift", "Marimba", "Pulse",
        "Nova", "Low Tide", "Ember", "Celeste", "Bloom",
        "Tenor Sax", "Solo Violin", "Cellos", "Flute", "Undertow", "Upright", "Silk",
    ])
    var name: String
    var layers: [Layer]
    var tone = 0.56, attack = 0.20, release = 0.42, vibrato = 0.20
    var reverb = 0.29, delay = 0.18, feedback = 0.37, compression = 0.33, drive = 0.09
    var delayBeats = 0.75
    // Factory sounds leave the player's neural profile untouched.
    var palette: VoicePalette? = nil
    private(set) var blend: LayerBlend? = nil
    var layerMode: LayerBlend {
        get { blend ?? .stack }
        set { blend = newValue == .stack ? nil : newValue }
    }

    static func delaySeconds(beats: Double, bpm: Double) -> Double {
        min(1.5, max(0.03, beats * 60 / bpm))
    }

    func parameters(bpm: Int, volume: Double) -> RSControls {
        parameters(exactBPM: Double(bpm), volume: volume)
    }

    func parameters(exactBPM bpm: Double, volume: Double) -> RSControls {
        RSControls(
            master: Float(volume), tone: Float(tone), attack: Float(attack),
            release: Float(release), vibrato: Float(vibrato), reverb: Float(reverb),
            delay: Float(delay), feedback: Float(feedback), compression: Float(compression),
            drive: Float(drive), delaySeconds: Float(Self.delaySeconds(beats: delayBeats, bpm: bpm)),
            chords: Float(Scene.chordTrim), duet: 0.60, bpm: Float(bpm))
    }

    static let undertow = Scene(
        name: "Undertow",
        layers: [
            Layer(16, 0.86, route: .melody), Layer(2, 0.55, pan: -0.16, route: .chords),
            Layer(4, 0.35, pan: 0.2, route: .chords),
        ],
        tone: 0.66, attack: 0.06, release: 0.41, vibrato: 0.14, reverb: 0.38, delay: 0.22, feedback: 0.36,
        compression: 0.38)
    static let seaGlass = Scene(
        name: "Sea Glass",
        layers: [
            Layer(15, 0.82, pan: -0.12, route: .melody), Layer(13, 0.72, pan: 0.11, route: .melody),
            Layer(16, 0.68),
        ],
        tone: 0.58, attack: 0.12, release: 0.42, vibrato: 0.08, reverb: 0.37, delay: 0.05,
        feedback: 0.23, compression: 0.34, drive: 0.04, blend: .morph)

    static let stillwater = Scene(
        name: "Stillwater",
        layers: [Layer(17, 0.89), Layer(4, 0.15, pan: -0.15, on: false), Layer(14, 0.32, route: .chords, on: false)],
        tone: 0.53, attack: 0.10, release: 0.53, vibrato: 0, reverb: 0.36, delay: 0.03,
        feedback: 0.18, compression: 0.27, drive: 0.02)

    static let silk = Scene(
        name: "Silk",
        layers: [
            Layer(18, 0.74, pan: 0.05, route: .melody),
            Layer(17, 0.57, pan: -0.13),
            Layer(4, 0.24, pan: 0.16, route: .chords),
        ],
        tone: 0.46, attack: 0.08, release: 0.65, vibrato: 0.08, reverb: 0.54, delay: 0.095,
        feedback: 0.22, compression: 0.29, drive: 0.02)

    static let library = originals + SynthBank.scenes
    static let originals = [
        Scene(
            name: "La Jolla", layers: [Layer(2, 0.72), Layer(0, 0.48, pan: -0.12), Layer(10, 0.19, 1, pan: 0.17)],
            tone: 0.61, release: 0.54, reverb: 0.38, delay: 0.23),
        Scene(
            name: "Pacific Glass", layers: [Layer(1, 0.61), Layer(4, 0.52), Layer(3, 0.29, pan: 0.2)],
            tone: 0.7, release: 0.65, reverb: 0.52, delay: 0.26),
        Scene(
            name: "Blue Hour",
            layers: [
                Layer(12, 0.91, route: .melody), Layer(2, 0.63, route: .chords), Layer(4, 0.32, route: .chords),
            ],
            tone: 0.61, attack: 0.09, release: 0.19, vibrato: 0.34, reverb: 0.24, delay: 0.08),
        Scene(
            name: "Rosin & Air",
            layers: [Layer(13, 0.85, route: .melody), Layer(14, 0.55, route: .chords), Layer(11, 0.2, on: false)],
            tone: 0.6, attack: 0.17, release: 0.31, vibrato: 0.05, reverb: 0.35, delay: 0.06),
        Scene(
            name: "Tide Pools", layers: [Layer(5, 0.73), Layer(3, 0.44, 1, pan: -0.23), Layer(4, 0.43)],
            tone: 0.68, release: 0.36, reverb: 0.32, delay: 0.36, feedback: 0.47),
        Scene(
            name: "Sea Caves", layers: [Layer(14, 0.74), Layer(11, 0.57, 1), Layer(1, 0.33)],
            tone: 0.48, attack: 0.4, release: 0.59, vibrato: 0.13, reverb: 0.57, delay: 0.13),
        Scene(
            name: "Salt Wind",
            layers: [Layer(15, 0.89, route: .melody), Layer(3, 0.42, route: .keys), Layer(0, 0.37, route: .chords)],
            tone: 0.55, attack: 0.09, release: 0.24, vibrato: 0.27, reverb: 0.39, delay: 0.18),
        Scene(
            name: "Night Swim", layers: [Layer(6, 0.62), Layer(8, 0.57, -1), Layer(9, 0.43, pan: 0.11)],
            tone: 0.56, attack: 0.14, release: 0.33, vibrato: 0.16, reverb: 0.21,
            delay: 0.18, compression: 0.54, drive: 0.27, delayBeats: 0.5),
        Scene(
            name: "Solar Flare", layers: [Layer(7, 0.71), Layer(9, 0.43, -1), Layer(8, 0.47, -1, route: .keys)],
            tone: 0.67, attack: 0.11, release: 0.28, vibrato: 0.39, reverb: 0.21,
            delay: 0.23, drive: 0.32),
        Scene(
            name: "Foghorn", layers: [Layer(8, 0.79, -1), Layer(9, 0.46), Layer(6, 0.23)],
            tone: 0.41, attack: 0.26, release: 0.37, vibrato: 0.18,
            reverb: 0.16, delay: 0.1, compression: 0.52, drive: 0.39),
        Scene(
            name: "Sundown", layers: [Layer(4, 0.62), Layer(11, 0.48), Layer(0, 0.37, 1)],
            tone: 0.48, attack: 0.55, release: 0.77, vibrato: 0.3, reverb: 0.5, delay: 0.24),
        Scene(
            name: "Driftwood", layers: [Layer(3, 0.83), Layer(2, 0.4, -1), Layer(5, 0.27)],
            tone: 0.52, attack: 0.13, release: 0.43, reverb: 0.27, delay: 0.19),
        undertow, seaGlass, stillwater, silk,
    ]
}
