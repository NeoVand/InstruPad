import CoreMIDI
import Resonator
import XCTest

@testable import Instrument

final class PerformanceTests: XCTestCase {
    func testGesturePressureAndLoopKeepTheirPatchesAndKey() throws {
        let s = Studio()
        s.loop.onSave = {}
        s.loop.toggleRecord()
        s.touches([
            PadFinger(id: 1, x: 0.12, y: 0.8, pressure: 0.7),
            PadFinger(id: 9, x: 0.75, y: 0.3, pressure: 0.4),
        ])
        XCTAssertTrue(s.loop.recording)
        XCTAssertEqual(s.hits.count, 2)
        let first = try XCTUnwrap(s.hits[.finger(1)])
        s.touches([PadFinger(id: 1, x: 0.94, y: 0.1, pressure: 0.93)])
        XCTAssertEqual(s.hits.count, 1)
        let moved = try XCTUnwrap(s.hits[.finger(1)])
        XCTAssertEqual(first.id, moved.id)
        XCTAssertNotEqual(moved.pitch, first.pitch)
        XCTAssertEqual(moved.pressure, 0.93, accuracy: 0.01)
        XCTAssertEqual(moved.strikes, 0b101, "Velvet and Celeste should strike while Halo connects the phrase")
        s.touches([])
        s.loop.stop()
        XCTAssertEqual(s.loop.count, 1)
        s.change(2)
        s.keymap.scale = .hirajoshi
        s.keymap.root = 6
        XCTAssertEqual(s.loop.score.filter { $0.kind == .off }.count, 2)
        for e in s.loop.score {
            XCTAssertEqual(e.hit.layers, Scene.library[0].layers)
            let step = (Int(e.hit.pitch) - 6) % 12
            XCTAssertTrue(s.keymap.scale.steps.contains(step))
        }
        let transposed = s.loop.score.map(\.hit.pitch)
        s.octave(1)
        XCTAssertEqual(s.loop.score.map(\.hit.pitch), transposed)
        s.loop.undo()
        XCTAssertTrue(s.loop.score.isEmpty)
    }

    func testShiftReleaseReturnsStationaryTouchToScale() {
        let s = Studio()
        s.contact(.mouse, x: 0.16, y: 0.5, pressure: 0.6)
        s.bendFree = true
        s.contact(.mouse, x: 0.19, y: 0.5, pressure: 0.6)
        s.bendFree = false
        XCTAssertEqual(s.hits[.mouse]?.pitch, Double(s.keymap.pitch(2)))
        s.release()
        XCTAssertTrue(s.hits.isEmpty)
    }

    func testVirtualSourceSendsSeparateChannels() throws {
        let mpe = MPE()
        mpe.enable(true)
        guard mpe.active else { throw XCTSkip(mpe.error ?? "No MIDI server") }
        var client = MIDIClientRef()
        var port = MIDIPortRef()
        XCTAssertEqual(MIDIClientCreateWithBlock("InstruPad test" as CFString, &client, nil), noErr)
        defer {
            MIDIClientDispose(client)
            mpe.enable(false)
        }
        let notes = expectation(description: "Two member channels")
        notes.expectedFulfillmentCount = 2
        let slide = expectation(description: "CC 74")
        let bend = expectation(description: "Pitch bend")
        let pressure = expectation(description: "Pressure")
        XCTAssertEqual(
            MIDIInputPortCreateWithProtocol(client, "Test" as CFString, ._1_0, &port) { list, _ in
                withUnsafePointer(to: list.pointee.packet) { first in
                    var packet = first
                    for _ in 0..<list.pointee.numPackets {
                        let length = Int(packet.pointee.wordCount)
                        withUnsafeBytes(of: packet.pointee.words) { storage in
                            for word in storage.bindMemory(to: UInt32.self).prefix(length) {
                                switch word >> 16 & 0xff {
                                case 0x91, 0x92: notes.fulfill()
                                case 0xb2 where word & 0xffff == 0x4a7f: slide.fulfill()
                                case 0xe2 where word & 0xffff != 0x40: bend.fulfill()
                                case 0xd2 where word & 0xff00 == 0x7f00: pressure.fulfill()
                                default: break
                                }
                            }
                        }
                        packet = UnsafePointer(MIDIEventPacketNext(packet))
                    }
                }
            }, noErr)
        XCTAssertEqual(MIDIPortConnectSource(port, mpe.source, nil), noErr)
        mpe.begin(1, pitch: 60, velocity: 0.7, pressure: 0.6, slide: 0.5)
        mpe.begin(2, pitch: 67, velocity: 0.7, pressure: 0.6, slide: 0.5)
        mpe.move(2, pitch: 70, pressure: 1, slide: 1)
        mpe.end(1)
        mpe.end(2)
        wait(for: [notes, slide, bend, pressure], timeout: 2)
    }
}
