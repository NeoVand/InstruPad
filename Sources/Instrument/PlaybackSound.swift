import Resonator

extension Hit {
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
            let plucked = [2, 3, 5, 10].contains(layer.patch)
            if source?.mode == .snap || plucked || (wide && (12...15).contains(layer.patch)) {
                mask |= 1 << i
            }
        }
        strikes = mask
    }
}

/// Sparse, non-destructive changes to one take. A mixer move on its own
/// must not replace the different instruments recorded on different passes.
struct PlaybackSound: Codable, Equatable {
    private struct Edit: Codable, Equatable {
        var replacement: Layer?
        var gain, pan: Double?
        var octave: Int?
    }
    private var edits: [Int: Edit] = [:]
    var isOriginal: Bool { edits.isEmpty }

    mutating func change(from old: Scene, to scene: Scene, replacing slots: Set<Int>) {
        for (i, part) in scene.layers.enumerated() {
            let prior = old.layers[i]
            guard slots.contains(i) || prior != part else { continue }
            if slots.contains(i) || prior.patch != part.patch || prior.enabled != part.enabled
                || prior.route != part.route
            {
                edits[i] = Edit(replacement: part)
            } else {
                var edit = edits[i] ?? Edit()
                if prior.gain != part.gain { edit.gain = part.gain }
                if prior.pan != part.pan { edit.pan = part.pan }
                if prior.octave != part.octave { edit.octave = part.octave }
                edits[i] = edit
            }
        }
    }

    func apply(to hit: inout Hit, wide: Bool) {
        guard !isOriginal else { return }
        let input = hit.playbackInput
        for (i, edit) in edits where (0..<3).contains(i) {
            if var layer = edit.replacement {
                while hit.layers.count <= i { hit.layers.append(Layer(0, 0, on: false)) }
                layer.enabled = layer.enabled && layer.route.allows(input)
                hit.layers[i] = layer
            }
            guard hit.layers.indices.contains(i) else { continue }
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
    for i in 0..<max(old.layers.count, hit.layers.count) {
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
        if before.gain != after.gain || before.pan != after.pan {
            rsLevel(ptr, id, Float(after.gain), Float(after.pan))
        }
        if before.octave != after.octave {
            perform(BeatEvent(beat: 0, kind: .move, hit: current), on: ptr, only: i)
        }
    }
}
