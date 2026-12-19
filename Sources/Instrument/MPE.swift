import CoreMIDI
import Foundation

/// MIDI 1.0 MPE lower zone on a virtual source. A gesture has one channel
/// regardless of how many local synth layers are listening to it.
final class MPE {
    private var client = MIDIClientRef()
    private(set) var source = MIDIEndpointRef()
    private struct Member {
        let channel: Int
        let note: Int
        let accompaniment: Bool
        var bend = -1, timbre = -1, pressure = -1
    }
    private var members: [Int: Member] = [:]
    private var order: [Int] = []
    private var free = Array(1...15)
    private var words: [UInt32] = []
    private(set) var error: String?
    var active: Bool { source != 0 }

    func enable(_ flag: Bool) {
        error = nil
        guard active != flag else { return }
        if !flag {
            panic()
            MIDIEndpointDispose(source)
            source = 0
            return
        }
        var result: OSStatus = noErr
        if client == 0 {
            result = MIDIClientCreateWithBlock("InstruPad" as CFString, &client, nil)
        }
        if result == noErr {
            result = MIDISourceCreateWithProtocol(client, "InstruPad MPE" as CFString, ._1_0, &source)
        }
        if result != noErr {
            error = "Core MIDI could not open the MPE output (\(result))."
            return
        }
        configure()
    }

    func configure() {
        guard active else { return }
        // RPN 6, lower zone, 15 members. Then RPN 0, 48 semitones per member.
        for ch in 0...15 {
            for (cc, value) in [(101, 0), (100, ch == 0 ? 6 : 0), (6, ch == 0 ? 15 : 48), (101, 127), (100, 127)] {
                push(0xb0 | ch, cc, value)
            }
            flush()
        }
    }

    func begin(_ id: Int, pitch: Double, velocity: Double, pressure: Double, slide: Double, accompaniment: Bool = false) {
        guard active else { return }
        if members[id] != nil { end(id) }
        if free.isEmpty {
            if let spare = order.first(where: { members[$0]?.accompaniment == true }) {
                end(spare)
            } else if accompaniment {
                return
            } else if let first = order.first {
                end(first)
            }
        }
        let member = Member(channel: free.removeFirst(), note: min(127, max(0, Int(pitch.rounded()))),
                            accompaniment: accompaniment)
        order.append(id)
        members[id] = member
        expression(id, pitch: pitch, pressure: pressure, slide: slide)
        push(0x90 | member.channel, member.note, max(1, quantize(velocity)))
        flush()
    }

    func move(_ id: Int, pitch: Double, pressure: Double, slide: Double) {
        guard active else { return }
        expression(id, pitch: pitch, pressure: pressure, slide: slide)
        flush()
    }

    private func expression(_ id: Int, pitch: Double, pressure: Double, slide: Double) {
        guard var m = members[id] else { return }
        let bend = min(16383, max(0, Int((8192 + (pitch - Double(m.note)) * 8192 / 48).rounded())))
        let y = quantize(slide)
        let z = quantize(pressure)
        if m.bend != bend { push(0xe0 | m.channel, bend & 127, bend >> 7) }
        if m.timbre != y { push(0xb0 | m.channel, 74, y) }
        if m.pressure != z { push(0xd0 | m.channel, z, 0) }
        m.bend = bend
        m.timbre = y
        m.pressure = z
        members[id] = m
    }

    func end(_ id: Int) {
        guard let m = members.removeValue(forKey: id) else { return }
        order.removeAll { $0 == id }
        free.append(m.channel)
        push(0x80 | m.channel, m.note, 64)
        flush()
    }

    func panic() {
        guard active else { return }
        for id in order { end(id) }
        for ch in 0...15 { push(0xb0 | ch, 123, 0) }
        flush()
    }

    private func quantize(_ x: Double) -> Int { min(127, max(0, Int((x * 127).rounded()))) }

    private func push(_ status: Int, _ a: Int, _ b: Int) {
        words.append(0x2000_0000 | UInt32(status << 16 | a << 8 | b))
    }

    private func flush() {
        guard !words.isEmpty else { return }
        var list = MIDIEventList()
        withUnsafeMutablePointer(to: &list) { ptr in
            let packet = MIDIEventListInit(ptr, ._1_0)
            _ = MIDIEventListAdd(ptr, MemoryLayout<MIDIEventList>.size, packet, 0, words.count, words)
            _ = MIDIReceivedEventList(source, ptr)
        }
        words.removeAll(keepingCapacity: true)
    }

    deinit {
        enable(false)
        if client != 0 { MIDIClientDispose(client) }
    }
}

enum MPERoute: String, CaseIterable, Codable {
    case aftertouch = "Aftertouch"
    case slide = "Vertical slide"
    case neural = "Neural timbre"

    var detail: String {
        switch self {
        case .aftertouch: return "Lean into one note. Tune the range in C → Aftertouch."
        case .slide: return "Move up and down the pad."
        case .neural: return "Use the gesture model and motion LFO."
        }
    }

    var badge: String {
        switch self {
        case .aftertouch: return "AT"
        case .slide: return "Y"
        case .neural: return "NET"
        }
    }
}

extension Hit {
    func mpeExpression(route: MPERoute) -> (pressure: Double, timbre: Double) {
        if route == .aftertouch, let touch, let depth = neural?.aftertouch {
            // Expand the bottom of the calibrated range for 7-bit receivers.
            // The current pressure moves independently of the frozen note-on
            // velocity. CC74 still has travel when the volume curve tops out.
            return (touch.velocity, Double(depth))
        }
        return mpeExpression(useModel: route == .neural)
    }

    func mpeExpression(useModel: Bool) -> (pressure: Double, timbre: Double) {
        let level = touch?.level ?? pressure
        guard useModel, let c = neural?.color, c.mix > 0 else { return (level, slide) }
        let amount = Double(c.mix)
        // Energy modulates the played level. A light finger stays quiet even
        // at full neural depth or beside a much louder finger.
        let energy = touch == nil ? Double(c.energy) : level * (1 + 0.78 * (Double(c.energy) - 0.5))
        let pulse = 1 - 0.80 * Double(c.tremolo) * (1 - Double(c.pulse))
        let swell = amount * Double(c.motionPulse)
        let pressureGain = 1 + swell * (0.296 - 0.145 * swell)
        let focus = Double(c.focus) + 0.36 * Double(c.motionTone)
        return (
            unit((level + amount * (energy * pulse - level)) * pressureGain),
            unit(slide + amount * (focus - slide))
        )
    }
}
