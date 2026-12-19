import Foundation
import Resonator

// 19...24 belong to Duet drum hits in saved performances. Never renumber them.
enum SynthEngine: Int, CaseIterable, Codable {
    case prism = 25, electric, organ, wave, axis, dissolve, sync, simple, band
    var title: String {
        switch self {
        case .prism: return "Twin Prism"
        case .electric: return "E Piano"
        case .organ: return "Organ"
        case .wave: return "Wavetable"
        case .axis: return "Axis"
        case .dissolve: return "Dissolve"
        case .sync: return "Hard Sync"
        case .simple: return "Simple"
        case .band: return "Bandpasser"
        }
    }
    var symbol: String {
        switch self {
        case .prism: return "triangle"
        case .electric: return "pianokeys"
        case .organ: return "slider.vertical.3"
        case .wave: return "square.3.layers.3d"
        case .axis: return "circle.grid.2x2"
        case .dissolve: return "aqi.medium"
        case .sync: return "bolt.horizontal"
        case .simple: return "waveform.path"
        case .band: return "wind"
        }
    }
    var labels: [String] {
        switch self {
        case .prism: return ["Shape", "Ratio", "Detune", "Stereo"]
        case .electric: return ["Index", "Drive", "Punch", "Tine"]
        case .organ: return ["Model", "Bass", "Rotor", "Speed"]
        case .wave: return ["Table", "Position", "Warp", "Drift"]
        case .axis: return ["Index", "Stack", "Shape", "Tremolo"]
        case .dissolve: return ["Swarm", "AM", "FM", "Detune"]
        case .sync: return ["Ratio", "Sub", "Noise", "Low cut"]
        case .simple: return ["Shape", "Width", "Noise", "Stereo"]
        case .band: return ["Peak", "Focus", "Swell", "Spread"]
        }
    }
    var hint: String {
        switch self {
        case .prism: return "Two pulse shapes and a swept stereo pair. Ratio blends between musical intervals."
        case .electric: return "Play softly for round keys. Lean in for the brass edge of the pickup."
        case .organ: return "Blend drawbars, add a low rank and spin the stereo rotor."
        case .wave: return "Scan harmonic frames. Slide upwards to travel through the table."
        case .axis: return "Four bowed operators. Pressure opens their feedback into a string choir."
        case .dissolve: return "Two feedback sines. Swarm turns a clear pitch into a cloud of fine grains."
        case .sync: return "Sweep the upper oscillator against a locked fundamental for a singing lead."
        case .simple: return "Move from saw to hollow pulse. Narrow the pulse to bring out the reed."
        case .band: return "A slow band of harmonics. Move vertically to steer the resonance."
        }
    }
}

// These orders are also the IDs in LayerShaper.hpp, independent of the saved display strings.
enum ToneFilter: String, CaseIterable, Codable {
    case off = "Off", low = "Low pass", ladder = "Ladder", band = "Band pass", high = "High pass", notch = "Notch"
}
enum ModWave: String, CaseIterable, Codable {
    case sine = "Sine", triangle = "Triangle", pulse = "Pulse", ramp = "Ramp"
    case random = "Random", drift = "Drift", duck = "Duck"
}
enum ModTarget: String, CaseIterable, Codable {
    case cutoff = "Cutoff", pan = "Pan", level = "Level", first = "Macro 1", second = "Macro 2"
    case third = "Macro 3", fourth = "Macro 4"
    var macroIndex: Int? {
        switch self {
        case .first: return 0
        case .second: return 1
        case .third: return 2
        case .fourth: return 3
        default: return nil
        }
    }
}
enum ModSync: String, CaseIterable, Codable {
    case note = "Note", grid = "Grid"
}
enum ModRate: String, CaseIterable, Codable {
    case twoBars = "2 bars", bar = "1 bar", half = "1/2", dotted = "1/4 ·", quarter = "1/4"
    case skip = "1/8 ·", eighth = "1/8", triplet = "1/8 T", sixteenth = "1/16", rapid = "1/32"
    var beats: Double {
        switch self {
        case .twoBars: return 8
        case .bar: return 4
        case .half: return 2
        case .dotted: return 1.5
        case .quarter: return 1
        case .skip: return 0.75
        case .eighth: return 0.5
        case .triplet: return 1.0 / 3
        case .sixteenth: return 0.25
        case .rapid: return 0.125
        }
    }
}

struct SynthDesign: Equatable, Codable {
    var name: String
    var macros: [Double] = [0.5, 0.5, 0.5, 0.5]
    var filter: ToneFilter = .off
    var cutoff = 0.68, resonance = 0.16, sweep = 0.5
    var wave: ModWave = .sine
    var target: ModTarget = .cutoff
    var depth = 0.0
    var rate: ModRate = .half
    // Missing in earlier performances. Keep Note implicit for file compatibility.
    var clock: ModSync?
    var syncMode: ModSync {
        get { clock ?? .note }
        set { clock = newValue == .grid ? .grid : nil }
    }

    var shape: RSShape {
        func dial(_ i: Int) -> Float { macros.indices.contains(i) ? Float(unit(macros[i])) : 0.5 }
        return RSShape(
            a: dial(0), b: dial(1), c: dial(2), d: dial(3),
            filter: Int32(ToneFilter.allCases.firstIndex(of: filter)!),
            cutoff: Float(cutoff), resonance: Float(resonance), sweep: Float(sweep),
            wave: Int32(ModWave.allCases.firstIndex(of: wave)!),
            target: Int32(ModTarget.allCases.firstIndex(of: target)!),
            depth: Float(depth), beats: Float(rate.beats), grid: syncMode == .grid ? 1 : 0)
    }
}

extension Layer {
    var engine: SynthEngine? { SynthEngine(rawValue: patch) }
    var settings: SynthDesign { design ?? SynthDesign(name: Scene.patches[patch]) }
}

// Keep the public patch list pitched even though recorded IDs aren't consecutive.
struct InstrumentNames {
    let classic: [String]
    let indices: [Int]
    init(_ names: [String]) {
        classic = names
        indices = Array(names.indices) + SynthEngine.allCases.map(\.rawValue)
    }
    subscript(id: Int) -> String {
        if classic.indices.contains(id) { return classic[id] }
        return SynthEngine(rawValue: id)?.title ?? Drum(rawValue: id)?.title ?? "Unknown"
    }
}
