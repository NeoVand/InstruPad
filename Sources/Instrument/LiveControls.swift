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

        var macroTitle: ((Studio) -> String?)?

        static func layer(_ index: Int) -> [Self] {
            func knob(_ name: String, _ path: WritableKeyPath<SynthDesign, Double>) -> Self {
                Self(name: name) { studio in
                    let value = studio.scene.layers[index].settings[keyPath: path]
                    return ("\(Int((value * 100).rounded()))%", value)
                } adjust: { studio, delta in
                    let layer = studio.scene.layers[index]
                    var d = layer.settings
                    d[keyPath: path] = unit(d[keyPath: path] + 0.025 * Double(delta))
                    if d.filter == .off && (path == \.cutoff || path == \.resonance || path == \.sweep
                        || (path == \.depth && d.target == .cutoff && d.depth > 0)) { d.filter = .low }
                    studio.scene.layers[index].design = d
                }
            }
            func choice<T: CaseIterable & RawRepresentable & Equatable>(
                _ name: String, _ path: WritableKeyPath<SynthDesign, T>
            ) -> Self where T.RawValue == String {
                func options(_ layer: Layer) -> [T] {
                    T.allCases.filter { layer.engine != nil || ($0 as? ModTarget)?.macroIndex == nil }
                }
                return Self(name: name, allowsRepeat: false) { studio in
                    let layer = studio.scene.layers[index]
                    let v = layer.settings[keyPath: path]
                    let choices = options(layer)
                    let title = (v as? ModTarget)?.macroIndex.flatMap { layer.engine?.labels[$0] }
                    return (title ?? v.rawValue, Double(choices.firstIndex(of: v) ?? 0) / Double(choices.count - 1))
                } adjust: { studio, delta in
                    let choices = options(studio.scene.layers[index])
                    var design = studio.scene.layers[index].settings
                    let i = choices.firstIndex(of: design[keyPath: path]) ?? 0
                    design[keyPath: path] = choices[(i + choices.count + delta) % choices.count]
                    if T.self == ModTarget.self && design.filter == .off && design.target == .cutoff
                        && design.depth > 0 { design.filter = .low }
                    studio.scene.layers[index].design = design
                }
            }
            var controls = [choice("Filter", \.filter), knob("Cutoff", \.cutoff), knob("Resonance", \.resonance),
                            knob("Sweep", \.sweep), choice("LFO shape", \.wave), choice("Route", \.target),
                            knob("LFO amount", \.depth), choice("Speed", \.rate), choice("LFO sync", \.syncMode)]
            for i in 0..<4 {
                var parameter = knob("Macro \(i + 1)", \.macros[i])
                parameter.macroTitle = { $0.scene.layers[index].engine?.labels[i] }
                let read = parameter.read, adjust = parameter.adjust
                parameter = Self(name: parameter.name, read: { studio in
                    studio.scene.layers[index].engine == nil ? ("—", 0) : read(studio)
                }, adjust: { studio, delta in
                    if studio.scene.layers[index].engine != nil { adjust(studio, delta) }
                }, macroTitle: parameter.macroTitle)
                controls.append(parameter)
            }
            return controls
        }

        static var bassOrReply: Self {
            let bass = toggle("Bass", \.flow.bass)
            let reply = options("Reply", \.flow.response)
            return Self(name: "Bass", allowsRepeat: false) { s in
                s.flow.canShapeReply ? reply.read(s) : bass.read(s)
            } adjust: { s, delta in
                if s.flow.canShapeReply { reply.adjust(s, delta) } else { bass.adjust(s, delta) }
            } macroTitle: { $0.flow.canShapeReply ? "Reply" : "Bass" }
        }

        static var swing: Self {
            let dial = dial("Swing", \.arp.swing)
            return Self(name: "Swing") { s in
                s.arp.rate.triplet ? ("Triplets", 0) : dial.read(s)
            } adjust: { s, delta in
                if !s.arp.rate.triplet { dial.adjust(s, delta) }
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
            .bassOrReply,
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
        (.arpeggio, [
            .toggle("Arp", \.arp.enabled), .options("Source", \.arp.source), .options("Rate", \.arp.rate),
            .options("Pattern", \.arp.pattern), .options("Style", \.arp.style), .toggle("Hold", \.arp.hold),
            .toggle("Harmony", \.arp.harmonize) { $0.arp.source.includesPad ? nil : "Touch only" },
            Parameter(name: "Octaves") { (String($0.arp.octaves), Double($0.arp.octaves - 1) / 3) }
                adjust: { $0.arp.octaves = min(4, max(1, $0.arp.octaves + $1)) },
            .dial("Gate", \.arp.gate, 0.08...1), .swing,
            .dial("Spread", \.arp.spread), .dial("Glide", \.arp.glide),
        ]),
        (.layerA, Parameter.layer(0)), (.layerB, Parameter.layer(1)), (.layerC, Parameter.layer(2)),
        (.loop, Parameter.takeParameters),
    ]

    var editingLayer: Int? {
        guard active else { return nil }
        switch section {
        case .layerA: return 0
        case .layerB: return 1
        case .layerC: return 2
        default: return nil
        }
    }

    mutating func focus(layer: Int, macros: Bool) {
        let section = [ConsoleSection.layerA, .layerB, .layerC][layer]
        guard let i = Self.groups.firstIndex(where: { $0.section == section }) else { return }
        index = i
        slot = macros ? Self.groups[i].controls.firstIndex { $0.macroTitle != nil } ?? 0 : 0
        active = true
    }

    var takeCursor: Int?

    mutating func focusTakes() {
        guard let i = Self.groups.firstIndex(where: { $0.section == .loop }) else { return }
        index = i
        slot = 0
        active = true
    }

    var focusedName: String? {
        guard active else { return nil }
        switch parameter.name {
        case "Depth": return "LFO depth"
        case "LFO amount": return "Amount"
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

    mutating func move(group: Bool, delta: Int, studio: Studio? = nil) {
        let count = group ? Self.groups.count : Self.groups[index].controls.count
        if group {
            index = (index + count + delta) % count
            if section == .loop && studio?.loop.count == 0 { index = (index + count + delta) % count }
            slot = 0
        } else {
            for _ in 0..<count {
                slot = (slot + count + delta) % count
                guard let studio, let title = parameter.macroTitle, title(studio) == nil else { break }
            }
        }
    }
}

extension Studio {
    func handleLiveKey(_ code: UInt16, repeating: Bool) -> Bool {
        guard capturing else { return false }
        if code == 48 {
            if !repeating {
                cancelPressureFit()
                live.active.toggle()
            }
            return true
        }
        guard live.active else { return false }
        switch code {
        case 24, 27:
            if !repeating { live.move(group: true, delta: code == 24 ? 1 : -1, studio: self) }
        case 123, 124:
            if !repeating { live.move(group: false, delta: code == 124 ? 1 : -1, studio: self) }
        case 125, 126:
            let parameter = live.parameter
            if !repeating || parameter.allowsRepeat { parameter.adjust(self, code == 126 ? 1 : -1) }
        default: return false
        }
        return true
    }
}
