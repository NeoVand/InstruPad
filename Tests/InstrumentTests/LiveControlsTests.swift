import XCTest
@testable import Instrument

final class LiveControlsTests: XCTestCase {
    private func touch(_ offset: Double = 0, id: Int = 1) -> PadFinger {
        PadFinger(id: id, x: (id == 1 ? 0.5 : 0.23) + offset, y: 0.55, pressure: 0.73)
    }

    func testHoldLearnsFromOneFingerAndKeepsPlayingAcrossLifts() throws {
        var hand = HandEngine()
        hand.config.settings.lfoSource = .hold
        for i in 0..<360 {
            let t = Double(i) / 120
            let f = touch(i < 240 ? 0.019 * sin(8 * .pi * t) : 0)
            _ = hand.frame(i.isMultiple(of: 2) ? [touch(id: 2), f] : [f, touch(id: 2)], at: t)
            if i > 120 {
                let a = try XCTUnwrap(hand.active[1]?.neural?.articulation?.lfo)
                XCTAssertEqual(a.hz, 4, accuracy: 0.12)
                XCTAssertEqual(hand.active[2]?.neural?.articulation?.lfo, a)
                XCTAssertNil(hand.active[1]?.strikes)
            }
        }
        _ = hand.frame([], at: 3.0)
        XCTAssertTrue(hand.active.isEmpty)
        hand.config.settings.lfoRate = .double
        for i in 0...60 { _ = hand.frame([touch(id: 3)], at: 9 + Double(i) / 120) }
        let held = try XCTUnwrap(hand.active[3]?.neural?.articulation?.lfo)
        XCTAssertEqual(held.hz, 8, accuracy: 0.21)
        XCTAssertEqual(held.depth, 0.78, accuracy: 0.01)
        _ = hand.reset()
        _ = hand.frame([touch()], at: 10)
        XCTAssertNil(hand.active[1]?.neural?.articulation?.lfo)
    }

    func testHoldCanCaptureAFadingOscillatorButNotJitterOrPressure() throws {
        var hand = HandEngine()
        for i in 0..<240 {
            let t = Double(i) / 120
            _ = hand.frame([touch(0.014 * sin(10 * .pi * t))], at: t)
        }
        hand.config.settings.lfoSource = .hold
        for i in 240...660 { _ = hand.frame([touch()], at: Double(i) / 120) }
        XCTAssertEqual(try XCTUnwrap(hand.active[1]?.neural?.articulation?.lfo?.hz), 5, accuracy: 0.18)
        hand.config.settings.lfoSource = .sync
        hand.config.settings.lfoSource = .hold
        for i in 661...905 {
            let f = PadFinger(id: 1, x: 0.5 + 0.0003 * sin(Double(i)), y: 0.55,
                              pressure: 0.7 + 0.16 * cos(Double(i) * 0.36))
            _ = hand.frame([f], at: Double(i) / 120)
            XCTAssertNil(hand.active[1]?.neural?.articulation?.lfo)
        }
    }

    func testTempoLockDoesNotRestartOnNotesOrMissedFrames() throws {
        var hand = HandEngine()
        hand.config.settings.lfoSource = .sync
        hand.config.settings.lfoRoute = .pulse
        hand.transport = FlowTransport(bpm: 120, anchor: 0.60)
        var strikes = 0
        for i in 100...900 where i % 7 != 0 {
            let t = Double(i) / 120
            let contacts = i < 500 ? [touch()] : [touch(id: 2), touch()]
            let events = hand.frame(contacts, at: t)
            strikes += events.filter { $0.kind == .on || $0.hit.strikes != nil }.count
            guard i > 150 else { continue }
            let wave = try XCTUnwrap(hand.active[1]?.neural?.articulation?.lfo)
            XCTAssertEqual(wave.hz, 2)
            XCTAssertEqual(wave.pulse, Float(0.78 * sin(4 * .pi * (t - 0.60))), accuracy: 0.001)
            if i >= 500 { XCTAssertEqual(hand.active[2]?.neural?.articulation?.lfo, wave) }
        }
        XCTAssertEqual(strikes, 2)
        hand.config.settings.enabled = false
        _ = hand.frame([touch()], at: 7.51)
        XCTAssertNil(hand.active[1]?.neural?.articulation?.lfo)
    }

