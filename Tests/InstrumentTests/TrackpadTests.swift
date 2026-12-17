import XCTest
import os

@testable import Instrument

final class TrackpadTests: XCTestCase {
    #if !APP_STORE
    // Synthetic sensor packets exercise the production decoder without a
    // physical device, taking over the cursor or opening the private framework.
    private struct Finger {
        let id: Int32
        let phase: Int32
        var x: Float = 0.25
        var y: Float = 0.75
        var size: Float = 0.65
        var force: Float = 30
        var angle: Float = 0
        var major: Float = 0
        var minor: Float = 0
        var vx: Float = 0
        var vy: Float = 0
        var density: Float = 0
    }

    private func frame(_ contacts: Finger...) -> [PadFinger]? {
        decode(contacts)
    }

    private func decode(_ contacts: [Finger]) -> [PadFinger]? {
        var bytes = [UInt8](repeating: 0, count: 96 * contacts.count)
        return bytes.withUnsafeMutableBytes { buffer in
            for (index, finger) in contacts.enumerated() {
                let base = 96 * index
                buffer.storeBytes(of: Double(12.5), toByteOffset: base + 8, as: Double.self)
                buffer.storeBytes(of: finger.id, toByteOffset: base + 16, as: Int32.self)
                buffer.storeBytes(of: finger.phase, toByteOffset: base + 20, as: Int32.self)
                buffer.storeBytes(of: finger.x, toByteOffset: base + 32, as: Float.self)
                buffer.storeBytes(of: finger.y, toByteOffset: base + 36, as: Float.self)
                buffer.storeBytes(of: finger.vx, toByteOffset: base + 40, as: Float.self)
                buffer.storeBytes(of: finger.vy, toByteOffset: base + 44, as: Float.self)
                buffer.storeBytes(of: finger.size, toByteOffset: base + 48, as: Float.self)
                buffer.storeBytes(of: finger.force, toByteOffset: base + 52, as: Float.self)
                buffer.storeBytes(of: finger.angle, toByteOffset: base + 56, as: Float.self)
                buffer.storeBytes(of: finger.major, toByteOffset: base + 60, as: Float.self)
                buffer.storeBytes(of: finger.minor, toByteOffset: base + 64, as: Float.self)
                buffer.storeBytes(of: finger.density, toByteOffset: base + 92, as: Float.self)
            }
            return decodeContacts(buffer.baseAddress, count: contacts.count)
        }
    }

    func testChordIgnoresHoverAndLift() throws {
        let held = try XCTUnwrap(
            frame(
                Finger(id: 2, phase: 2), Finger(id: 7, phase: 3),
                Finger(id: 9, phase: 4, x: 0.875, force: 240),
                Finger(id: 13, phase: 5)))
        XCTAssertEqual(held.map(\.id), [7, 9])
        guard held.count == 2 else { return }
        XCTAssertEqual(held[0].x, 0.25)
        XCTAssertEqual(held[0].y, 0.75)
        XCTAssertEqual(held[1].x, 0.875)
        XCTAssertGreaterThan(held[1].pressure, held[0].pressure)
        XCTAssertEqual(frame(Finger(id: 9, phase: 4), Finger(id: 7, phase: 5))?.map(\.id), [9])
        XCTAssertEqual(frame(Finger(id: 9, phase: 6)), [])
        XCTAssertEqual(decodeContacts(nil, count: 0), [])
    }

    func testPressureRemainsMonotonicThroughFirmPresses() throws {
        var previous = 0.0
        for force in 0...400 {
            let finger = try XCTUnwrap(frame(Finger(id: 5, phase: 4, force: Float(force)))?.first)
            XCTAssertGreaterThan(finger.pressure, previous)
            XCTAssertLessThanOrEqual(finger.pressure, 1)
            previous = finger.pressure
        }
        XCTAssertGreaterThan(previous, 0.9)
        let stronger = try XCTUnwrap(frame(Finger(id: 5, phase: 4, force: 600))?.first)
        XCTAssertGreaterThan(stronger.pressure, previous)
        XCTAssertLessThan(stronger.pressure, 1)
        let light = try XCTUnwrap(frame(Finger(id: 5, phase: 3, size: 0.15, force: 0))?.first)
        let firm = try XCTUnwrap(frame(Finger(id: 5, phase: 4, size: 1.3, force: 0))?.first)
        XCTAssertGreaterThan(firm.pressure, light.pressure)
    }

