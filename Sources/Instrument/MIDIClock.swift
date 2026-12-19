import CoreMIDI
import Foundation
import Observation

// MIDI clock and transport are system messages, independent of the channels
// and the virtual endpoint used for the performer's MPE notes.
enum ClockMessage: Equatable {
    case start, resume, stop, tick, position(Int)

    var word: UInt32 {
        switch self {
        case .start: return 0x10FA_0000
        case .resume: return 0x10FB_0000
        case .stop: return 0x10FC_0000
        case .tick: return 0x10F8_0000
        case .position(let sixteenths):
            return 0x10F2_0000 | UInt32((sixteenths & 127) << 8 | (sixteenths >> 7) & 127)
        }
    }

    struct Event {
        let message: ClockMessage
        let time: Double
    }

    /// Walk each packet's words directly. Core MIDI's visitor can omit
    /// single-byte realtime messages. Skip complete multibyte UMPs so that
    /// a payload word inside SysEx or a MIDI 2 note is never a clock tick.
    static func decode(_ list: UnsafePointer<MIDIEventList>) -> [Event] {
        var events = [Event]()
        let now = ProcessInfo.processInfo.systemUptime
        let host = mach_absolute_time()
        for packet in list.unsafeSequence() {
            let stamp = packet.pointee.timeStamp
            let time = stamp == 0 ? now : now + Double(Int64(bitPattern: stamp &- host)) * tickSeconds
            let words = packet.words()
            var i = 0
            while i < words.count {
                let word = words[i]
                let type = Int(word >> 28)
                i += size[type]
                guard type == 1 else { continue }
                let message: ClockMessage
                switch (word >> 16) & 0xff {
                case 0xfa: message = .start
                case 0xfb: message = .resume
                case 0xfc, 0xff: message = .stop
                case 0xf8: message = .tick
                case 0xf2: message = .position(Int((word >> 8) & 127 | (word & 127) << 7))
                default: continue
                }
                events.append(Event(message: message, time: time))
            }
        }
        return events
    }

    // UMP message widths in words, indexed by the high nibble (0...F).
    private static let size = [1, 1, 1, 2, 2, 4, 1, 1, 2, 2, 2, 3, 3, 4, 4, 4]

    private static let tickSeconds: Double = {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return Double(timebase.numer) / Double(timebase.denom) * 1e-9
    }()
}

struct ClockBeat: Equatable {
    var position: Double
    var time: Double
    var bpm: Double
    var seek: Bool
}

/// Incoming idle clocks can establish tempo but must never start playback.
/// Start and Continue take effect on the next F8. Song positions are in
/// sixteenths, so advancing one song-position unit consumes six clocks.
struct ClockFollower {
    enum Action: Equatable {
        case beat(ClockBeat), stop, lost
    }
    static let timeout = 0.5
    private(set) var playing = false
    private var seek = false
    private var pulse = 0
    private var lastTick: Double?
    private var lastMessage: Double?
    private var period: Double?
    private var window = [Double]()

    mutating func accept(_ message: ClockMessage, at time: Double, fallback: Int) -> Action? {
        guard time.isFinite else { return nil }
        switch message {
        case .start, .resume:
            if message == .start { pulse = 0 }
            playing = true
            seek = true
            lastMessage = time
        case .position(let sixteenths):
            pulse = (sixteenths & 0x3fff) * 6
            seek = true
        case .stop:
            guard playing else { return nil }
            playing = false
            return .stop
        case .tick:
            if let lost = expire(at: time) { return lost }
            if let prior = lastTick, time > prior {
                let interval = time - prior
                if interval > Self.timeout {
                    period = nil
                    window.removeAll()
                } else if (0.007...0.15).contains(interval) {
                    // Estimate over a sixteenth to reject sub-millisecond
                    // USB jitter. Catch tempo changes in a single window.
                    if window.count == 6 { window.removeFirst() }
                    window.append(interval)
                    let observed = window.reduce(0, +) / Double(window.count)
                    if let old = period, abs(old - observed) < old * 0.07 {
                        period = old + 0.22 * (observed - old)
                    } else { period = observed }
                }
            }
            lastTick = time
            guard playing else { return nil }
            lastMessage = time
            defer { pulse += 1 }
            guard seek || pulse == 1 || pulse.isMultiple(of: 6) else { return nil }
            let bpm = period.map { min(300, max(20, 60 / (24 * $0))) } ?? Double(fallback)
            defer { seek = false }
            return .beat(ClockBeat(position: Double(pulse) / 24, time: time, bpm: bpm, seek: seek))
        }
        return nil
    }

    mutating func expire(at time: Double) -> Action? {
        guard playing, let lastMessage, time - lastMessage >= Self.timeout else { return nil }
        playing = false
        lastTick = nil
        period = nil
        window.removeAll()
        return .lost
    }
}

/// Absolute pulse deadlines prevent cumulative drift or a tempo change
/// retriggering Start. A newly connected device joins on a sixteenth.
struct ClockSender {
    private var anchor: Double?
    private var interval = 0.0
    private var next = 0
    var deadline: Double? { anchor.map { $0 + interval * Double(next) } }

