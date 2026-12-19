import Foundation
import XCTest

@testable import Instrument

/// Independent decoder for the channel messages and meta events used by
/// InstruPad. Each chunk is bounded by its own length, including the EOT.
struct SMFReader {
    let ppq: Int
    let tempo: Int                     // microseconds per quarter
    let signature: [UInt8]
    let tracks: [SMFTrack]             // musical tracks only
    let ends: [Int]                    // includes the conductor
    private enum Invalid: Error { case file }

    private struct Stream {
        var bytes: ArraySlice<UInt8>

        mutating func read(_ count: Int) throws -> ArraySlice<UInt8> {
            guard count <= bytes.count else { throw Invalid.file }
            let part = bytes.prefix(count)
            bytes = bytes.dropFirst(count)
            return part
        }

        mutating func number(_ count: Int) throws -> Int {
            try read(count).reduce(0) { 256 * $0 + Int($1) }
        }

        mutating func variable() throws -> Int {
            var value = 0
            for _ in 0..<4 {
                let byte = try number(1)
                value = value * 128 + byte % 128
                if byte < 128 { return value }
            }
            throw Invalid.file
        }
    }

    init(_ data: Data) throws {
        var file = Stream(bytes: Array(data)[...])
        guard try file.number(4) == 0x4d546864, try file.number(4) == 6, try file.number(2) == 1
        else { throw Invalid.file }
        let count = try file.number(2)
        ppq = try file.number(2)
        var tempo: Int?, signature: [UInt8]?
        var tracks = [SMFTrack](), ends = [Int]()
        for i in 0..<count {
            guard try file.number(4) == 0x4d54726b else { throw Invalid.file }
            let size = try file.number(4)
            var stream = Stream(bytes: try file.read(size))
            var messages = [SMFMessage]()
            var name: String?, tick = 0, ended = false
            while !stream.bytes.isEmpty {
                tick += try stream.variable()
                let status = try stream.number(1)
                if status == 255 {
                    let type = try stream.number(1)
                    let length = try stream.variable()
                    let payload = try stream.read(length)
                    switch type {
                    case 0x03 where name == nil && tick == 0: name = String(bytes: payload, encoding: .utf8)
                    case 0x51 where i == 0 && tick == 0 && tempo == nil && length == 3:
                        tempo = payload.reduce(0) { 256 * $0 + Int($1) }
                    case 0x58 where i == 0 && tick == 0 && signature == nil && length == 4:
                        signature = Array(payload)
                    case 0x2f where length == 0 && stream.bytes.isEmpty: ended = true
                    default: throw Invalid.file
                    }
                } else {
                    guard i > 0, (8...14).contains(status / 16) else { throw Invalid.file }
                    let lengths = [2, 2, 2, 2, 1, 1, 2]
                    let body = try stream.read(lengths[status / 16 - 8])
                    guard body.allSatisfy({ $0 <= 127 }) else { throw Invalid.file }
                    messages.append(SMFMessage(tick: tick, bytes: [UInt8(status)] + Array(body)))
                }
            }
            guard ended, let name, !name.isEmpty else { throw Invalid.file }
            ends.append(tick)
            if i > 0 { tracks.append(SMFTrack(name: name, messages: messages)) }
        }
        guard file.bytes.isEmpty, let tempo, let signature else { throw Invalid.file }
        self.tempo = tempo
        self.signature = signature
        self.tracks = tracks
        self.ends = ends
    }
}

final class MIDIWriterTests: XCTestCase {
    func testOneBarGoldenFileAt120BPM() throws {
        let part = SMFTrack(name: "A", messages: [
            SMFMessage(tick: 0, bytes: [0x90, 60, 88]),
            SMFMessage(tick: 3840, bytes: [0x80, 60, 0])
        ])
        let file = try MIDIWriter.encode([part], bpm: 120, beats: 4)
        var expected: [UInt8] = Array("MThd".utf8) + [0, 0, 0, 6, 0, 1, 0, 2, 3, 0xc0]
        expected += Array("MTrk".utf8) + [0, 0, 0, 33, 0, 0xff, 3, 9]
        expected += Array("Conductor".utf8)
        expected += [0, 0xff, 0x51, 3, 7, 0xa1, 0x20, 0, 0xff, 0x58, 4, 4, 2, 24, 8]
        expected += [0x9e, 0, 0xff, 0x2f, 0]
        expected += Array("MTrk".utf8) + [0, 0, 0, 18, 0, 0xff, 3, 1, 65]
        expected += [0, 0x90, 60, 88, 0x9e, 0, 0x80, 60, 0, 0, 0xff, 0x2f, 0]
        XCTAssertEqual(Array(file), expected)
        XCTAssertThrowsError(try SMFReader(file.dropLast()))
    }

