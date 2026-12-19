import XCTest

@testable import Instrument

@MainActor final class PressureFitTests: XCTestCase {
    // All persistence, even automatic writes from the transport, stays in
    // this test's dedicated folder and defaults domain.
    private func check(_ body: (Studio, () -> Studio) throws -> Void) throws {
        let id = "PressureFitTests." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: id))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer {
            prefs.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: dir)
        }
        func open() -> Studio {
            let s = Studio(preferences: prefs, loopFile: dir.appendingPathComponent("current.loop"))
            s.load()
            return s
        }
        let s = open()
        s.pressureCurve = .gentle
        defer { XCTAssertNil(s.close()) }
        try body(s, open)
    }

    private func press(_ load: Double = 0.6, id: Int = 12, time: Double = 0) -> PadFinger {
        // The expressive input path has already expanded the timbre control.
        // Measuring pressure instead of load would yield the wrong curve.
        PadFinger(id: id, x: 0.52, y: 0.4, pressure: pow(load, 0.6), timestamp: time,
                  unexpandedLoad: load)
    }

    private func swell(_ s: Studio, start: Double = 2, withExtraFinger: Bool = false) {
        let base = ProcessInfo.processInfo.systemUptime + start
        // Emulate a busy main queue. The press AND lift get delivered in
        // one batch, with no finger in the active-contacts snapshot.
        for i in 0...180 {
            let time = base + Double(i) / 120
            let value = 0.24 + 0.44 * unit(Double(i - 34) / 90)
            var contacts = [press(value, time: time)]
            if i == 88 && withExtraFinger { contacts.append(press(id: 7, time: time)) }
            s.player.submit(contacts)
        }
        s.player.submit([])
        s.player.flushRecording()
    }

    func testFitStartsInControlsAndFollowsTheAudibleHandThroughABAndCancel() throws {
        try check { s, _ in
            s.showingDuet = true
            s.pressureFitCommand()
            XCTAssertTrue(s.showingPressure)
            XCTAssertFalse(s.showingDuet)
            XCTAssertEqual(s.pressureFit?.phase, .waiting)
            s.touches([press()])
            s.touches([])
            XCTAssertEqual(s.pressureFit?.phase, .waiting)
            s.capturing = true
            swell(s)
            let fitted = try XCTUnwrap(s.pressureFit?.proposed)
            XCTAssertEqual(s.pressureFit?.phase, .comparing)
            XCTAssertEqual(fitted.light, 0.24, accuracy: 0.01)
            XCTAssertEqual(fitted.full, 0.69, accuracy: 0.01)
            XCTAssertEqual(s.effectivePressureCurve, fitted)
            XCTAssertEqual(s.pressureCurve, .gentle)
            XCTAssertEqual(try PerformanceFile(s).pressure, .gentle)
            s.touches([press()])
            let held = try XCTUnwrap(s.hits[.finger(12)])
            XCTAssertEqual(try XCTUnwrap(held.touch?.level), fitted.level(0.6), accuracy: 0.001)
            for useFit in [false, true, true, false, true] {
                s.comparePressureFit(useFit)
                let voice = try XCTUnwrap(s.hits[.finger(12)])
                XCTAssertEqual(voice.id, held.id)
                let target = (useFit ? fitted : .gentle).level(0.6)
                XCTAssertEqual(try XCTUnwrap(voice.touch?.level), target, accuracy: 0.001)
            }
            s.togglePressure()
            XCTAssertNil(s.pressureFit)
            XCTAssertTrue(s.showingPressure)
            XCTAssertEqual(s.effectivePressureCurve, .gentle)
            XCTAssertEqual(try XCTUnwrap(s.hits[.finger(12)]?.touch?.level),
                           PressureCurve.gentle.level(0.6), accuracy: 0.001)
            s.togglePressure()
            XCTAssertFalse(s.showingPressure)
        }
    }

    func testKeepWhileHearingOriginalPersistsOnlyParameters() throws {
        try check { s, open in
            s.capturing = true
            s.pressureFitCommand()
            swell(s)
            let fitted = try XCTUnwrap(s.pressureFit?.proposed)
            s.comparePressureFit(false)
            s.pressureFitCommand()
            XCTAssertNil(s.pressureFit)
            XCTAssertEqual(s.pressureCurve, fitted)
            XCTAssertNil(s.close())
            let next = open()
            XCTAssertEqual(next.pressureCurve, fitted)
            XCTAssertNil(next.pressureFit)
            XCTAssertNil(next.close())
        }
    }

    func testShortAndMixedTouchesRetryOnlyAfterCompleteLift() throws {
        try check { s, _ in
            s.capturing = true
            s.touches([press()])
            s.pressureFitCommand()
            XCTAssertEqual(s.pressureFit?.phase, .retry)
            s.touches([press()])
            XCTAssertEqual(s.pressureFit?.trace.count, 0)
            s.touches([])
            s.touches([press()])
            XCTAssertEqual(s.pressureFit?.phase, .measuring)
            s.touches([])
            XCTAssertEqual(s.pressureFit?.phase, .retry)
            s.touches([press()])
            s.touches([press(id: 13)])
            XCTAssertEqual(s.pressureFit?.phase, .retry)
            s.touches([])
            swell(s, withExtraFinger: true)
            XCTAssertEqual(s.pressureFit?.phase, .retry)
            XCTAssertNil(s.pressureFit?.proposed)
            XCTAssertEqual(s.effectivePressureCurve, .gentle)
            swell(s, start: 4)
            XCTAssertEqual(s.pressureFit?.phase, .comparing)
            s.retryPressureFit()
            XCTAssertEqual(s.pressureFit?.phase, .waiting)
            XCTAssertEqual(s.effectivePressureCurve, .gentle)
            XCTAssertNil(s.pressureFit?.proposed)
        }
    }

    func testArpGatesNotesAndSustainDoNotContaminateTheMeasurement() throws {
        try check { s, _ in
            s.capturing = true
            s.arp = ArpSettings(enabled: true, source: .touch)
            s.sustain = true
            s.pressureFitCommand()
            s.playKey(PlayingKeys.notes[0], down: true)
            swell(s)
            XCTAssertEqual(s.pressureFit?.phase, .comparing)
            XCTAssertEqual(try XCTUnwrap(s.pressureFit?.proposed?.full), 0.69, accuracy: 0.01)
            s.playKey(PlayingKeys.notes[0], down: false)
            s.capturing = false
            XCTAssertEqual(s.pressureFit?.phase, .comparing)
            s.cancelPressureFit()
            XCTAssertNil(s.pressureFit)
            XCTAssertEqual(s.pressureCurve, .gentle)
        }
    }

    func testChangingInputSourceDiscardsPendingLiftAndWrongCalibration() throws {
        try check { s, _ in
            s.capturing = true
            s.rawActive = true
            s.pressureFitCommand()
            XCTAssertEqual(s.pressureFit?.shared, false)
            s.touches([press()])
            XCTAssertEqual(s.pressureFit?.phase, .measuring)
            s.player.submit([])
            s.rawActive = false
            s.player.flushRecording()
            XCTAssertEqual(s.pressureFit?.phase, .waiting)
            XCTAssertEqual(s.pressureFit?.shared, true)
            swell(s)
            XCTAssertEqual(s.pressureFit?.phase, .comparing)
            s.rawActive = true
            XCTAssertEqual(s.pressureFit?.phase, .waiting)
            XCTAssertEqual(s.effectivePressureCurve, .gentle)
            XCTAssertEqual(s.pressureFit?.shared, false)
        }
    }

    func testFitUsesSharedClickPressureAndCanBeFineTunedBeforeKeeping() throws {
        try check { s, _ in
            s.capturing = true
            s.pressureFitCommand()
            var pad = PadExpression(enhanced: false)
            let base = ProcessInfo.processInfo.systemUptime + 1
            for i in 0...90 {
                let t = base + Double(i) / 60
                let finger = PadFinger(id: 1, x: 0.5, y: 0.6, pressure: 0.30, timestamp: t)
                if let contacts = pad.update([finger]) { s.player.submit(contacts) }
                if i > 30, let contacts = pad.pressure(stage: 1, value: unit(Double(i - 30) / 45), time: t) {
                    s.player.submit(contacts)
                }
            }
            s.touches([])
            let fit = try XCTUnwrap(s.pressureFit?.proposed)
            XCTAssertEqual(fit.light, 0.3, accuracy: 0.01)
            XCTAssertGreaterThan(fit.full, 0.8)
            s.comparePressureFit(false)
            s.adjustPressure(5)
            XCTAssertEqual(s.pressureCurve, .gentle)
            XCTAssertEqual(s.effectivePressureCurve.full, fit.full)
            XCTAssertEqual(s.effectivePressureCurve.sensitivity, fit.sensitivity + 0.05, accuracy: 0.0051)
            s.capturing = false
            XCTAssertEqual(s.pressureFit?.phase, .comparing)
            let tuned = s.effectivePressureCurve
            s.keepPressureFit()
            XCTAssertEqual(s.pressureCurve, tuned)
        }
    }

    func testRecordBoundaryDropsThePreviewBeforeTheFirstNote() throws {
        try check { s, _ in
            s.capturing = true
            s.pressureFitCommand()
            swell(s)
            XCTAssertNotEqual(s.effectivePressureCurve, .gentle)
            s.loop.toggleRecord()
            XCTAssertNil(s.pressureFit)
            XCTAssertTrue(s.loop.armed)
            s.pressureFitCommand()
            XCTAssertNil(s.pressureFit)
            s.touches([press()])
            XCTAssertTrue(s.loop.recording)
            s.pressureFitCommand()
            XCTAssertNil(s.pressureFit)
            s.touches([])
            s.loop.stop()
            let first = try XCTUnwrap(s.loop.score.first { $0.kind == .on }?.hit.touch)
            XCTAssertEqual(first.level, PressureCurve.gentle.level(0.6), accuracy: 0.001)
        }
    }

    func testLeavingOrEditingNeverSilentlyKeepsAFit() throws {
        try check { s, _ in
            s.capturing = true
            for i in 1...4 {
                s.pressureFitCommand()
                swell(s, start: 2 * Double(i))
                XCTAssertEqual(s.pressureFit?.phase, .comparing)
                switch i {
                case 1: s.release()
                case 2: s.showingKeys = true
                case 3: s.focusSynth(0)
                case 4:
                    XCTAssertTrue(s.handleLiveKey(48, repeating: false))
                    XCTAssertTrue(s.live.active)
                default: XCTFail()
                }
                XCTAssertNil(s.pressureFit)
                XCTAssertEqual(s.pressureCurve.light, PressureCurve.gentle.light)
                XCTAssertEqual(s.pressureCurve.full, PressureCurve.gentle.full)
            }
            s.adjustPressure(-5)
            XCTAssertEqual(s.pressureCurve.sensitivity, 0.45)
            s.pressureFitCommand()
            s.touches([press(0.19)])
            s.pressureShortcut(light: true)
            XCTAssertNil(s.pressureFit)
            XCTAssertEqual(s.pressureCurve.light, 0.19, accuracy: 0.001)
        }
    }
}
