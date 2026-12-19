import CoreMIDI
import Foundation

/// Owns one direction and one endpoint. The serial queue is the only writer
/// of the clock timer and pulse count. Incoming notes never enter this path.
final class ClockWire {
    private let queue = DispatchQueue(label: "music.instrupad.midi-clock", qos: .userInteractive)
    private var client = MIDIClientRef()
    private var port = MIDIPortRef()
    private var virtual = MIDIEndpointRef()
    private var device = MIDIEndpointRef()
    private var timer: DispatchSourceTimer?
    private var sender = ClockSender()
    private var failed: ((OSStatus) -> Void)?
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    func open(_ route: ClockRoute,
              receive: @escaping (ClockMessage.Event) -> Void,
              failed: @escaping (OSStatus) -> Void) -> OSStatus {
        let name = ClockPort.virtual.title as CFString
        var result = MIDIClientCreateWithBlock(name, &client, nil)
        guard result == noErr else { return result }
        switch route {
        case .off: return noErr
        case .follow(let source):
            let listener: MIDIReceiveBlock = { events, _ in
                // A DAW may submit an entire future buffer at once. Schedule
                // equal-time commands together so Continue can never overtake
                // its song position, nor a first clock overtake Start.
                let messages = ClockMessage.decode(events)
                let now = ProcessInfo.processInfo.systemUptime
                let submitted = DispatchTime.now()
                var first = 0
                while first < messages.count {
                    let time = messages[first].time
                    var end = first + 1
                    while end < messages.count && messages[end].time == time { end += 1 }
                    let packet = messages[first..<end]
                    let delay = time - now
                    if delay > 0 {
                        DispatchQueue.main.asyncAfter(deadline: submitted + delay) { packet.forEach(receive) }
                    } else {
                        DispatchQueue.main.async { packet.forEach(receive) }
                    }
                    first = end
                }
            }
            if source.id == 0 {
                return MIDIDestinationCreateWithProtocol(client, name, ._1_0, &virtual, listener)
            }
            result = MIDIInputPortCreateWithProtocol(client, name, ._1_0, &port, listener)
            guard result == noErr else { return result }
            return MIDIPortConnectSource(port, source.id, nil)
        case .send(let destination):
            self.failed = failed
            device = destination.id
            if device == 0 {
                return MIDISourceCreateWithProtocol(client, name, ._1_0, &virtual)
            }
            return MIDIOutputPortCreate(client, name, &port)
        }
    }

    func change(_ transport: FlowTransport) {
        queue.sync {
            let initial = sender.change(transport, at: now)
            send(initial)
            schedule()
        }
    }

    private func schedule() {
        guard let deadline = sender.deadline else {
            timer?.cancel()
            timer = nil
            return
        }
        if timer == nil {
            let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
            t.setEventHandler { [weak self] in
                guard let self else { return }
                let messages = self.sender.advance(at: self.now)
                self.send(messages)
                self.schedule()
            }
            timer = t
            t.resume()
        }
        timer?.schedule(deadline: .now() + max(0, deadline - now), leeway: .microseconds(100))
    }

    private func send(_ messages: [ClockMessage]) {
        guard !messages.isEmpty, let failed else { return }
        var list = MIDIEventList()
        let words = messages.map(\.word)
        let result = withUnsafeMutablePointer(to: &list) { ptr in
            let packet = MIDIEventListInit(ptr, ._1_0)
            _ = MIDIEventListAdd(ptr, MemoryLayout<MIDIEventList>.size, packet, 0, words.count, words)
            if virtual != 0 { return MIDIReceivedEventList(virtual, ptr) }
            return MIDISendEventList(port, device, ptr)
        }
        if result != noErr {
            self.failed = nil
            DispatchQueue.main.async { failed(result) }
        }
    }

    func finish() {
        queue.sync {
            timer?.cancel()
            timer = nil
            if sender.deadline != nil { send([.stop]) }
            sender = ClockSender()
        }
    }

    deinit {
        if virtual != 0 { MIDIEndpointDispose(virtual) }
        if port != 0 { MIDIPortDispose(port) }
        if client != 0 { MIDIClientDispose(client) }
    }
}