    func testLargeFootprintStillHasIndependentPressureHeadroom() throws {
        func read(_ force: Float) throws -> Double {
            try XCTUnwrap(frame(Finger(id: 1, phase: 4, size: 2.5, force: force, major: 22, minor: 18))?.first)
                .pressure
        }
        let light = try read(0)
        let firm = try read(120)
        XCTAssertLessThan(light, 0.5)
        XCTAssertGreaterThan(firm - light, 0.35)
        XCTAssertGreaterThan(try read(120.125), firm)
        XCTAssertGreaterThan(try read(300) - firm, 0.07)
    }

    func testSmallPressureChangesTrackTheAttackWithoutDriftingOrBleeding() throws {
        var input = PadExpression(enhanced: true)
        let resting = Finger(id: 1, phase: 4, force: 20)
        let neighbor = Finger(id: 2, phase: 4, force: 26)
        let down = try XCTUnwrap(frame(resting, neighbor))
        XCTAssertEqual(input.update(down), down)
        var pressed = resting
        pressed.force = neighbor.force
        let packets = try XCTUnwrap(frame(neighbor, pressed))
        let change = try XCTUnwrap(input.update(packets))
        let delta = packets[1].pressure - down[0].pressure
        XCTAssertGreaterThan(change[0].pressure - down[0].pressure, delta * 1.5)
        XCTAssertEqual(change[1].pressure, down[1].pressure)
        for _ in 0..<240 { XCTAssertEqual(input.update(packets), change) }
        XCTAssertEqual(input.update(down), down)
        _ = input.update([down[1]])
        // A new touch can reuse an ID before the rest of the chord lifts.
        XCTAssertEqual(input.update(packets)?.first?.pressure, packets[1].pressure)
    }

    func testFlatteningFingerStillWorksWithNoForceChannel() throws {
        var input = PadExpression(enhanced: true)
        let tip = try XCTUnwrap(frame(Finger(id: 4, phase: 4, size: 0.26, force: 0)))
        let flat = try XCTUnwrap(frame(Finger(id: 4, phase: 4, size: 0.88, force: 0)))
        let light = try XCTUnwrap(input.update(tip)?.first)
        let full = try XCTUnwrap(input.update(flat)?.first)
        XCTAssertGreaterThan(full.pressure - light.pressure, 0.28)
        XCTAssertEqual(input.update(tip)?.first, light)
    }

    func testClampEdgesAndFallBackOnMalformedInput() throws {
        let edge = try XCTUnwrap(frame(Finger(id: 1, phase: 3, x: -0.01, y: 1.01))?.first)
        XCTAssertEqual(edge.x, 0)
        XCTAssertEqual(edge.y, 1)
        XCTAssertNil(decodeContacts(nil, count: 1))
        XCTAssertNil(frame(Finger(id: 1, phase: 4), Finger(id: 1, phase: 4)))
        XCTAssertNil(frame(Finger(id: 1, phase: 11)))
        XCTAssertNil(frame(Finger(id: 1, phase: 3, y: .nan)))
        XCTAssertNil(frame(Finger(id: 1, phase: 4, force: .infinity)))
    }

