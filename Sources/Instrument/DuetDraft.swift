import Foundation
import Observation

/// A request describes the music that Duet should hear. A MIDI follower
/// samples the tempo when the panel opens; F8 jitter must not trigger edits.
struct DuetRequest: Equatable {
    let revision, bars, bpm: Int
    let sources: [Int]
    let map: Keymap
    let settings: FlowSettings

    func arrange(_ takes: [[BeatEvent]]) -> DuetPlan? {
        var occupied = Set<Int>()
        var player = [BeatEvent]()
        var serial = 0
        for (index, take) in takes.enumerated() {
            let include = sources.contains(index)
            var ids = [Int: Int]()
            for var event in take {
                guard !Task.isCancelled else { return nil }
                if event.kind == .on { occupied.insert(event.hit.id) }
                guard include, event.hit.flowPart == nil else { continue }
                // The same finger can cross several overdubs. Hold the
                // chords in one take independently of the melody in another.
                if ids[event.hit.id] == nil {
                    serial += 1
                    ids[event.hit.id] = serial
                }
                event.hit.id = ids[event.hit.id]!
                player.append(event)
            }
        }
        guard !player.isEmpty else { return nil }
        if sources.count > 1 { player.sort { $0.beat < $1.beat } }
        var part = TakeArrangement.make(player, settings: settings, map: map, bpm: bpm, bars: bars)
        guard !part.isEmpty, !Task.isCancelled else { return nil }

        // Reserve IDs above the live range but inside the file format.
        // Looper maps these to their negatives on replay. The monitor can
        // hand the same sustained voices over when the new take is accepted.
        var next = 90_000_001, destination = [Int: Int]()
        for i in part.indices {
            let id = part[i].hit.id
            if destination[id] == nil {
                while occupied.contains(next) { next += 1 }
                guard next <= 100_000_000 else { return nil }
                destination[id] = next
                next += 1
            }
            part[i].hit.id = destination[id]!
        }
        return DuetPlan(request: self, events: part, input: DuetRoll(player, map: map), output: DuetRoll(part, map: map))
    }
}

/// Compact note geometry for one row of the two-part preview, precomputed
/// away from SwiftUI's display link. The raw gestures remain in the loop.
struct DuetRoll {
    struct Note {
        var beat, end, pitch, strength: Double
    }
    var notes = [Note]()
    var low = 160.0, high = 0.0
    init(_ events: [BeatEvent], map: Keymap) {
        var open = [Int: Int]()
        for event in events {
            let hit = event.hit
            let strength = unit(hit.touch?.level ?? hit.velocity)
            if event.kind == .move && !event.repeatAttack && (hit.strikes ?? 0) == 0 {
                // Keep the bloom of a pressure swell in the thumbnail even
                // when the first frame of contact was close to silent.
                if let i = open[hit.id] { notes[i].strength = max(notes[i].strength, strength) }
                continue
            }
            if let i = open.removeValue(forKey: hit.id) { notes[i].end = event.beat }
            if event.kind == .off { continue }
            let pitch = hit.flowPart != nil ? hit.pitch
                : map.adapt(hit.pitch, from: hit.source ?? Keymap(scale: .major, mode: .glide))
            low = min(low, pitch)
            high = max(high, pitch)
            open[hit.id] = notes.count
            notes.append(Note(beat: event.beat, end: event.beat, pitch: pitch, strength: strength))
        }
    }
}

struct DuetPlan {
    let id = UUID()
    let request: DuetRequest
    let events: [BeatEvent]
    let input, output: DuetRoll
}

/// Edits inside the mixer are private to the draft. The live Duet and
/// each saved take keep playing exactly as before.
@MainActor @Observable final class DuetDraft {
    let s: Studio
    private let openingBPM: Int
    private let initialRevision: Int
    var source: Int?
    var settings: FlowSettings
    private(set) var plan: DuetPlan?
    private(set) var working = false
    private(set) var listening = true
    private(set) var failed = false
    @ObservationIgnored private var ticket = UUID()
    @ObservationIgnored private var job: Task<DuetPlan?, Never>?

    init(_ studio: Studio) {
        s = studio
        let loop = studio.loop
        openingBPM = loop.bpm
        initialRevision = loop.revision
        var options = studio.flow
        options.enabled = true
        options.follow = false
        if options.fill < 0.10 { options.fill = 0.62 }
        // The actual Duet return stays under the main mixer. A silent
        // return can be raised after composing without losing these notes.
        if options.mix == 0 { options.mix = 0.6 }
        settings = options
        if !loop.playerTakes.contains(where: loop.isTakeAudible) { source = loop.playerTakes.min() }
    }

    var request: DuetRequest? {
        let loop = s.loop
        guard initialRevision == loop.revision, !loop.armed, !loop.recording else { return nil }
        let selected: [Int]
        if let source {
            guard loop.playerTakes.contains(source) else { return nil }
            selected = [source]
        } else {
            selected = loop.playerTakes.filter(loop.isTakeAudible).sorted()
        }
        guard !selected.isEmpty else { return nil }
        return DuetRequest(revision: loop.revision, bars: loop.bars,
                           bpm: loop.followsClock ? openingBPM : loop.bpm,
                           sources: selected, map: s.keymap, settings: settings)
    }

    var ready: Bool { !working && plan != nil && plan?.request == request }

    func prepare() async {
        guard let query = request else { return close() }
        if ready {
            // Arming and immediately disarming between view updates can
            // clear the monitor without changing the underlying score.
            if listening, s.loop.duetMonitor.token != plan?.id { updatePreview() }
            return
        }
        let id = UUID()
        ticket = id
        job?.cancel()
        working = true
        failed = false
        let takes = s.loop.snapshot()
        let task = Task.detached(priority: .userInitiated) { () -> DuetPlan? in
            // A fader sweep should not build dozens of intermediate parts.
            try? await Task.sleep(for: .milliseconds(48))
            if Task.isCancelled { return nil }
            return query.arrange(takes)
        }
        job = task
        let answer = await withTaskCancellationHandler {
            await task.value
        } onCancel: { task.cancel() }
        guard ticket == id else { return }
        working = false
        job = nil
        guard !Task.isCancelled, query == request else { return }
        removePreview()
        plan = answer
        failed = answer == nil
        updatePreview()
    }

    func setListening(_ enabled: Bool) {
        guard enabled != listening else { return }
        listening = enabled
        if enabled { updatePreview() } else { removePreview() }
    }

    @discardableResult func add() -> Bool {
        guard ready, let plan else { return false }
        guard s.loop.appendDuet(plan.events, revision: plan.request.revision, adopting: plan.id) else {
            close()
            failed = true
            return false
        }
        close()
        return true
    }

    private func updatePreview() {
        guard listening, ready, let plan else { return }
        let loop = s.loop, ptr = s.audio.synth.ptr
        loop.duetMonitor.stage(plan.events, token: plan.id, on: ptr)
        if loop.playing { loop.duetMonitor.advance(to: loop.position, on: ptr) }
    }

    private func removePreview() {
        if let plan, s.loop.duetMonitor.token == plan.id {
            s.loop.duetMonitor.clear(on: s.audio.synth.ptr)
        }
    }

    func close() {
        ticket = UUID()
        job?.cancel()
        job = nil
        working = false
        removePreview()
        plan = nil
    }
}
