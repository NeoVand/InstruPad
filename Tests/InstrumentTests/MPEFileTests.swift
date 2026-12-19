import XCTest

@testable import Instrument

/// Capture the packets in memory. None of these tests creates a Core MIDI
/// client, endpoint, port, transport, or connection to a physical device.
final class MPEFileTests: XCTestCase {
    private func hit(_ pitch: Double, id: Int = 42, part: FlowPart? = nil,
                     pressure: Double = 0.5, slide: Double = 0.25) -> Hit {
        Hit(id: id, pitch: pitch, velocity: 0.92, pressure: pressure, slide: slide, x: 0.5,
            layers: Scene.silk.layers, source: Keymap(), input: .keys, flowPart: part)
    }

    private func gate(_ pitch: Double, at tick: Int = 0, until end: Int = 120, part: FlowPart? = nil,
                      moves: [MIDIMove] = []) -> MIDINote {
        MIDINote(start: tick, end: end, hit: hit(pitch, part: part), velocity: 0.375, moves: moves, take: 0)
    }

    private func bytes(_ messages: [SMFMessage], at tick: Int) -> [[UInt8]] {
        messages.filter { $0.tick == tick }.map(\.bytes)
    }

    private func checkGates(_ messages: [SMFMessage], file: StaticString = #filePath, line: UInt = #line) {
        var active = [UInt8: UInt8]()
        var last = -1, lastAttack = -1
        for message in messages {
            let tick = message.tick, data = message.bytes
            XCTAssertGreaterThanOrEqual(tick, last, file: file, line: line)
            last = tick
            let status = data[0] & 0xf0, channel = data[0] & 15
            XCTAssertEqual(data.count, status == 0xd0 ? 2 : 3, file: file, line: line)
            XCTAssertTrue(data.dropFirst().allSatisfy { $0 <= 127 }, file: file, line: line)
            switch status {
            case 0x90:
                lastAttack = tick
                XCTAssertNotEqual(channel, 0, file: file, line: line)
                XCTAssertNil(active[channel], file: file, line: line)
                XCTAssertGreaterThan(data[2], 0, file: file, line: line)
                active[channel] = data[1]
            case 0x80:
                XCTAssertLessThan(lastAttack, tick, "All releases precede attacks", file: file, line: line)
                XCTAssertEqual(active.removeValue(forKey: channel), data[1], file: file, line: line)
            case 0xb0, 0xd0, 0xe0: break
            default: XCTFail("Unexpected message", file: file, line: line)
            }
        }
        XCTAssertTrue(active.isEmpty, file: file, line: line)
    }

    func testLowerZoneRPNScaledVelocityFractionalPitchAndBendLimits() throws {
        let moves = [
            MIDIMove(tick: 8, hit: hit(60.25001, pressure: 0.5001, slide: 0.2501)),
            MIDIMove(tick: 12, hit: hit(61.5, pressure: 0, slide: 1)),
            MIDIMove(tick: 13, hit: hit(160, pressure: 0, slide: 1)),
            MIDIMove(tick: 14, hit: hit(-20, pressure: 0, slide: 1)),
        ]
        let messages = MPEFile.messages([gate(60.25, at: 7, moves: moves)], route: .slide)
        let configuration = bytes(messages, at: 0)
        XCTAssertEqual(configuration.count, 80)
        for ch in 0...15 {
            let status = UInt8(0xb0 | ch)
            XCTAssertEqual(configuration.filter { $0[0] == status },
                           [[status, 101, 0], [status, 100, ch == 0 ? 6 : 0],
                            [status, 6, ch == 0 ? 15 : 48], [status, 101, 127], [status, 100, 127]])
        }
        XCTAssertEqual(bytes(messages, at: 7),
                       [[0xe1, 43, 64], [0xb1, 74, 32], [0xd1, 64], [0x91, 60, 48]])
        XCTAssertTrue(bytes(messages, at: 8).isEmpty, "Suppress duplicate quantized expression")
        XCTAssertEqual(bytes(messages, at: 12), [[0xe1, 0, 66], [0xb1, 74, 127], [0xd1, 0]])
        XCTAssertEqual(bytes(messages, at: 13), [[0xe1, 127, 127]])
        XCTAssertEqual(bytes(messages, at: 14), [[0xe1, 0, 0]])
        XCTAssertEqual(bytes(messages, at: 120), [[0x81, 60, 64]])
        checkGates(messages)
        _ = try MIDIWriter.encode([SMFTrack(name: "MPE", messages: messages)], bpm: 120, beats: 4)
    }

