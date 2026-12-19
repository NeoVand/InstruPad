import Foundation

/// A single calibration gesture. Input is the click owner's actual load,
/// before the current curve or any motion stabilization changes the level.
struct PressureSwell {
    enum Failure: Error, Equatable { case tooFast, tooNarrow, unstable }

    private var samples: [(time: Double, load: Double)] = []
    private var expired = false

    init() {}

    mutating func observe(_ input: Double, at time: Double) {
        guard !expired, time.isFinite, time >= 0, (0...1).contains(input) else { return }
        // No more than 100 observations per second. A stalled or abandoned
        // lesson must never accumulate unbounded history on the input path.
        if let last = samples.last {
            guard time - last.time >= 0.010 else { return }
            if time - samples[0].time > 30 {
                expired = true
                return
            }
        }
        samples.append((time, input))
    }

    func finish(at time: Double) -> Result<PressureCurve, Failure> {
        guard !expired, time.isFinite else { return .failure(.unstable) }
        guard let first = samples.first, let last = samples.last else { return .failure(.tooFast) }
        guard time >= last.time, time - first.time <= 30 else { return .failure(.unstable) }
        // Waiting to lift after a tap does not constitute a measured swell.
        let duration = last.time - first.time
        guard duration >= 0.55, samples.count >= 5 else { return .failure(.tooFast) }

        // Reject isolated spikes before resampling. Otherwise a single bad
        // sample immediately before a gap could look like a long firm hold.
        let filtered = samples.indices.map { i -> Double in
            let j = min(max(1, i), samples.count - 2)
            let a = samples[j - 1].load, b = samples[j].load, c = samples[j + 1].load
            return max(min(a, b), min(max(a, b), c))
        }
        // Equal wall time has equal weight even when the sensor emits a
        // burst around a click. Don't invent a ramp across sparse AppKit
        // callbacks where pressure stays fixed until the first force event.
        let rate = 60.0
        let count = Int((duration * rate).rounded())
        var trace = [Double]()
        trace.reserveCapacity(count + 1)
        var cursor = 0
        for tick in 0...count {
            let t = first.time + duration * Double(tick) / Double(count)
            while cursor + 1 < samples.count && samples[cursor + 1].time <= t { cursor += 1 }
            let a = filtered[cursor]
            if cursor + 1 < samples.count {
                let gap = samples[cursor + 1].time - samples[cursor].time
                let fraction = gap <= 0.18 ? unit((t - samples[cursor].time) / gap) : 0
                trace.append(a + (filtered[cursor + 1] - a) * fraction)
            } else {
                trace.append(a)
            }
        }

        // Skip the landing transient. Find the strongest sustained window,
        // not the last sample (usually a lift) or the absolute maximum.
        let opening = trace[2..<min(14, count / 4)].sorted()
        let light = opening[opening.count / 2]
        var firm = light
        for i in 6...count {
            let window = trace[(i - 6)...i].sorted()
            firm = max(firm, window[1])
        }
        let span = firm - light
        guard span + 1e-9 >= PressureCurve.span else {
            if let low = trace.min(), light - low >= PressureCurve.span { return .failure(.unstable) }
            return .failure(.tooNarrow)
        }

        // Permit a natural release of any length, but reject a second push
        // after a substantial retreat. Fine tremor should be harmless.
        let reversal = max(0.055, 0.24 * span)
        var peak = light, valley = light
        for z in trace.dropFirst(2) {
            if peak - valley > reversal && z - valley > reversal { return .failure(.unstable) }
            if z > peak { peak = z; valley = z }
            else { valley = min(valley, z) }
        }

        let low = light + 0.15 * span, high = light + 0.85 * span
        guard let start = trace.firstIndex(where: { $0 >= low }),
              let end = trace.firstIndex(where: { $0 >= high }),
              end >= 18 else { return .failure(.tooFast) }
        // Two long holds separated by a single jab don't tell us how to
        // respond through the middle. NSTouch is the exception: it reports
        // exactly 0.30 until the first pressure event, even on a slow swell.
        let fixedLanding = opening.allSatisfy { abs($0 - 0.30) < 0.0001 }
        guard end - start >= 6 || fixedLanding || samples.count < 10 else { return .failure(.tooFast) }
        let fullPoint = min(1, firm + 0.03 * span)
        let softPoint = min(fullPoint - PressureCurve.span, light + 0.01 * span)
        // Preserve the quiet linear toe of Gentle over a shorter range.
        // Its slope is proportional to 2^(4*sensitivity) / fullPoint.
        let gentle = PressureCurve.gentle
        var sensitivity = gentle.sensitivity + 0.25 * log2(min(1, fullPoint / gentle.fullPoint))
        if end - start >= 17, samples.lazy.filter({ $0.load > low && $0.load < high }).prefix(4).count == 4 {
            // A late-building swell benefits from slightly more response
            // in the middle. A fast early rise benefits from the opposite.
            let middle = (start + end) / 2
            let center = trace[(middle - 2)...(middle + 2)].sorted()[2]
            let travel = (center - light) / span
            sensitivity += max(-0.075, min(0.075, 0.8 * (0.5 - travel)))
        }
        return .success(PressureCurve(light: softPoint, full: fullPoint,
                                      sensitivity: min(0.60, max(0.30, sensitivity))))
    }
}
