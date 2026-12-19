import AppKit

enum HapticMode: String, CaseIterable, Codable {
    case off = "Off", roots = "Roots", notes = "Notes"

    var symbol: String {
        switch self {
        case .off: return "hand.raised"
        case .roots: return "scope"
        case .notes: return "music.quarternote.3"
        }
    }
    var hint: String {
        switch self {
        case .off: return "Keep the trackpad’s built-in clicks only."
        case .roots: return "Feel the home note in each octave as you slide."
        case .notes: return "Feel each new note you slide into, with a different cue at the root."
        }
    }
}

/// Tactile landmarks come from the same notes as the voice and lane light.
/// The hand has one actuator. Never queue a train of clicks after a fast run.
struct HapticGuide {
    enum Cue { case note, root }
    private var anchors = [Int: (voice: Int, note: Int)]()
    private var lastPulse = -Double.infinity

    mutating func consume(
        _ changes: [HandPipeline.Change], active: [Int: Hit], map: Keymap, mode: HapticMode,
        clicks: ClickFeedback, now: Double
    ) -> Cue? {
        guard mode != .off, !active.isEmpty else {
            anchors.removeAll(keepingCapacity: true)
            return nil
        }
        // Pull the final physical hand out of a coalesced display batch.
        // Physical arp input counts. Its clocked attacks, Duet and edits don't.
        guard let frame = changes.last(where: {
            !$0.isArp && $0.events.contains {
                $0.hit.input == .pad && $0.hit.touch != nil && $0.hit.flowPart == nil && $0.previous == nil
            }
        }) else { return nil }
        anchors = anchors.filter { active[$0.key] != nil }
        let quiet = clicks.stage == 0 && now - (clicks.impulses.last?.start ?? -.infinity) >= 0.10
        let eligible = quiet && (0...0.045).contains(now - frame.time) && now - lastPulse >= 0.075
        var cue: Cue?
        for (id, hit) in active where id != HandPipeline.mouse && hit.touch != nil {
            let lane = map.index(hit.x)
            let note = map.pitch(lane) + (hit.upperRow == true ? 12 : 0)
            guard let old = anchors[id], old.voice == hit.id else {
                // Initial touch is silent. Even a finger on the edge of a
                // key has a starting pitch to return to without a tick.
                anchors[id] = (hit.id, note)
                continue
            }
            // Ignore a graze along the dividing line. In Glide or Free wait
            // for the travelling pitch to actually come into tune.
            guard note != old.note, abs(hit.x - map.center(lane)) * Double(map.count) <= 0.39,
                  abs(hit.pitch - Double(note)) <= 0.24 else { continue }
            // Commit muted crossings too. Lifting a click or ending vibrato
            // should never replay a landmark that the finger already passed.
            anchors[id] = (hit.id, note)
            guard eligible, hit.neural?.stretchCents == nil,
                  (hit.neural?.articulation?.vibratoMix ?? 0) < 0.1 else { continue }
            if note % 12 == map.root { cue = .root }
            else if mode == .notes && cue == nil { cue = .note }
        }
        if cue != nil { lastPulse = now }
        return cue
    }

    /// Called only on the main thread, after the audio queue has accepted
    /// the gesture. AppKit resolves the current device and user preferences.
    static func play(_ cue: Cue) {
        guard Thread.isMainThread, NSApp?.isActive == true else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(
            cue == .root ? .generic : .alignment, performanceTime: .now)
    }
}
