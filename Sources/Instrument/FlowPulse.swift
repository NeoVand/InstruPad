import Foundation

/// Stable phase reference for the players that join a latched Duet.
/// An unlatched attack estimate stays private until the player commits it.
struct LatchedBeat: Equatable {
    let bpm: Double
    let origin: Double

    var transport: FlowTransport { FlowTransport(bpm: Int(bpm.rounded()), anchor: origin) }

    func meter(at time: Double) -> FlowMeter {
        FlowMeter(bpm: bpm, beat: (time - origin) * bpm / 60, time: time, running: true, grid: self)
    }
}

/// A free-running clock steered by attacks. The player's notes never wait
/// for the estimate. Only future accompaniment reads this clock.
struct FlowPulse {
    private struct Attack {
        let time: Double
        var beat: Double
    }

    private struct Fit {
        let start: Int
        let beats: Double
        let grid: Double
        let score: Double
    }

    private var anchor: Double?
    private var phase = 0.0
    private var correction = 0.0
    private var lastStrike: Double?
    private var history = [Attack]()
    private(set) var bpm = 96.0
    private(set) var confidence = 0.0

    // Once frozen, phase is a constant offset and no correction is due.
    // Using this fixed origin avoids re-rounding it at each contact frame.
    var grid: LatchedBeat? {
        guard let anchor, correction == 0 else { return nil }
        return LatchedBeat(bpm: bpm, origin: anchor - phase * 60 / bpm)
    }

    func beat(at time: Double) -> Double {
        guard let anchor else { return 0 }
        let elapsed = (time - anchor) * bpm / 60
        // Pay back phase error over the following beat. Even when the
        // player drags, the clock can't step backward or repeat a tick.
        return phase + elapsed + correction * min(1, max(0, elapsed))
    }

    mutating func setTempo(_ bpm: Int, at time: Double) {
        freeze(at: time)
        self.bpm = Double(min(200, max(40, bpm)))
    }

    /// Retain the exact (possibly fractional) learned tempo and beat when
    /// latching mid-phrase. Drop any remaining tug from earlier attacks.
    mutating func freeze(at time: Double) {
        phase = beat(at: time)
        anchor = time
        lastStrike = nil
        history.removeAll(keepingCapacity: true)
        confidence = 0
        correction = 0
    }

    mutating func strike(at time: Double, bpm seed: Int) {
        guard time.isFinite else { return }
        if anchor == nil { setTempo(seed, at: time) }
        // Compare with every crossing, including ignored ones. Otherwise
        // a slide turns into a perfectly regular train at half its speed.
        let gap = time - (lastStrike ?? -.infinity)
        guard gap > 0 else { return }
        lastStrike = time
        guard gap >= 0.09, gap * bpm / 60 >= 0.30 else { return }
        let position = beat(at: time)
        if let last = history.last, (time - last.time) * bpm / 60 > 4.25 {
            history.removeAll(keepingCapacity: true)
            confidence = 0
        }
        if history.count == 7 { history.removeFirst() }
        history.append(Attack(time: time, beat: (4 * position).rounded() / 4))

        // Dotted eighths and swung notes can also fit a train of quicker
        // taps. Require at least three intervals of evidence before moving.
        guard let fit = fit() else {
            confidence *= 0.95
            return
        }
        let count = history.count - 1 - fit.start
        let target = history[fit.start].beat + fit.beats
        let elapsed = time - history[fit.start].time
        let estimate = min(200, max(40, 60 * fit.beats / elapsed))
        confidence = max(confidence * 0.95, min(1, Double(count) / 5))

        // Reinterpret the preceding attacks too. This retains the downbeat
        // through a tempo change even if the old clock is now a beat away.
        for i in (fit.start + 1)..<history.count {
            let distance = (time - history[i].time) * fit.beats / elapsed
            history[i].beat = target - (fit.grid * distance).rounded() / fit.grid
        }
        let gain = abs(estimate - bpm) > 0.1 * bpm ? 0.75 : 0.52
        bpm += gain * (estimate - bpm)
        phase = position
        anchor = time
        correction = min(0.16, max(-0.16, 0.65 * (target - position)))
    }

    /// Prefer an explicit train of taps for large changes. A syncopated
    /// phrase can refine the current tempo on a finer grid, never replace
    /// it outright. Judge the timing of each onset against the entire span
    /// so the player's early and late strokes don't accumulate.
    private func fit() -> Fit? {
        guard history.count >= 4, let last = history.last else { return nil }
        var best: Fit?
        // Subdivisions per beat. First test a regular pulse of quarters
        // and eighths. Otherwise try sixteenths and triplets, including
        // skipped beats. At most six intervals, independent of play time.
        for grid in [2.0, 4.0, 3.0] {
            var beats = 0.0
            for i in (0..<(history.count - 1)).reversed() {
                let distance = (history[i + 1].time - history[i].time) * bpm / 60
                if grid == 2 {
                    guard (0.35..<1.42).contains(distance) else { break }
                    beats += distance < 0.68 ? 0.5 : 1
                } else {
                    beats += (grid * distance).rounded() / grid
                }
                guard history.count - 1 - i >= 3, beats >= 3 else { continue }
                let duration = last.time - history[i].time
                // On a finer grid, one rounded interval can be off by a
                // subdivision. Let the intermediate attacks decide.
                let offsets = grid == 2 ? 0 : 1
                for offset in -offsets...offsets {
                    let span = beats + Double(offset) / grid
                    let rate = span / duration
                    let shift = abs(rate * 60 / bpm - 1)
                    // Once established, allow small changes from mixed
                    // rhythms. Require a bar of taps to move farther.
                    if shift > (confidence > 0.6 ? 0.027 : 0.08) {
                        guard grid == 2, confidence < 0.75 || beats >= 4 else { continue }
                    }
                    var error = 0.0
                    for j in (i + 1)..<(history.count - 1) {
                        let delta = (last.time - history[j].time) * rate
                        error = max(error, abs(delta - (delta * grid).rounded() / grid))
                    }
                    guard error <= (grid == 2 ? 0.07 : 0.099) else { continue }
                    // Prefer a longer phrase that explains the strokes
                    // with less rubato and a smaller tempo adjustment.
                    let score = error + shift * 0.45 + 0.025 * Double(i)
                    if let best, best.score <= score { continue }
                    best = Fit(start: i, beats: span, grid: grid, score: score)
                }
            }
            if grid == 2 && best != nil { break }
        }
        return best
    }
}