    func testExtendedPacketAndLargeChords() throws {
        var fingers = (1...12).map { Finger(id: Int32($0), phase: 4) }
        fingers[0].major = 16
        fingers[0].minor = 12
        fingers[0].vx = -1.125
        fingers[0].vy = 2.5
        fingers[0].density = 30
        fingers[1].vx = .nan
        fingers[1].vy = .infinity
        let chord = try XCTUnwrap(decode(fingers))
        XCTAssertEqual(chord.map(\.id), Array(1...12))
        guard chord.count == 12 else { return }
        XCTAssertGreaterThan(chord[0].area, 0.85)
        XCTAssertLessThan(chord[1].area, chord[0].area)
        XCTAssertEqual(chord[0].velocityX, -1.125)
        XCTAssertEqual(chord[0].velocityY, 2.5)
        XCTAssertEqual(chord[1].velocityX, 0)
        XCTAssertEqual(chord[1].velocityY, 0)
        XCTAssertEqual(chord[0].timestamp, 12.5)
        XCTAssertEqual(chord[0].pressure, chord[1].pressure, "Density is not force")
    }

    func testFootprintsFollowIndividualFingersThroughSharedPressure() throws {
        var pad = PadExpression(enhanced: true)
        var finger = Finger(id: 5, phase: 4, angle: -0.5, major: 12, minor: 6)
        let neighbor = Finger(id: 2, phase: 4, angle: 1.25, major: 9, minor: 8)
        let contacts = try XCTUnwrap(frame(finger, neighbor))
        let initial = try XCTUnwrap(pad.update(contacts))
        XCTAssertEqual(initial.map(\.id), [2, 5])
        // Equal area and load should still produce distinct shapes.
        XCTAssertEqual(initial.map(\.area), [72.0 / 195, 72.0 / 195])
        let shapes = [
            ContactFootprint(major: 9, minor: 8, angle: 1.25),
            ContactFootprint(major: 12, minor: 6, angle: -0.5),
        ]
        XCTAssertEqual(initial.compactMap(\.footprint), shapes)
        let clicked = try XCTUnwrap(pad.pressure(stage: 2, value: 0, time: 12.51))
        XCTAssertEqual(clicked.compactMap(\.footprint), shapes)
        finger.angle = 0.375
        let turned = try XCTUnwrap(pad.update(try XCTUnwrap(frame(neighbor, finger))))
        XCTAssertEqual(turned.map(\.pressure), clicked.map(\.pressure))
        XCTAssertEqual(turned.compactMap(\.footprint).map(\.angle), [1.25, 0.375])
    }

    func testInvalidEllipseRetainsContactAndPressure() throws {
        let fallback = Finger(id: 1, phase: 4)
        let reference = try XCTUnwrap(frame(fallback)?.first)
        XCTAssertNil(reference.footprint)
        for angle in [Float.nan, .infinity, -.infinity, 100] {
            let f = Finger(id: 1, phase: 4, angle: angle, major: 12, minor: 8)
            let contact = try XCTUnwrap(frame(f)?.first)
            XCTAssertNil(contact.footprint)
            XCTAssertEqual(contact.area, 96.0 / 195)
            XCTAssertEqual(contact.pressure, reference.pressure)
        }
        for major in [Float.nan, .infinity, -1, 0, 101] {
            let f = Finger(id: 1, phase: 4, major: major, minor: 8)
            XCTAssertEqual(frame(f)?.first, reference)
        }
        XCTAssertNil(PadFinger(id: 1, x: 0.2, y: 0.4, pressure: 0.3).footprint)
    }
    #endif

    func testMotionIsPerFingerAndUsesTheSensorClock() throws {
        var input = PadExpression(enhanced: false)
        _ = input.update([
            PadFinger(id: 4, x: 0.7, y: 0.1, pressure: 0.5, timestamp: 100),
            PadFinger(id: 1, x: 0.1, y: 0.5, pressure: 0.5, timestamp: 100),
        ])
        let motion = try XCTUnwrap(
            input.update([
                PadFinger(id: 1, x: 0.11, y: 0.49, pressure: 0.5, timestamp: 100.01),
                PadFinger(id: 4, x: 0.68, y: 0.1, pressure: 0.5, timestamp: 100.01),
            ]))
        XCTAssertEqual(motion.map(\.id), [1, 4])
        guard motion.count == 2 else { return }
        XCTAssertEqual(motion[0].velocityX, 1, accuracy: 1e-6)
        XCTAssertEqual(motion[0].velocityY, -1, accuracy: 1e-6)
        XCTAssertEqual(motion[1].velocityX, -2, accuracy: 1e-6)
        XCTAssertEqual(motion[1].velocityY, 0)
        XCTAssertEqual(input.update([]), [])
        let fresh = PadFinger(id: 1, x: 0.93, y: 0, pressure: 0.5, timestamp: 100.02)
        XCTAssertEqual(input.update([fresh]), [fresh])
    }

