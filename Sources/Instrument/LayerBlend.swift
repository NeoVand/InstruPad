import Foundation

/// Saved with each sound. The mix sliders set ceilings, even during a morph.
enum LayerBlend: String, CaseIterable, Codable {
    case stack = "Stack"
    case rise = "Rise"
    case morph = "Morph"

    var next: Self {
        switch self {
        case .stack: return .rise
        case .rise: return .morph
        case .morph: return .stack
        }
    }

    var hint: String {
        switch self {
        case .stack: return "Play all layers at their mixer levels."
        case .rise: return "Keep the first sound and lean in to add the others."
        #if APP_STORE
        case .morph: return "Press past the first click to move through the sounds. Try Sea Glass."
        #else
        case .morph: return "Move through the sounds with each finger’s pressure. Try Sea Glass."
        #endif
        }
    }

    /// Smooth shoulders keep both gain and slope continuous as the middle
    /// instrument takes over. Each crossfade preserves power at equal trims.
    func weights(at position: Double, count: Int) -> SIMD3<Double> {
        guard count > 1, self != .stack else { return .one }
        func ease(_ x: Double) -> Double {
            let t = unit(x)
            return t * t * (3 - 2 * t)
        }
        if self == .rise {
            if count == 2 { return SIMD3(1, ease((position - 0.18) / 0.68), 0) }
            return SIMD3(1, ease((position - 0.13) / 0.46), ease((position - 0.52) / 0.43))
        }
        let travel = unit((position - 0.09) / 0.86) * Double(count - 1)
        let second = travel > 1
        let angle = ease(second ? travel - 1 : travel) * (.pi / 2)
        return second ? SIMD3(0, cos(angle), sin(angle)) : SIMD3(cos(angle), sin(angle), 0)
    }
}

extension Hit {
    // Pressure sets the direction. The existing network's energy, air and
    // body predictions bias the middle of the travel by at most 8%. The
    // endpoints stay reachable even at maximum Neural Depth.
    var layerPosition: Double {
        guard let touch, let tone = neural else { return 0 }
        let level = sqrt(unit(touch.level))
        let after = unit(Double(tone.aftertouch ?? 0))
        let travel = level + 0.36 * after * (1 - level)
        let v = tone.values
        let character = Double(v[0] + 0.5 * (v[3] - v[6])) - 0.5
        let lean = max(-1, min(1, character)) * unit(Double(v[15]))
        return travel + 0.32 * lean * travel * (1 - travel)
    }

    /// Compact only the routed, audible slots. A lone melody over two
    /// keyboard parts must stay in place all the way to full pressure.
    var voiceGains: SIMD3<Double> {
        var gains = SIMD3<Double>.zero
        var slots = SIMD3<Int>(repeating: 0)
        var count = 0
        for i in 0..<min(3, layers.count) where layers[i].enabled && layers[i].gain > 0 {
            if flowPart != nil {
                gains[i] = layers[i].gain / max(0.0001, flowMix ?? 0.60)
            } else {
                gains[i] = layers[i].gain * (chordLevel ?? 1)
            }
            slots[count] = i
            count += 1
        }
        guard let blend, blend != .stack, count > 1, touch != nil, neural != nil, playbackInput == .pad
        else { return gains }
        let weights = blend.weights(at: layerPosition, count: count)
        for i in 0..<count { gains[slots[i]] *= weights[i] }
        return gains
    }

    /// Apply the take fader after articulation, blend and the same per-slot
    /// ceiling as the renderer. Even the loudest percussion fades immediately.
    var layerGains: SIMD3<Double> {
        var gains = voiceGains
        if let stringGain { gains *= Double(stringGain) }
        if let takeLevel {
            for i in 0..<3 { gains[i] = min(1, gains[i]) * takeLevel }
        }
        return gains
    }
}
