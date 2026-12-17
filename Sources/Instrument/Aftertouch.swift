import Foundation

/// The second pressure range works directly from contact load. A player
/// can reach full volume at 65% and still have timbre left to play.
struct AftertouchCurve: Codable, Equatable {
    private var low = 0.50
    private var high = 0.86
    var depth = 1.0
    static let span = 0.08
    var start: Double {
        get { min(1 - Self.span, unit(low)) }
        set { low = min(unit(newValue), peak - Self.span) }
    }
    var peak: Double {
        get { min(1, max(start + Self.span, high)) }
        set { high = max(unit(newValue), start + Self.span) }
    }

    func amount(_ load: Double, deep: Double = 0) -> Double {
        // A soft shoulder at both ends lets the finger find the boundary
        // without a jump. Only the click owner receives stage pressure.
        let x = unit(max((load - start) / (peak - start), deep))
        return unit(depth) * x * x * (3 - 2 * x)
    }
}

/// One continuous envelope per contact, independent of the note's pitch,
/// velocity, slow bloom, other fingers and sensor update frequency.
struct AftertouchTracker {
    private var last: Double
    private var value = 0.0

    init(at time: Double) { last = time }

    mutating func follow(_ target: Double, at time: Double) -> Float {
        // A gap in sensor delivery mustn't turn a new press into an instant
        // step. The hand pipeline settles the envelope on stationary holds.
        let dt = min(0.032, max(0, time - last))
        last = max(last, time)
        guard dt > 0 else { return Float(value) }
        let tau = target > value ? 0.021 : 0.027
        value += (target - value) * -expm1(-dt / tau)
        if abs(value - target) < 0.0001 { value = target }
        return Float(value)
    }
}
