import XCTest

@testable import Instrument

/// Keep main occupied from sensor submission to transport stop. The normal
/// asynchronous hand mirror cannot deliver any of these events in between.
@MainActor final class HandFlushTests: XCTestCase {
    private func isolatedSession() throws -> () -> Studio {
        let name = "HandFlushTests." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let file = home.appendingPathComponent("current.loop")
        addTeardownBlock {
            UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: home)
        }
        return { Studio(preferences: prefs, loopFile: file) }
    }

    func testQuitSavesTapStillWaitingToStartFirstTake() throws {
        let makeStudio = try isolatedSession()
        let studio = makeStudio()
        studio.load()
        studio.loop.toggleRecord()
        studio.player.submit([PadFinger(id: 3, x: 0.61, y: 0.38, pressure: 0.73)])
        studio.player.submit([])
        XCTAssertTrue(studio.loop.armed)
        XCTAssertNil(studio.close())

        let reopened = makeStudio()
        reopened.load()
        defer { reopened.close() }
        XCTAssertEqual(reopened.loop.count, 1)
        let take = try XCTUnwrap(reopened.loop.snapshot().first)
        XCTAssertEqual(take.filter { $0.kind != .move }.map(\.kind), [.on, .off])
        XCTAssertEqual(take.first?.hit.input, .pad)
        XCTAssertEqual(take.first?.hit.touch?.input, 0.73)
        XCTAssertEqual(take.first?.hit.id, take.last?.hit.id)
    }

    func testPunchOutDrainsAnAttackThatStillLooksArmed() throws {
        let makeStudio = try isolatedSession()
        let studio = makeStudio()
        defer { XCTAssertNil(studio.close()) }
        studio.loop.toggleRecord()
        studio.player.submit([PadFinger(id: 7, x: 0.22, y: 0.62, pressure: 0.48)])
        studio.loop.toggleRecord()
        XCTAssertFalse(studio.loop.recording)
        XCTAssertFalse(studio.loop.armed)
        XCTAssertTrue(studio.loop.playing)
        let take = try XCTUnwrap(studio.loop.snapshot().first)
        XCTAssertEqual(take.filter { $0.kind != .move }.map(\.kind), [.on, .off])
        XCTAssertEqual(take.last?.hit.pressure, 0.48)
    }

    func testStopCapturesQueuedPressureWithoutLiftingTheLiveFinger() throws {
        let makeStudio = try isolatedSession()
        let studio = makeStudio()
        defer { studio.close() }
        studio.loop.toggleRecord()
        var finger = PadFinger(id: 5, x: 0.44, y: 0.7, pressure: 0.36)
        studio.touches([finger])
        XCTAssertTrue(studio.loop.recording)
        finger.pressure = 0.89
        studio.player.submit([finger])
        studio.loop.stop()

        let take = try XCTUnwrap(studio.loop.snapshot().first)
        XCTAssertEqual(take.filter { $0.kind == .on }.count, 1)
        XCTAssertTrue(take.contains { $0.kind == .move && $0.hit.pressure == finger.pressure })
        XCTAssertEqual(take.last?.kind, .off)
        XCTAssertEqual(take.last?.hit.pressure, finger.pressure)
        XCTAssertEqual(studio.hits[.finger(5)]?.pressure, finger.pressure)
        try PerformanceFile.validateTakes([take], bars: studio.loop.bars)

        // The physical release and another drain must not seed a ghost overdub.
        studio.touches([])
        studio.loop.toggleRecord()
        studio.player.flushRecording()
        studio.loop.stop()
        XCTAssertEqual(studio.loop.count, 1)
    }
}
