import Resonator

/// Only a live mixer edit needs a previous routing. Keep both sides so
/// offline export can reproduce the same change without a second note-on.
struct PreviousMix: Codable {
    var layers: [Layer]
    var blend: LayerBlend?
}

extension Hit {
    mutating func remix(_ parts: [Layer], blend mode: LayerBlend? = nil) -> BeatEvent {
        let previous = PreviousMix(layers: layers, blend: blend)
        let input = playbackInput
        layers = parts
        for i in layers.indices where !layers[i].route.allows(input) { layers[i].enabled = false }
        blend = input == .pad ? mode : nil
        strikes = nil
        ring = nil
        phrase?.repeated = false
        return BeatEvent(beat: 0, kind: .move, hit: self, previous: previous)
    }

    // Older loops stored routed layers but no explicit source. Recognize the
    // old keyboard chord voicing and the three-part La Jolla accompaniment.
    var playbackInput: Routing {
        if let input { return input }
        if touch != nil || neural != nil { return .pad }
        if layers.contains(where: { $0.enabled && $0.route == .chords }) { return .chords }
        if source == nil { return layers.count == 3 ? .chords : .keys }
        return pressure == 0.43 && (0.36...0.54).contains(slide) ? .chords : .keys
    }

    mutating func updateStrikes(wide: Bool) {
        var mask: UInt8 = 0
        for (i, layer) in layers.enumerated() {
            let struck = Layer.struck.contains(layer.patch)
            // Leave the long pad underneath a new hammer, breath or bow.
            // Snap and Strum strike the entire stack.
            let pulse = phrase?.repeated == true && ![0, 4, 11, 28, 29, 33].contains(layer.patch)
            let oldSample = phrase == nil && wide && (12...15).contains(layer.patch)
            if source?.mode.restrikes == true || struck || pulse || oldSample {
                mask |= 1 << i
            }
        }
        strikes = mask
    }
}

/// The fader controls one recorded performance, including its Duet parts.
/// Muting, soloing and locking its voices never rewrite the player's gestures.
struct TakeMix: Codable, Equatable {
    var level: Double = 1
    var muted = false
    var solo = false
    var pinned = false
}

/// Sparse, non-destructive changes to one take. A mixer move on its own
/// must not replace the different instruments recorded on different passes.
struct PlaybackSound: Codable, Equatable {
    private struct Edit: Codable, Equatable {
        var replacement: Layer?
        var gain, pan: Double?
        var octave: Int?
        // A musician can use the same slot for a different instrument on
        // every pass. Only explicit patch choices replace the whole slot.
        var tone: ToneEdit?
    }
    private struct ToneEdit: Codable, Equatable {
        var patch: Int
        var voice: String
        var design: SynthDesign?
    }
    private var edits: [Int: Edit] = [:]
    private var blend: LayerBlend? = nil
    // Keep the old encoding for untouched music, including legacy loops.
    private var strip: TakeMix?
    var mix: TakeMix {
        get { strip ?? TakeMix() }
        set { strip = newValue == TakeMix() ? nil : newValue }
    }
    private(set) var assignedName: String?
    var isOriginal: Bool { edits.isEmpty && blend == nil }

    var isPlayable: Bool {
        guard (0...1).contains(mix.level), (assignedName?.utf8.count ?? 0) <= 512 else { return false }
        return edits.allSatisfy { index, edit in
            guard (0..<3).contains(index), (-2...2).contains(edit.octave ?? 0),
                (0...1).contains(edit.gain ?? 0), (-1...1).contains(edit.pan ?? 0),
                edit.replacement?.isPlayable ?? true, (edit.replacement?.gain ?? 0) <= 1 else { return false }
            guard let tone = edit.tone else { return true }
            return Scene.patches.indices.contains(tone.patch) && tone.voice.utf8.count <= 512
                && (tone.design?.isPlayable ?? true)
        }
    }

    mutating func change(from old: Scene, to scene: Scene, replacing slots: Set<Int>) {
        if slots.count == scene.layers.count {
            assignedName = scene.name
        } else if !slots.isEmpty || zip(old.layers, scene.layers).contains(where: { $0.patch != $1.patch }) {
            assignedName = nil
        }
        if old.layerMode != scene.layerMode || slots.count == scene.layers.count {
            blend = scene.layerMode
        }
        for (i, part) in scene.layers.enumerated() {
            let prior = old.layers[i]
            guard slots.contains(i) || prior != part else { continue }
            if slots.contains(i) || prior.patch != part.patch || prior.enabled != part.enabled
                || prior.route != part.route
            {
                edits[i] = Edit(replacement: part)
            } else {
                var edit = edits[i] ?? Edit()
                if prior.design != part.design {
                    edit.tone = ToneEdit(patch: prior.patch, voice: prior.name, design: part.design)
                }
                if prior.gain != part.gain { edit.gain = part.gain }
                if prior.pan != part.pan { edit.pan = part.pan }
                if prior.octave != part.octave { edit.octave = part.octave }
                edits[i] = edit
            }
        }
    }

    func apply(to hit: inout Hit, wide: Bool) {
        // The accompaniment has its own instrument and mix. Changing the
        // lead during playback must not turn the bass into a solo violin.
        guard !isOriginal, hit.flowPart == nil else { return }
        let input = hit.playbackInput
        if let blend, input == .pad { hit.blend = blend == .stack ? nil : blend }
        for (i, edit) in edits where (0..<3).contains(i) {
            if var layer = edit.replacement {
                while hit.layers.count <= i { hit.layers.append(Layer(0, 0, on: false)) }
                layer.enabled = layer.enabled && layer.route.allows(input)
                hit.layers[i] = layer
            }
            guard hit.layers.indices.contains(i) else { continue }
            if let tone = edit.tone, tone.patch == hit.layers[i].patch, tone.voice == hit.layers[i].name {
                hit.layers[i].design = tone.design
            }
            if let gain = edit.gain { hit.layers[i].gain = gain }
            if let pan = edit.pan { hit.layers[i].pan = pan }
            if let octave = edit.octave { hit.layers[i].octave = octave }
        }
        if hit.strikes != nil { hit.updateStrikes(wide: wide) }
    }
}

/// Keep continuous controls on the existing voice. A new patch takes over
/// the same ID so the renderer can fade the outgoing voice at the same time.
func switchLayers(from old: Hit, to hit: Hit, on ptr: OpaquePointer) {
    var current = hit
    current.strikes = nil
    let oldGains = old.layerGains, gains = hit.layerGains
    for i in 0..<min(3, max(old.layers.count, hit.layers.count)) {
        let before = old.layers.indices.contains(i) ? old.layers[i] : nil
        let after = hit.layers.indices.contains(i) ? hit.layers[i] : nil
        let id = Int32(hit.id * 4 + i)
        guard let after, after.enabled else {
            if let before, before.enabled {
                rsLevel(ptr, id, 0, Float(before.pan))
                rsOff(ptr, id)
            }
            continue
        }
        guard let before, before.enabled, before.patch == after.patch else {
            perform(BeatEvent(beat: 0, kind: .on, hit: current), on: ptr, only: i)
            continue
        }
        if before.design != after.design {
            rsShape(ptr, id, after.settings.shape)
        }
        if oldGains[i] != gains[i] || before.pan != after.pan {
            rsLevel(ptr, id, Float(gains[i]), Float(after.pan))
        }
        if before.octave != after.octave {
            perform(BeatEvent(beat: 0, kind: .move, hit: current), on: ptr, only: i)
        }
    }
}