    @MainActor func testLiveKeysCanChangeFadeAndDuetWhileChordsAndContactsStayDown() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        XCTAssertFalse(s.handleLiveKey(48, repeating: false))
        s.capturing = true
        s.playKey(PlayingKeys.chords[0], down: true)
        s.touches([touch()])
        let ids = Set(s.hits.values.map(\.id))
        XCTAssertTrue(s.handleLiveKey(48, repeating: false))
        XCTAssertTrue(s.live.active)
        XCTAssertEqual(s.live.parameter.name, "Fade")
        XCTAssertTrue(s.handleLiveKey(126, repeating: false))
        XCTAssertTrue(s.handleLiveKey(126, repeating: true))
        XCTAssertEqual(s.neural.lfoRelease, 0.68, accuracy: 0.001)
        XCTAssertTrue(s.handleLiveKey(124, repeating: false))
        XCTAssertEqual(s.live.parameter.name, "Depth")
        XCTAssertTrue(s.handleLiveKey(24, repeating: false))
        XCTAssertEqual(s.live.section, .duet)
        XCTAssertTrue(s.handleLiveKey(125, repeating: false))
        XCTAssertEqual(s.flow.mix, 0.55, accuracy: 0.001)
        XCTAssertEqual(ids, Set(s.hits.values.map(\.id)))
        XCTAssertTrue(s.capturing)
        XCTAssertFalse(s.handleLiveKey(53, repeating: false))
        for position in PlayingKeys.notes + PlayingKeys.chords {
            XCTAssertFalse(s.handleLiveKey(position, repeating: false))
        }
        s.capturing = false
        XCTAssertFalse(s.live.active)
    }

    func testFadeAdjustmentAndHoldCaptureNeverRewindMotion() throws {
        var hand = HandEngine()
        hand.config.settings.lfoRelease = 0.60
        for i in 0...270 {
            let t = Double(i) / 120
            _ = hand.frame([touch(0.018 * sin(8 * .pi * min(2, t)))], at: t)
        }
        let tail = try XCTUnwrap(hand.active[1]?.neural?.articulation?.lfo)
        hand.config.settings.lfoRelease = 1.50
        _ = hand.frame([touch()], at: 271.0 / 120)
        let longer = try XCTUnwrap(hand.active[1]?.neural?.articulation?.lfo)
        XCTAssertLessThanOrEqual(longer.depth, tail.depth)
        hand.config.settings.lfoSource = .hold
        _ = hand.frame([touch()], at: 272.0 / 120)
        let held = try XCTUnwrap(hand.active[1]?.neural?.articulation?.lfo)
        XCTAssertEqual(held.depth, longer.depth, accuracy: 0.02)
        let delta = atan2(longer.quadrature * held.wave - longer.wave * held.quadrature,
                          longer.wave * held.wave + longer.quadrature * held.quadrature)
        XCTAssertEqual(delta, Float.pi * 8 / 120, accuracy: 0.015)
        hand.config.settings.lfoAmount = 0
        _ = hand.frame([touch()], at: 273.0 / 120)
        XCTAssertNil(hand.active[1]?.neural?.articulation?.lfo)
    }

    func testSyncFollowsDuetAndALoopTakesPriority() throws {
        var hand = HandEngine()
        hand.config.settings.lfoSource = .sync
        let beat = FlowMeter(bpm: 121, beat: 4.25, running: true)
        _ = hand.frame([touch()], at: 10, duet: beat)
        _ = hand.frame([touch()], at: 10.01, duet: beat)
        let wave = try XCTUnwrap(hand.active[1]?.neural?.articulation?.lfo)
        XCTAssertEqual(wave.hz, 121.0 / 60, accuracy: 0.001)
        XCTAssertGreaterThan(wave.wave, 0)
        hand.transport = FlowTransport(bpm: 90, anchor: 9)
        _ = hand.frame([touch()], at: 10.02, duet: beat)
        XCTAssertEqual(hand.active[1]?.neural?.articulation?.lfo?.hz, 1.5)
    }

    @MainActor func testLiveSelectionRespectsLatchAndBlocksHeldKeyCycling() {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        s.capturing = true
        s.toggleLatch()
        s.playKey(PlayingKeys.chords[0], down: true)
        s.playKey(PlayingKeys.chords[0], down: false)
        s.capturing = false
        XCTAssertTrue(s.flowTrace.meter.running)
        s.capturing = true
        for key: UInt16 in [48, 24, 124, 124, 124] {
            XCTAssertTrue(s.handleLiveKey(key, repeating: false))
        }
        XCTAssertEqual(s.live.parameter.name, "Partner")
        XCTAssertTrue(s.handleLiveKey(126, repeating: true))
        XCTAssertEqual(s.flow.voice, .felt)
        for _ in 0..<3 { _ = s.handleLiveKey(124, repeating: false) }
        XCTAssertEqual(s.live.parameter.name, "Follow")
        XCTAssertEqual(s.live.parameter.read(s).0, "Latched")
        _ = s.handleLiveKey(125, repeating: false)
        XCTAssertTrue(s.flow.follow)
        s.release()
        XCTAssertFalse(s.flowTrace.meter.running)
        XCTAssertFalse(s.live.active)
    }

    func testClockSettingIsOptionalInOldSessions() throws {
        var old = try JSONDecoder().decode(NeuralSettings.self,
            from: Data(#"{"enabled":true,"depth":0.9,"profile":"Tide","motion":0.58,"coupling":0.86}"#.utf8))
        XCTAssertEqual(old.lfoSource, .hand)
        for source in MotionSource.allCases {
            old.lfoSource = source
            XCTAssertEqual(try JSONDecoder().decode(NeuralSettings.self, from: JSONEncoder().encode(old)), old)
        }
    }
}