    func testSameTickExpressionOrderLongRestsAndUTF8TrackNames() throws {
        let parts = [
            SMFTrack(name: "Take 1 • Silk", messages: [
                SMFMessage(tick: 0, bytes: [0xc1, 17]),
                SMFMessage(tick: 0, bytes: [0x91, 72, 76]),
                SMFMessage(tick: 127, bytes: [0xd1, 87]),
                SMFMessage(tick: 255, bytes: [0xa1, 72, 42]),
                SMFMessage(tick: 16638, bytes: [0xe1, 127, 81]),
                SMFMessage(tick: 33022, bytes: [0x81, 72, 0]),
                SMFMessage(tick: 33022, bytes: [0xe1, 0, 64]),
                SMFMessage(tick: 33022, bytes: [0xb1, 74, 38]),
                SMFMessage(tick: 33022, bytes: [0x91, 65, 90]),
                SMFMessage(tick: 33023, bytes: [0x81, 65, 64]),
            ]),
            SMFTrack(name: String(repeating: "波", count: 80), messages: []),
        ]
        for bpm in [20, 97, 300] {
            let decoded = try SMFReader(MIDIWriter.encode(parts, bpm: bpm, beats: 64))
            XCTAssertEqual(decoded.ppq, 960)
            XCTAssertEqual(decoded.tempo, Int((60_000_000 / Double(bpm)).rounded()))
            XCTAssertEqual(decoded.signature, [4, 2, 24, 8])
            XCTAssertEqual(decoded.ends, [61440, 61440, 61440])
            XCTAssertEqual(decoded.tracks, parts)
        }
    }

    func testRejectsUnencodableTimingMessagesAndTrackHeaders() {
        let silent = SMFTrack(name: "Rest", messages: [])
        XCTAssertThrowsError(try MIDIWriter.encode([], bpm: 100, beats: 4))
        XCTAssertThrowsError(try MIDIWriter.encode(Array(repeating: silent, count: 65535), bpm: 100, beats: 4))
        for bpm in [Int.min, 0, 19, 301, Int.max] {
            XCTAssertThrowsError(try MIDIWriter.encode([silent], bpm: bpm, beats: 4))
        }
        for beats in [Int.min, 0, 5, 68, Int.max] {
            XCTAssertThrowsError(try MIDIWriter.encode([silent], bpm: 96, beats: beats))
        }
        for name in ["", "   ", "two\nlines", "nul\0"] {
            XCTAssertThrowsError(try MIDIWriter.encode([SMFTrack(name: name, messages: [])], bpm: 96, beats: 4))
        }
        let invalid: [[UInt8]] = [
            [], [64, 90], [0x80], [0xdf], [0x90, 67], [0xf0, 1, 2], [0xff, 0x2f, 0],
            [0x90, 128, 40], [0x8f, 40, 255], [0xd0, 80, 0], [0xc0, 15, 1], [0xe0, 0, 64, 0]
        ]
        for bytes in invalid {
            let track = SMFTrack(name: "Bad", messages: [SMFMessage(tick: 0, bytes: bytes)])
            XCTAssertThrowsError(try MIDIWriter.encode([track], bpm: 96, beats: 4))
        }
        for tick in [Int.min, -1, 0, 3841, Int.max] {
            let track = SMFTrack(name: "Bad", messages: [
                SMFMessage(tick: 1, bytes: [0x90, 60, 88]), SMFMessage(tick: tick, bytes: [0x80, 60, 0])
            ])
            XCTAssertThrowsError(try MIDIWriter.encode([track], bpm: 96, beats: 4))
        }
    }
}
