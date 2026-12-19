import Foundation

struct PracticeCue: Equatable {
    let lane: Int
    let upper: Bool
    let until: Double
    let pressure: Double
}

/// Index the original pad performance once. Each finger has its own timeline
/// of pressure and pitch, but only new gestures and lane crossings get a
/// countdown. Seeking doesn't need to replay any of the preceding gestures.
struct PracticeLine {
    private struct Point {
        let beat: Double
        let pitch: Double
        let pressure: Double
        let upper: Bool
        let source: Keymap
        var end = Double.infinity
    }

    private let length: Double
    private var fingers = [[Point]]()
    private var attacks = [Point]()
    var isEmpty: Bool { attacks.isEmpty }

    init(events: [BeatEvent], beats: Int) {
        length = Double(beats)
        guard beats > 0 else { return }
        // A validated take is already in beat order. Reuse each of the ten
        // slots after lift, even if every new tap gets a fresh gesture ID.
        var slots = [Int: Int]()
        var free = [Int]()
        var attackedAt = [Double](repeating: -.infinity, count: 10)
        for event in events {
            let hit = event.hit
            guard (0...length).contains(event.beat) else { continue }
            if event.kind == .off {
                guard let i = slots.removeValue(forKey: hit.id) else { continue }
                let last = fingers[i].count - 1
                // A tap and lift can land in the same audio callback.
                // Keep that strike visible briefly, never across a wrap.
                let simultaneous = attackedAt[i] == event.beat
                fingers[i][last].end = simultaneous ? min(length, event.beat + 1.0 / 16) : event.beat
                free.append(i)
                continue
            }
            guard event.beat < length, hit.pitch.isFinite, hit.flowPart == nil,
                  hit.arpeggiated != true, hit.playbackInput == .pad else { continue }
            if event.kind == .on, slots[hit.id] == nil {
                if let i = free.popLast() {
                    slots[hit.id] = i
                } else {
                    guard fingers.count < attackedAt.count else { continue }
                    slots[hit.id] = fingers.count
                    fingers.append([])
                }
            }
            guard let i = slots[hit.id] else { continue }
            let point = Point(beat: event.beat, pitch: hit.pitch, pressure: unit(hit.pressure),
                              upper: hit.upperRow == true, source: hit.source ?? Keymap(scale: .major, mode: .glide))
            if event.startsNote || Self.crossed(from: fingers[i].last, to: point) {
                attackedAt[i] = event.beat
                attacks.append(point)
            }
            fingers[i].append(point)
        }
    }

    private static func crossed(from old: Point?, to new: Point) -> Bool {
        guard let old else { return true }
        if old.upper != new.upper { return true }
        guard old.pitch != new.pitch else { return false }
        // A continuous glide may have hundreds of intermediate pitches.
        let pitches = lanes(new.source)
        let shift = new.upper ? 12.0 : 0
        return nearest(old.pitch - shift, pitches) != nearest(new.pitch - shift, pitches)
    }

    private static func lanes(_ map: Keymap) -> [Double] {
        (0..<map.count).map { Double(map.pitch($0)) }
    }

    private static func nearest(_ pitch: Double, _ pitches: [Double]) -> Int? {
        guard pitch >= pitches[0] - 0.5, pitch <= pitches[pitches.count - 1] + 0.5 else { return nil }
        return pitches.indices.min { abs(pitches[$0] - pitch) < abs(pitches[$1] - pitch) }
    }

    private static func after(_ beat: Double, in points: [Point]) -> Int {
        var left = 0, right = points.count
        while left < right {
            let middle = (left + right) / 2
            if points[middle].beat <= beat { left = middle + 1 } else { right = middle }
        }
        return left
    }

    func cues(at beat: Double, map: Keymap, split: Bool) -> [PracticeCue] {
        guard !isEmpty, beat.isFinite else { return [] }
        let phase = beat.truncatingRemainder(dividingBy: length)
        let now = phase < 0 ? phase + length : phase
        let pitches = Self.lanes(map)
        var result = [PracticeCue]()

        func add(_ point: Point, until: Double) {
            // Match Looper.resolve, using the anchored note before stretch
            // or vibrato. A pull can carry the finger several lanes away.
            let pitch = map.adapt(point.pitch, from: point.source)
            let low = Self.nearest(pitch, pitches)
            let high = split ? Self.nearest(pitch - 12, pitches) : nil
            let upper = high != nil && (point.upper || low == nil)
            guard let lane = upper ? high : low else { return }
            let cue = PracticeCue(lane: lane, upper: upper, until: until, pressure: point.pressure)
            if let i = result.firstIndex(where: { $0.lane == lane && $0.upper == upper && $0.until == until }) {
                if cue.pressure > result[i].pressure { result[i] = cue }
            } else {
                result.append(cue)
            }
        }

        for finger in fingers {
            let i = Self.after(now, in: finger) - 1
            if i >= 0 && now < finger[i].end { add(finger[i], until: 0) }
        }
        // Active fingers take priority. Bound the search as well as the
        // drawing work if a new octave puts an entire passage out of reach.
        let first = Self.after(now, in: attacks)
        for i in first..<(first + min(48, attacks.count)) {
            let next = attacks[i % attacks.count]
            let until = next.beat + (i >= attacks.count ? length : 0) - now
            if until > 1 || result.count >= 12 { break }
            if until > 0 { add(next, until: until) }
        }
        return result
    }
}