    mutating func change(_ transport: FlowTransport, at time: Double) -> [ClockMessage] {
        let wasPlaying = anchor != nil
        anchor = transport.anchor
        guard let origin = anchor else { return wasPlaying ? [.stop] : [] }
        interval = 60 / Double(max(1, transport.bpm)) / 24
        if wasPlaying { return advance(at: time) }
        if time - origin < interval {
            next = 0
            return [.start] + advance(at: time)
        }
        let position = Int(ceil((time - origin) / (interval * 6)))
        next = position * 6
        return [.position(position), .resume] + advance(at: time)
    }

    mutating func advance(at time: Double) -> [ClockMessage] {
        guard let due = deadline, time >= due, let anchor else { return [] }
        // A suspended Mac must not burst stale ticks into an instrument.
        if time - due > interval * 2 {
            let position = Int(ceil((time - anchor) / (interval * 6)))
            next = position * 6
            return [.stop, .position(position), .resume]
        }
        next += 1
        return [.tick]
    }
}

struct ClockPort: Identifiable, Equatable {
    let id: MIDIEndpointRef
    let title: String
    static let virtual = ClockPort(id: 0, title: "InstruPad Clock")
}

enum ClockRoute: Equatable {
    case off, send(ClockPort), follow(ClockPort)
    var follows: Bool { if case .follow = self { return true }; return false }
}

/// No MIDI clients, connections, or timers exist until explicitly selected.
@Observable final class MIDIClock {
    private(set) var route: ClockRoute = .off
    private(set) var status = "Off"
    private(set) var inputs = [ClockPort]()
    private(set) var outputs = [ClockPort]()
    @ObservationIgnored var onBeat: (ClockBeat) -> Void = { _ in }
    @ObservationIgnored var onFollow: (Bool) -> Void = { _ in }
    @ObservationIgnored var onStop: () -> Void = {}
    @ObservationIgnored var onError: (String) -> Void = { _ in }
    @ObservationIgnored private var wire: ClockWire?
    @ObservationIgnored private var follower = ClockFollower()
    @ObservationIgnored private var transport = FlowTransport()
    @ObservationIgnored private var watch: DispatchSourceTimer?
    @ObservationIgnored private var generation = 0
    var following: Bool { follower.playing }

    func cancelFollow() {
        guard follower.playing else { return }
        _ = follower.accept(.stop, at: ProcessInfo.processInfo.systemUptime, fallback: transport.bpm)
        status = "Waiting for Start"
    }

    func scan() {
        func port(_ id: MIDIEndpointRef) -> ClockPort? {
            var name: Unmanaged<CFString>?
            guard id != 0, MIDIObjectGetStringProperty(id, kMIDIPropertyDisplayName, &name) == noErr,
                  let name else { return nil }
            let label = name.takeRetainedValue() as String
            guard !label.contains("InstruPad Clock"), !label.contains("InstruPad MPE") else { return nil }
            return ClockPort(id: id, title: label)
        }
        inputs = (0..<MIDIGetNumberOfSources()).compactMap { port(MIDIGetSource($0)) }
        outputs = (0..<MIDIGetNumberOfDestinations()).compactMap { port(MIDIGetDestination($0)) }
    }

    func select(_ next: ClockRoute, transport: FlowTransport) {
        guard next != route else { return }
        let wasFollowing = route.follows
        defer { if wasFollowing != route.follows { onFollow(route.follows) } }
        generation += 1
        wire?.finish()
        wire = nil
        watch?.cancel()
        watch = nil
        let owned = follower.playing
        follower = ClockFollower()
        route = .off
        status = "Off"
        if owned { onStop() }
        guard next != .off else { return }
        self.transport = owned ? FlowTransport(bpm: transport.bpm) : transport
        let channel = ClockWire()
        let token = generation
        let result = channel.open(next, receive: { [weak self] event in
            guard let self, self.generation == token else { return }
            self.receive(event)
        }, failed: { [weak self] code in
            guard let self, self.generation == token else { return }
            self.select(.off, transport: self.transport)
            self.onError("MIDI clock output disconnected (\(code)).")
        })
        guard result == noErr else {
            onError("Core MIDI could not connect to the clock port (\(result)).")
            return
        }
        wire = channel
        route = next
        if next.follows {
            status = "Waiting for Start"
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now() + 0.1, repeating: 0.1, leeway: .milliseconds(10))
            timer.setEventHandler { [weak self] in
                guard let self else { return }
                self.apply(self.follower.expire(at: ProcessInfo.processInfo.systemUptime))
            }
            watch = timer
            timer.resume()
        } else {
            changed(self.transport)
        }
    }

    func changed(_ new: FlowTransport) {
        let stopped = transport.anchor != nil && new.anchor == nil
        transport = new
        if case .send = route {
            wire?.change(new)
            status = new.anchor == nil ? "Ready to send" : "Sending · \(new.bpm) BPM"
        } else if stopped && follower.playing {
            // Local Stop, Panic or undo takes precedence over incoming F8s.
            cancelFollow()
        }
    }

    private func receive(_ event: ClockMessage.Event) {
        apply(follower.accept(event.message, at: event.time, fallback: transport.bpm))
    }

    private func apply(_ action: ClockFollower.Action?) {
        switch action {
        case .beat(let beat):
            let text = "Following · \(Int(beat.bpm.rounded())) BPM"
            if text != status { status = text }
            onBeat(beat)
        case .stop, .lost:
            status = action == .lost ? "Clock lost · waiting for Start" : "Waiting for Start"
            onStop()
        case .none: break
        }
    }

    deinit {
        watch?.cancel()
        wire?.finish()
    }
}
