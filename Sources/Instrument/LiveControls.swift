import SwiftUI

/// Keep the cursor separate from the patch. Everything in this strip edits
/// the same properties as the mouse controls, even with a chord in flight.
struct LiveControls {
    struct Parameter {
        let name: String
        var allowsRepeat = true
        let read: (Studio) -> (String, Double)
        let adjust: (Studio, Int) -> Void

        static func dial(
            _ name: String, _ path: ReferenceWritableKeyPath<Studio, Double>,
            _ limits: ClosedRange<Double> = 0...1, step: Double = 0.05,
            format: @escaping (Double) -> String = { "\(Int(($0 * 100).rounded()))%" }
        ) -> Self {
            let low = limits.lowerBound, high = limits.upperBound
            return Self(name: name) { s in
                let v = s[keyPath: path]
                return (format(v), unit((v - low) / (high - low)))
            } adjust: { s, delta in
                let v = s[keyPath: path] + step * Double(delta)
                s[keyPath: path] = min(high, max(low, (v * 1000).rounded() / 1000))
            }
        }

        static func options<T: CaseIterable & RawRepresentable & Equatable>(
            _ name: String, _ path: ReferenceWritableKeyPath<Studio, T>
        ) -> Self where T.RawValue == String {
            let choices = Array(T.allCases)
            return Self(name: name, allowsRepeat: false) { s in
                let v = s[keyPath: path]
                return (v.rawValue, Double(choices.firstIndex(of: v) ?? 0) / Double(choices.count - 1))
            } adjust: { s, delta in
                let i = choices.firstIndex(of: s[keyPath: path]) ?? 0
                s[keyPath: path] = choices[(i + choices.count + delta) % choices.count]
            }
        }

        static func toggle(
            _ name: String, _ path: ReferenceWritableKeyPath<Studio, Bool>,
            blocked: @escaping (Studio) -> String? = { _ in nil }
        ) -> Self {
            Self(name: name, allowsRepeat: false) { s in
                if let why = blocked(s) { return (why, 0) }
                return s[keyPath: path] ? ("On", 1) : ("Off", 0)
            } adjust: { s, delta in
                if blocked(s) == nil { s[keyPath: path] = delta > 0 }
            }
        }

        static func octave(_ i: Int) -> Self {
            Self(name: "Octave \(["A", "B", "C"][i])") { s in
                let value = s.scene.layers[i].octave
                return (OctaveControl.text(value), Double(value + 2) / 4)
            } adjust: { s, delta in
                s.scene.layers[i].octave = min(2, max(-2, s.scene.layers[i].octave + delta))
            }
        }
    }

    static let groups: [(section: ConsoleSection, controls: [Parameter])] = [
        (.motion, [
            .dial("Fade", \.neural.lfoRelease, 0.08...1.5, step: 0.10) { String(format: "%.2f s", $0) },
            .dial("Depth", \.neural.lfoAmount),
            .options("Source", \.neural.lfoSource), .options("Rate", \.neural.lfoRate),
            .options("Destination", \.neural.lfoRoute),
            .dial("Finger vibrato", \.neural.vibratoCents, 0...60, step: 2) { "±\(Int($0))¢" },
            .dial("Tremolo", \.neural.tremoloAmount),
        ]),
        (.duet, [
            .dial("Mix", \.flow.mix), .dial("Fill", \.flow.fill),
            Parameter(name: "Tempo") { ("\($0.performanceTempo) BPM", Double($0.performanceTempo - 40) / 160) }
                adjust: { $0.tempo($0.performanceTempo + $1) },
            .options("Partner", \.flow.voice), .options("Style", \.flow.style),
            .toggle("Bass", \.flow.bass) {
                $0.flow.style == .answer && !$0.flow.voice.isRhythm && $0.flow.voice != .ambient ? "Answer" : nil
            },
            .toggle("Follow", \.flow.follow) { $0.loop.playing ? "Loop" : ($0.flow.latch ? "Latched" : nil) },
            .toggle("After lift", \.flow.tails) { $0.flow.latch ? "Latched" : nil },
        ]),
        (.effects, [
            .dial("Reverb", \.scene.reverb), .dial("Echo", \.scene.delay),
            .dial("Feedback", \.scene.feedback), .dial("Drive", \.scene.drive),
            .dial("Compression", \.scene.compression),
        ]),
        (.mixer, [
            .dial("Layer A", \.scene.layers[0].gain), .dial("Layer B", \.scene.layers[1].gain),
            .dial("Layer C", \.scene.layers[2].gain), .dial("Chords", \.chordMix), .dial("Master", \.volume),
            .octave(0), .octave(1), .octave(2),
        ]),
        (.sound, [
            .dial("Timbre", \.scene.tone), .dial("Attack", \.scene.attack),
            .dial("Release", \.scene.release), .dial("Vibrato", \.scene.vibrato),
            .dial("Neural depth", \.neural.depth), .dial("Motion", \.neural.motion),
            .dial("Hand link", \.neural.coupling),
        ]),
        (.pressure, [
            .dial("Body", \.neural.bodyLevel), .dial("Air", \.neural.airLevel),
            .dial("Aftertouch", \.neural.aftertouch.depth), .dial("Sensitivity", \.pressureCurve.sensitivity),
            .dial("Pull", \.neural.stretchCents, 0...300, step: 10) { "±\(Int($0))¢" },
            .dial("Bloom", \.neural.riseSeconds, 0.4...2.5, step: 0.1) { String(format: "%.1f s", $0) },
        ]),
    ]

    var focusedName: String? {
        guard active else { return nil }
        switch parameter.name {
        case "Depth": return "LFO depth"
        case "Finger vibrato": return "Finger vib"
        case "Mix": return "Duet mix"
        case "Compression": return "Compress"
        case "Sensitivity": return "Sense"
        default: return parameter.name
        }
    }

    var active = false
    private var index = 0
    private var slot = 0
    var section: ConsoleSection { Self.groups[index].section }
    var parameter: Parameter { Self.groups[index].controls[slot] }

    mutating func move(group: Bool, delta: Int) {
        let count = group ? Self.groups.count : Self.groups[index].controls.count
        if group {
            index = (index + count + delta) % count
            slot = 0
        } else {
            slot = (slot + count + delta) % count
        }
    }
}

extension Studio {
    func handleLiveKey(_ code: UInt16, repeating: Bool) -> Bool {
        guard capturing else { return false }
        if code == 48 {
            if !repeating { live.active.toggle() }
            return true
        }
        guard live.active else { return false }
        switch code {
        case 24, 27:
            if !repeating { live.move(group: true, delta: code == 24 ? 1 : -1) }
        case 123, 124:
            if !repeating { live.move(group: false, delta: code == 124 ? 1 : -1) }
        case 125, 126:
            let parameter = live.parameter
            if !repeating || parameter.allowsRepeat { parameter.adjust(self, code == 126 ? 1 : -1) }
        default: return false
        }
        return true
    }
}