    func testFastReversalsUseEachPositionIntervalEvenDuringPressureEvents() throws {
        var input = PadExpression(enhanced: true)
        let rate = 120.0
        let hz = 12.0
        var previous = 0.5
        var lastSpeed = 0.0
        var reversals = 0
        for i in 0...Int(rate) {
            let time = Double(i) / rate
            let x = 0.5 + 0.012 * sin(2 * .pi * hz * time + 0.12)
            let finger = PadFinger(id: 5, x: x, y: 0.5, pressure: 0.41, velocityX: lastSpeed, timestamp: 8 + time)
            let speed = try XCTUnwrap(input.update([finger])?.first).velocityX
            if i > 0 { XCTAssertEqual(speed, (x - previous) * rate, accuracy: 0.000001) }
            if speed * lastSpeed < 0 { reversals += 1 }
            previous = x
            lastSpeed = speed
            _ = input.pressure(stage: 1, value: time, time: 8 + time + 0.005)
        }
        XCTAssertEqual(reversals, 24)
        let held = try XCTUnwrap(input.pressure(stage: 1, value: 0.8, time: 9.014)?.first)
        XCTAssertEqual(held.velocityX, 0)
    }

    func testClickBoostWaitsForOwnershipAndPreservesSingleContactResponse() throws {
        for enhanced in [false, true] {
            var input = PadExpression(enhanced: enhanced)
            var hand = HandEngine()
            let base = PadFinger(id: 1, x: 0.25, y: 0.1, pressure: 0.3, timestamp: 1)
            _ = hand.frame(try XCTUnwrap(input.update([base])), at: 1)
            let clicked = try XCTUnwrap(input.pressure(stage: 1, value: 0.64, time: 1.1))
            XCTAssertEqual(clicked.first?.load, base.load)
            _ = hand.frame(clicked, at: 1.1)
            let first = try XCTUnwrap(hand.active[1])
            XCTAssertEqual(first.neural?.deep, 0.64)
            XCTAssertGreaterThan(first.pressure, base.pressure)
            let deep = try XCTUnwrap(input.pressure(stage: 2, value: 0, time: 1.2))
            _ = hand.frame(deep, at: 1.2)
            let second = try XCTUnwrap(hand.active[1])
            XCTAssertEqual(second.neural?.deep, 1)
            XCTAssertEqual(second.pressure, enhanced ? 0.468 : 1, accuracy: 1e-9)
            let stale = try XCTUnwrap(input.update([base]))
            XCTAssertEqual(stale, deep)
            _ = hand.frame(stale, at: 1.2)
            XCTAssertEqual(hand.active[1]?.pressure, second.pressure)
            let up = try XCTUnwrap(input.pressure(stage: 0, value: 0, time: 1.3))
            _ = hand.frame(up, at: 1.3)
            XCTAssertEqual(hand.active[1]?.pressure, base.pressure)
        }
    }