    func testSameGestureAsLiveForEveryPressureRouteIncludingDeepPull() throws {
        var hand = HandEngine()
        var trace = [Hit]()
        for i in 0...80 {
            let t = Double(i) / 80
            let finger = PadFinger(id: 3, x: 0.31, y: 0.9 - 0.65 * t, pressure: 0.22 + 0.73 * t)
            _ = hand.frame([finger], at: Double(i) / 120)
            var h = try XCTUnwrap(hand.active[3])
            if i > 40 { h.neural?.stretchCents = Float(i - 40) * 6 }
            trace.append(h)
        }
        let first = try XCTUnwrap(trace.first)
        let moves = trace.indices.dropFirst().map { MIDIMove(tick: $0 * 8, hit: trace[$0]) }
        let note = MIDINote(start: 0, end: 700, hit: first, velocity: 0.7, moves: moves, take: 1)
        var routes = Set<[UInt8]>()
        for route in MPERoute.allCases {
            var live = MPEEncoder()
            var expected = [SMFMessage]()
            var tick = 0
            func capture(_ packet: [UInt32]) {
                for word in packet {
                    let bytes = withUnsafeBytes(of: word.bigEndian) { Array($0) }
                    XCTAssertEqual(bytes[0], 0x20)
                    let width = bytes[1] & 0xf0 == 0xd0 ? 2 : 3
                    expected.append(SMFMessage(tick: tick, bytes: Array(bytes[1...width])))
                }
            }
            live.configure(send: capture)
            let opening = first.mpeExpression(route: route)
            live.begin(first.id, pitch: first.soundingPitch, velocity: 0.7,
                       pressure: opening.pressure, slide: opening.timbre, send: capture)
            for move in moves {
                tick = move.tick
                let v = move.hit.mpeExpression(route: route)
                live.move(first.id, pitch: move.hit.soundingPitch, pressure: v.pressure, slide: v.timbre, send: capture)
            }
            tick = note.end
            live.end(first.id, send: capture)
            let file = MPEFile.messages([note], route: route)
            XCTAssertTrue(file.elementsEqual(expected), "Unexpected difference for \(route)")
            XCTAssertTrue(file.contains { $0.tick > 320 && $0.bytes[0] == 0xe1 })
            routes.insert(file.flatMap(\.bytes))
        }
        XCTAssertEqual(routes.count, MPERoute.allCases.count)
    }

    func testSameFingerCanOwnOverlappingQuantizedGatesEvenAcrossTakes() {
        let short = gate(60, until: 1, moves: [MIDIMove(tick: 1, hit: hit(79, pressure: 1))])
        let longer = gate(60, until: 4, moves: [MIDIMove(tick: 1, hit: hit(60, pressure: 1))])
        let next = MIDINote(start: 1, end: 2, hit: hit(62), velocity: 1, moves: [], take: 1)
        let m = MPEFile.messages([short, longer, next], route: .slide)
        XCTAssertEqual(bytes(m, at: 1), [[0x81, 60, 64], [0xe3, 0, 64], [0xb3, 74, 32],
                                        [0xd3, 64], [0x93, 62, 127], [0xd2, 127]])
        XCTAssertEqual(bytes(m, at: 2), [[0x83, 62, 64]])
        XCTAssertEqual(bytes(m, at: 4), [[0x82, 60, 64]])
        checkGates(m)
    }

    func testAFullZoneStealsAccompanimentFirstAndIgnoresLateExpressionAndReleases() {
        let late = [MIDIMove(tick: 22, hit: hit(95, pressure: 1))]
        var notes = [gate(60, until: 30, moves: late), gate(41, until: 40, part: .bass, moves: late)]
        notes += (0..<13).map { gate(Double(61 + $0)) }
        notes.append(gate(75, at: 20))
        notes.append(gate(76, at: 20))
        notes.append(gate(36, at: 21, part: .reply))
        let m = MPEFile.messages(notes, route: .slide)
        let replace = bytes(m, at: 20)
        XCTAssertEqual(Array(replace.prefix(2)), [[0x82, 41, 64], [0x81, 60, 64]])
        XCTAssertEqual(replace.filter { $0[0] & 0xf0 == 0x90 }, [[0x92, 75, 48], [0x91, 76, 48]])
        XCTAssertEqual(replace.filter { $0[0] & 0xf0 == 0xd0 }.count, 2, "A reused channel needs fresh expression")
        for tick in [21, 22, 30, 40] { XCTAssertTrue(bytes(m, at: tick).isEmpty) }
        checkGates(m)
    }

    func testOversubscribedChordDropsSameTickVictimsAndNeverUsesDrumsAsMelodicMembers() {
        let drums = [gate(36, part: .rhythm), gate(42, part: .rhythm)]
        XCTAssertTrue(MPEFile.messages(drums, route: .slide).isEmpty)
        XCTAssertTrue(MPEFile.messages([], route: .aftertouch).isEmpty)
        let chord = (0..<17).map { gate(Double(50 + $0)) }
        let notes = drums + [gate(34, part: .bass), gate(38, part: .bed)] + chord
        let m = MPEFile.messages(notes, route: .slide)
        let attacks = m.filter { $0.bytes[0] & 0xf0 == 0x90 }
        XCTAssertEqual(attacks.map { Int($0.bytes[1]) }, Array(52...66))
        XCTAssertEqual(Set(attacks.map { $0.bytes[0] }).count, 15)
        XCTAssertEqual(m.count, 80 + 15 * 5)
        checkGates(m)
    }

    func testLiveRetriggerAndPanicRetainUMPPacketBoundaries() {
        var encoder = MPEEncoder()
        var packets = [[UInt32]]()
        func send(_ words: [UInt32]) { packets.append(words) }
        encoder.begin(1, pitch: 60, velocity: 0.5, pressure: 0.5, slide: 0.25, send: send)
        encoder.move(1, pitch: 60, pressure: 0.5, slide: 0.25, send: send)
        encoder.begin(1, pitch: 67, velocity: 0, pressure: 1, slide: 1, send: send)
        encoder.panic(send: send)
        encoder.move(1, pitch: 73, pressure: 0.5, slide: 0.75, send: send)
        encoder.end(1, send: send)
        XCTAssertEqual(packets.count, 5)
        XCTAssertEqual(Array(packets.prefix(4)), [
            [0x20e10040, 0x20b14a20, 0x20d14000, 0x20913c40], [0x20813c40],
            [0x20e20040, 0x20b24a7f, 0x20d27f00, 0x20924301], [0x20824340],
        ])
        let silence: [UInt32] = (0..<16).map { 0x20b07b00 | (UInt32($0) << 16) }
        XCTAssertEqual(packets.last, silence)
    }
}
