import Foundation

/// The trackpad has a single physical pressure switch. HandEngine assigns
/// it to one contact. Latch edges from the ordered performance events on the
/// main thread, after the audio has been submitted. A press and release can
/// both occur before the next displayed frame.
final class ClickFeedback {
    struct Impulse: Equatable {
        let stage: Int
        let x, y, start: Double
    }
    static let duration = 0.82
    static let limit = 6
    private(set) var impulses = [Impulse]()
    private(set) var stage = 0
    private var owner: Int?
    private var location = CGPoint.zero

    func consume(_ changes: [HandPipeline.Change], active: [Int: Hit]) {
        // A clocked note can carry the last finger's click colour. Only
        // the actual pressure transition gets a haptic ripple.
        for change in changes where !change.isArp {
            for event in change.events {
                let hit = event.hit
                let next = event.kind == .off ? 0 : hit.neural?.click?.stage ?? 0
                guard next != 0 || owner == hit.id else { continue }
                location = CGPoint(x: hit.x, y: hit.slide)
                transition(to: next, at: change.time)
                owner = next > 0 ? hit.id : nil
            }
        }
        // A pedal can sustain a note past lift with no note-off event.
        if let id = owner, !active.values.contains(where: { $0.id == id }) {
            transition(to: 0, at: changes.last?.time ?? ProcessInfo.processInfo.systemUptime)
            owner = nil
        }
    }

    private func transition(to next: Int, at time: Double) {
        guard next != stage else { return }
        if next > stage {
            for threshold in (stage + 1)...next {
                append(threshold, at: time, x: location.x, y: location.y)
            }
        } else {
            // Soft return, in the departing layer's color.
            append(-stage, at: time, x: location.x, y: location.y)
        }
        stage = next
    }

    /// Silent audition from the two labeled lights in Controls.
    func preview(_ stage: Int, at time: Double = ProcessInfo.processInfo.systemUptime) {
        append(stage, at: time, x: 0.5, y: 0.5)
    }

    private func append(_ stage: Int, at time: Double, x: Double, y: Double) {
        if impulses.count == Self.limit { impulses.removeFirst() }
        impulses.append(Impulse(stage: stage, x: x, y: y, start: time))
    }

    func light(_ threshold: Int, at time: Double) -> Double {
        if stage >= threshold { return 1 }
        guard let last = impulses.last(where: { $0.stage == threshold }) else { return 0 }
        return unit(1 - (time - last.start) / 0.36)
    }

    func isAnimating(at time: Double) -> Bool {
        guard let last = impulses.last else { return false }
        return time - last.start < Self.duration
    }

    // 14 fixed vectors + 26 contacts × 9 + count + 6 impulses = 4080 bytes.
    // Keep every frame within Metal's inline constant limit.
    func write(to data: inout [SIMD4<Float>], at time: Double) {
        impulses.removeAll { time - $0.start >= Self.duration }
        data.append(SIMD4(Float(impulses.count), 0, 0, 0))
        for p in impulses {
            data.append(SIMD4(Float(p.x), Float(1 - p.y), Float(max(0, time - p.start)), Float(p.stage)))
        }
        assert(data.count * MemoryLayout<SIMD4<Float>>.stride <= 4096)
    }
}