    func testClickLeavesNeighbourDynamicsAndBloomAloneEvenWhenOwnerLifts() throws {
        for enhanced in [false, true] {
            var pad = PadExpression(enhanced: enhanced)
            var reference = PadExpression(enhanced: enhanced)
            var hand = HandEngine()
            // Separate intentional hand-colour coupling from pressure bleed.
            hand.config.settings.coupling = 0
            var control = hand
            var lead = PadFinger(id: 1, x: 0.25, y: 0.3, pressure: 0.3, timestamp: 1)
            let resting = PadFinger(id: 2, x: 0.75, y: 0.8, pressure: enhanced ? 0.68 : 0.3, timestamp: 1)
            let initial = [resting, lead]
            _ = hand.frame(try XCTUnwrap(pad.update(initial)), at: 1)
            _ = control.frame(try XCTUnwrap(reference.update(initial)), at: 1)
            if enhanced { lead.pressure = 0.61 }
            let held = [lead, resting]
            _ = hand.frame(try XCTUnwrap(pad.update(held)), at: 1.02)
            _ = control.frame(try XCTUnwrap(reference.update(held)), at: 1.02)
            for (i, stage) in [1, 2, 2, 1, 0].enumerated() {
                let t = 1.04 + 0.06 * Double(i)
                let contacts = i < 2 ? held : [resting]
                let packet = i == 2 ? pad.update(contacts) : pad.pressure(stage: stage, value: 0.73, time: t)
                _ = hand.frame(try XCTUnwrap(packet), at: t)
                _ = control.frame(try XCTUnwrap(reference.update(contacts)), at: t)
                if i < 2 {
                    XCTAssertEqual(hand.active[1]?.neural?.click?.stage, stage)
                    XCTAssertGreaterThan(try XCTUnwrap(hand.active[1]?.touch?.input), lead.load)
                }
                let note = try XCTUnwrap(hand.active[2])
                let expected = try XCTUnwrap(control.active[2])
                XCTAssertNil(note.neural?.click)
                XCTAssertEqual(note.neural?.deep, 0)
                XCTAssertEqual(note.pressure, expected.pressure)
                XCTAssertEqual(note.touch, expected.touch)
                XCTAssertEqual(note.neural?.articulation?.bloom, expected.neural?.articulation?.bloom)
                for model in [false, true] {
                    XCTAssertEqual(
                        note.mpeExpression(useModel: model).pressure, expected.mpeExpression(useModel: model).pressure
                    )
                }
            }
            _ = hand.frame(try XCTUnwrap(pad.pressure(stage: 1, value: 0.5, time: 1.4)), at: 1.4)
            XCTAssertEqual(hand.active[2]?.neural?.click?.stage, 1)
        }
    }

    func testSensorDeliveryPrecedesObserverAndRejectsStaleFrames() {
        let relay = SensorRelay()
        let log = OSAllocatedUnfairLock(initialState: [String]())
        let sensor: SensorRelay.Sink = { frame in
            log.withLock { $0.append("sensor \(frame.count)") }
        }
        let observer: SensorRelay.Observer = { frame in
            log.withLock { $0.append("observer \(frame?.count ?? -1)") }
        }
        let finger = PadFinger(id: 1, x: 0.5, y: 0.8, pressure: 0.5)
        relay.begin(token: 1, sensor: sensor, observer: observer)
        relay.receive([finger], token: 1)
        relay.pressure(token: 1, stage: 2, value: 0, time: 0.1)
        relay.end(token: 1)
        relay.receive([finger], token: 1)
        relay.begin(token: 2, sensor: sensor, observer: observer)
        relay.receive([finger], token: 1)
        relay.receive([finger], token: 2)
        relay.end(token: 1)
        relay.receive([], token: 2)
        relay.end(token: 2)
        XCTAssertEqual(
            log.withLock { $0 },
            [
                "sensor 1", "observer 1", "sensor 1", "observer 1", "sensor 0", "observer 0",
                "sensor 1", "observer 1", "sensor 0", "observer 0",
            ])
    }

    func testTeardownFencesConcurrentSensorCallbacks() {
        let relay = SensorRelay()
        let counts = OSAllocatedUnfairLock(initialState: [Int]())
        relay.begin(token: 7, sensor: { frame in counts.withLock { $0.append(frame.count) } }, observer: nil)
        let down = [PadFinger(id: 1, x: 0.5, y: 0.5, pressure: 0.5)]
        relay.receive(down, token: 7)
        DispatchQueue.concurrentPerform(iterations: 100) { i in
            if i == 50 { relay.end(token: 7) } else { relay.receive(down, token: 7) }
        }
        let delivered = counts.withLock { $0 }
        XCTAssertEqual(delivered.first, 1)
        XCTAssertEqual(delivered.last, 0)
        XCTAssertEqual(delivered.filter { $0 == 0 }.count, 1)
    }
}
