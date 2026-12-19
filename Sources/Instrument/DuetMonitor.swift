import Foundation

/// A scratch part on the looper's clock. It never enters the timeline,
/// recorder, autosave, MPE output or WAV export. Its IDs are the ones the
/// looper will use after Add, so even a sustained bow can change ownership
/// without a second attack. Everything here runs on the transport thread.
final class DuetMonitor {
    private(set) var token: UUID?
    private(set) var held = [Int: Hit]()
    private var events = [BeatEvent]()
    private var index = 0
    private var chase = true

    func stage(_ score: [BeatEvent], token: UUID, on ptr: OpaquePointer) {
        clear(on: ptr)
        events = score
        self.token = token
    }

    func advance(to position: Double, on ptr: OpaquePointer) {
        guard token != nil else { return }
        // On seek (or switching player in mid-phrase), skip over expired
        // attacks. Reconstruct only the voices actually sounding now.
        while index < events.count && events[index].beat <= position {
            var event = events[index]
            index += 1
            event.hit.id = -event.hit.id
            held[event.hit.id] = event.kind == .off ? nil : event.hit
            if !chase { perform(event, on: ptr) }
        }
        if chase {
            for id in held.keys.sorted() {
                if let hit = held[id] {
                    perform(BeatEvent(beat: position, kind: .on, hit: hit), on: ptr)
                }
            }
            chase = false
        }
    }

    // Pause, wrap and a MIDI seek all retain the same draft.
    func silence(on ptr: OpaquePointer) {
        guard token != nil else { return }
        for hit in held.values { perform(BeatEvent(beat: 0, kind: .off, hit: hit), on: ptr) }
        held.removeAll(keepingCapacity: true)
        index = 0
        chase = true
    }

    func clear(on ptr: OpaquePointer) {
        silence(on: ptr)
        token = nil
        events = []
    }

    func detach(_ draft: UUID?, on ptr: OpaquePointer) -> Set<Int> {
        guard let draft, token == draft else {
            clear(on: ptr)
            return []
        }
        let playing = Set(held.keys)
        held.removeAll()
        clear(on: ptr)
        return playing
    }
}
