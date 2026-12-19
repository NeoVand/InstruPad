import XCTest
@testable import Instrument

final class ArpeggiatorTests: XCTestCase {
    private let parts = Scene.silk.layers
    private let tempo = FlowTransport(bpm: 120)
    private var triad: [Hit] {
        [50, 54, 57].enumerated().map { i, p in
            Hit(id: i * 2 + 2, pitch: Double(p), velocity: 0.8, pressure: 0.43, slide: 0.36,
                x: 0.2, layers: parts, source: Keymap(), input: .chords)
        }
    }

    func testPlayerOrdersAndStyles() throws {
        var a = ArpSettings(pattern: .up, octaves: 1)
        func order() -> [Double] { a.cycle([57, 50, 54]).map(\.pitch) }
        XCTAssertEqual(order(), [50, 54, 57])
        a.pattern = .down
        XCTAssertEqual(order(), [57, 54, 50])
        a.pattern = .bounce
        XCTAssertEqual(order(), [50, 54, 57, 54])
        a.pattern = .ends
        XCTAssertEqual(order(), [50, 54, 57, 57, 54, 50])
        a.pattern = .played
        XCTAssertEqual(order(), [57, 50, 54])
        a.pattern = .random
        XCTAssertEqual(order().sorted(), [50, 54, 57])
        a.pattern = .up
        a.style = .converge
        XCTAssertEqual(order(), [50, 57, 54])
        a.style = .diverge
        XCTAssertEqual(order(), [54, 57, 50])
        a.style = .thumb
        XCTAssertEqual(order(), [50, 54, 50, 57])
        a.style = .pinky
        XCTAssertEqual(order(), [50, 57, 54, 57])
        a.style = .straight
        a.octaves = 2
        XCTAssertEqual(order(), [50, 54, 57, 62, 66, 69])
        XCTAssertEqual(a.cycle([120, 120]).map(\.pitch), [120])
        XCTAssertEqual(try JSONDecoder().decode(ArpSettings.self, from: JSONEncoder().encode(a)), a)
    }

    func testWideGripInterleavesOctavesBeforePatternAndStyle() {
        let grip = [64.0, 50, 57]
        let rising = [50.0, 57, 62, 64, 69, 76]
        var settings = ArpSettings(pattern: .up, octaves: 2)
        func pitches() -> [Double] { settings.cycle(grip).map(\.pitch) }
        XCTAssertEqual(pitches(), rising)
        settings.pattern = .down
        XCTAssertEqual(pitches(), Array(rising.reversed()))
        settings.pattern = .bounce
        XCTAssertEqual(pitches(), rising + [69, 64, 62, 57])
        settings.pattern = .ends
        XCTAssertEqual(pitches(), rising + Array(rising.reversed()))
        settings.pattern = .played
        XCTAssertEqual(pitches(), [64, 50, 57, 76, 62, 69])
        settings.pattern = .up
        settings.style = .converge
        XCTAssertEqual(pitches(), [50, 76, 57, 69, 62, 64])
    }

    func testExplicitPitchWinsOctaveCollisionsWithoutRoundingTheBend() {
        let grip = [50.125, 62.25]
        let run = ArpSettings(pattern: .up, octaves: 3).cycle(grip)
        XCTAssertEqual(run.map(\.pitch), [50.125, 62.25, 74.25, 86.25])
        XCTAssertEqual(run.map(\.index), [0, 1, 1, 1])
        let shuffle = ArpSettings(pattern: .random, octaves: 3).cycle(grip)
        XCTAssertEqual(shuffle.sorted { $0.pitch < $1.pitch }, run)
        let bounce = ArpSettings(pattern: .bounce, octaves: 2).cycle([50, 62])
        XCTAssertEqual(bounce.map(\.pitch), [50, 62, 74, 62])
        XCTAssertEqual(bounce.map(\.index), [0, 1, 1, 1])
    }

    func testClockAndSwingAfterAnOffbeatAttack() throws {
        var player = Arpeggiator(), serial = 101
        var s = ArpSettings(enabled: true, gate: 0.5, swing: 0.6)
        let clock = FlowTransport(bpm: 120, anchor: 10)
        let attack = player.update(s, transport: clock, sources: triad, layers: parts, at: 10.1, serial: &serial)
        XCTAssertEqual(attack.map(\.kind), [.on])
        XCTAssertEqual(attack.first?.hit.pitch, 50)
        XCTAssertEqual(attack.first?.hit.velocity, triad[0].velocity)
        XCTAssertEqual(try XCTUnwrap(player.deadline), 10.2, accuracy: 1e-6)
        let off = player.advance(at: 10.2001, serial: &serial)
        XCTAssertEqual(off.map(\.kind), [.off])
        XCTAssertEqual(off.first?.hit.id, attack.first?.hit.id)
        XCTAssertEqual(try XCTUnwrap(player.deadline), 10.3, accuracy: 1e-6)
        let next = player.advance(at: 10.3001, serial: &serial)
        XCTAssertEqual(next.first?.hit.pitch, 54)
        XCTAssertEqual(player.playhead, 1)
        let late = player.advance(at: 12.01, serial: &serial)
        XCTAssertEqual(late.map(\.kind), [.off, .on])
        XCTAssertGreaterThan(try XCTUnwrap(player.deadline), 12.01)
        XCTAssertEqual(player.stop().map(\.kind), [.off])
        XCTAssertNil(player.deadline)
        s.rate = .eighthTriplet
        XCTAssertEqual(s.shuffle, 0)
        XCTAssertEqual(s.rate.stepsPerBeat, 3)
    }

    func testFractionalClockJoinsALongRunningSwungGridWithoutDrift() throws {
        var player = Arpeggiator(), serial = 101
        let settings = ArpSettings(enabled: true, rate: .sixtyFourth, gate: 0.5, swing: 0.75)
        let bpm = 127.375, anchor = 8_653.33
        let interval = 60 / (bpm * 16)
        let clock = FlowTransport(bpm: 127, anchor: anchor)
        // Join after 2,048 beats, one fifth of a step past a downbeat.
        let start = anchor + 32_768.2 * interval
        let first = player.update(settings, transport: clock, exactBPM: bpm, sources: triad, layers: parts,
                                  at: start, serial: &serial)
        XCTAssertEqual(first.map(\.kind), [.on])
        XCTAssertEqual(try XCTUnwrap(player.deadline), start + 0.525 * interval, accuracy: 1e-8)
        for i in 32_769...32_896 {
            let gate = try XCTUnwrap(player.deadline)
            XCTAssertEqual(player.advance(at: gate, serial: &serial).map(\.kind), [.off])
            let attack = try XCTUnwrap(player.deadline)
            let offset = Double(i) + (i.isMultiple(of: 2) ? 0 : 0.25)
            XCTAssertEqual(attack, anchor + offset * interval, accuracy: 1e-8)
            XCTAssertEqual(player.advance(at: attack, serial: &serial).map(\.kind), [.on])
            XCTAssertTrue(player.advance(at: attack, serial: &serial).isEmpty)
        }
    }

    func testTempoPivotKeepsGlideAndGateAtTheirMusicalPhase() throws {
        var player = Arpeggiator(), serial = 101
        let settings = ArpSettings(enabled: true, rate: .quarter, gate: 0.8, swing: 0, glide: 0.5)
        let slow = 95.75, fast = 177.125
        let before = 60 / slow, after = 60 / fast
        _ = player.update(settings, transport: FlowTransport(bpm: 96, anchor: 0), exactBPM: slow,
                          sources: triad, layers: parts, at: 0, serial: &serial)
        let second = try XCTUnwrap(player.advance(at: before, serial: &serial).last?.hit)
        let pivot = 1.17 * before
        _ = player.advance(at: pivot, serial: &serial)
        let clock = FlowTransport(bpm: 177, anchor: pivot - 1.17 * after)
        let edit = player.update(settings, transport: clock, exactBPM: fast, sources: triad, layers: parts,
                                 at: pivot, serial: &serial)
        XCTAssertTrue(edit.isEmpty)
        let halfway = try XCTUnwrap(player.advance(at: pivot + 0.08 * after, serial: &serial).first)
        XCTAssertEqual(halfway.kind, .move)
        XCTAssertEqual(halfway.hit.id, second.id)
        XCTAssertEqual(halfway.hit.pitch, 52, accuracy: 1e-8)
        _ = player.advance(at: pivot + 0.34 * after, serial: &serial)
        let gate = try XCTUnwrap(player.deadline)
        XCTAssertEqual(gate, pivot + 0.63 * after, accuracy: 1e-8)
        XCTAssertEqual(player.advance(at: gate, serial: &serial).map(\.kind), [.off])
        XCTAssertEqual(try XCTUnwrap(player.deadline), pivot + 0.83 * after, accuracy: 1e-8)
    }

    func testJoiningAnEarlierLatchAtTheSameSpeedDoesNotTriggerAnExtraAttack() throws {
        var player = Arpeggiator(), serial = 101
        let settings = ArpSettings(enabled: true, gate: 1, swing: 0)
        let start = player.update(settings, transport: tempo, sources: triad, layers: parts,
                                  at: 0, serial: &serial)
        let clock = FlowTransport(bpm: 120, anchor: -0.05)
        let edit = player.update(settings, transport: clock, exactBPM: 120, sources: triad, layers: parts,
                                 at: 0.22, serial: &serial)
        XCTAssertTrue(edit.isEmpty)
        XCTAssertEqual(player.sounding?.id, start.first?.hit.id)
        XCTAssertEqual(player.advance(at: 0.25, serial: &serial).map(\.kind), [.off])
        XCTAssertEqual(try XCTUnwrap(player.deadline), 0.45, accuracy: 1e-8)
    }

    func testSameRoundedTempoCannotReplayAPastDeadlineAndUnlatchPreservesPhase() throws {
        var player = Arpeggiator(), serial = 101
        let settings = ArpSettings(enabled: true, rate: .quarter, gate: 1, swing: 0)
        let clock = FlowTransport(bpm: 120, anchor: 0)
        let before = 60 / 119.9, after = 60 / 120.1
        let first = player.update(settings, transport: clock, exactBPM: 119.9, sources: triad, layers: parts,
                                  at: 100 * before, serial: &serial)
        // The same beat-zero anchor now places step 101 just in the past.
        let pivot = 100.95 * before
        let edit = player.update(settings, transport: clock, exactBPM: 120.1, sources: triad, layers: parts,
                                 at: pivot, serial: &serial)
        XCTAssertTrue(edit.isEmpty)
        XCTAssertEqual(player.sounding?.id, first.first?.hit.id)
        let gate = try XCTUnwrap(player.deadline)
        XCTAssertEqual(player.advance(at: gate, serial: &serial).map(\.kind), [.off])
        XCTAssertEqual(try XCTUnwrap(player.deadline), 102 * after, accuracy: 1e-8)
        let release = 101.25 * after
        XCTAssertTrue(player.update(settings, transport: tempo, sources: triad, layers: parts,
                                    at: release, serial: &serial).isEmpty)
        XCTAssertEqual(try XCTUnwrap(player.deadline), release + 0.75 * 0.5, accuracy: 1e-8)
    }

    func testFastFractionalClockDropsBacklogAndSkipsAnImminentSwungStep() throws {
        var player = Arpeggiator(), serial = 101
        let settings = ArpSettings(enabled: true, rate: .sixtyFourth, gate: 0.8, swing: 0.9)
        let bpm = 199.625, anchor = 1_000.0
        let interval = 60 / (bpm * 16)
        _ = player.update(settings, transport: FlowTransport(bpm: 200, anchor: anchor), exactBPM: bpm,
                          sources: triad, layers: parts, at: anchor, serial: &serial)
        let late = anchor + 1_000_001 * interval
        XCTAssertEqual(player.advance(at: late, serial: &serial).map(\.kind), [.off, .on])
        XCTAssertTrue(player.advance(at: late, serial: &serial).isEmpty)
        let gate = try XCTUnwrap(player.deadline)
        XCTAssertEqual(gate, late + 0.8 * interval, accuracy: 1e-8)
        XCTAssertEqual(player.advance(at: gate, serial: &serial).map(\.kind), [.off])
        XCTAssertEqual(try XCTUnwrap(player.deadline), anchor + 1_000_002 * interval, accuracy: 1e-8)
    }

    func testHoldSurvivesStaggeredReleaseAndReplacesOnNewGrip() throws {
        var player = Arpeggiator(), serial = 101
        var s = ArpSettings(enabled: true, octaves: 1, hold: true, swing: 0)
        func update(_ hits: [Hit], _ t: Double) -> [BeatEvent] {
            player.update(s, transport: tempo, sources: hits, layers: parts, at: t, serial: &serial)
        }
        XCTAssertEqual(update(triad, 0).last?.hit.pitch, 50)
        _ = update([triad[0]], 0.05)
        _ = update([triad[0]], 0.06)
        _ = update([], 0.1)
        XCTAssertEqual(player.advance(at: 0.25, serial: &serial).last?.hit.pitch, 54)
        _ = update([triad[2]], 0.32)
        _ = update([], 0.39)
        XCTAssertEqual(player.advance(at: 0.5, serial: &serial).last?.hit.pitch, 57)
        s.hold = false
        XCTAssertEqual(update([], 0.6).map(\.kind), [.off])
        XCTAssertFalse(player.running)
        XCTAssertNil(player.deadline)
    }

    func testFastLiftProtectsOnlyTheReleasedFingerAndOnlyOnLaterAttacks() throws {
        var player = Arpeggiator(), hand = HandEngine(), serial = 101
        let settings = ArpSettings(enabled: true, source: .touch, pattern: .up, octaves: 1, hold: true, swing: 0)
        var low = PadFinger(id: 1, x: 0.15, y: 0.5, pressure: 0.80, deepPress: 1, pressureStage: 2)
        var high = PadFinger(id: 2, x: 0.78, y: 0.5, pressure: 0.60)
        func update(_ fingers: [PadFinger], _ t: Double) -> [BeatEvent] {
            _ = hand.frame(fingers, at: t)
            return player.update(settings, transport: tempo, sources: Array(hand.active.values),
                                 layers: parts, at: t, serial: &serial)
        }
        let start = try XCTUnwrap(update([low, high], 0).first?.hit)
        XCTAssertEqual(start.neural?.click?.stage, 2)
        low.pressureStage = 0
        low.deepPress = 0
        low.pressure = 0.48
        _ = update([low, high], 0.016)
        low.pressure = 0.18
        let light = try XCTUnwrap(update([low, high], 0.032).last?.hit)
        XCTAssertEqual(light.touch, hand.active[low.id]?.touch)
        XCTAssertNotEqual(light.touch, start.touch)
        high.pressure = 0.91
        XCTAssertFalse(update([high], 0.043).contains { $0.kind == .on })
        XCTAssertFalse(player.handsOff)
        XCTAssertEqual(player.sounding?.touch, light.touch)
        let second = try XCTUnwrap(player.advance(at: 0.25, serial: &serial).last?.hit)
        XCTAssertEqual(second.touch, hand.active[high.id]?.touch)
        _ = update([], 0.31)
        XCTAssertTrue(player.handsOff)
        let repeated = try XCTUnwrap(player.advance(at: 0.5, serial: &serial).last?.hit)
        XCTAssertEqual(repeated.pitch, start.pitch)
        XCTAssertEqual(repeated.touch, start.touch)
        XCTAssertEqual(repeated.velocity, start.velocity)
        XCTAssertNil(repeated.neural?.click)
        let other = try XCTUnwrap(player.advance(at: 0.75, serial: &serial).last?.hit)
        XCTAssertEqual(other.touch, second.touch)
    }

    func testHoldRespectsDeliberateQuietPlayingAndExpiresOldPressureWithoutMoreFrames() throws {
        for (load, lift) in [(0.20, 0.14), (0.67, 0.03)] {
            var player = Arpeggiator(), serial = 101
            let settings = ArpSettings(enabled: true, source: .touch, hold: true, swing: 0)
            var hand = HandEngine()
            var finger = PadFinger(id: 1, x: 0.5, y: 0.4, pressure: 0.80)
            func update(_ fingers: [PadFinger], _ t: Double) {
                _ = hand.frame(fingers, at: t)
                _ = player.update(settings, transport: tempo, sources: Array(hand.active.values),
                                  layers: parts, at: t, serial: &serial)
            }
            update([finger], 0)
            finger.pressure = load
            update([finger], 0.02)
            let quiet = try XCTUnwrap(hand.active[1]?.touch)
            update([], lift)
            let held = try XCTUnwrap(player.advance(at: 0.25, serial: &serial).last?.hit)
            XCTAssertEqual(held.touch, quiet)
            XCTAssertEqual(held.velocity, quiet.velocity)
        }
    }

    func testHoldReleasesDeepClickAndBendOnceWithoutRetriggeringOrChangingDepth() throws {
        var player = Arpeggiator(), hand = HandEngine(), serial = 101
        let settings = ArpSettings(enabled: true, source: .touch, hold: true, swing: 0)
        let finger = PadFinger(id: 1, x: 0.5, y: 0.4, pressure: 0.79, deepPress: 1, pressureStage: 2)
        var hit = try XCTUnwrap(hand.frame([finger], at: 0).first?.hit)
        hit.neural?.stretchCents = 140
        hit.neural?.articulation?.vibratoCents = 19
        hit.neural?.articulation?.vibratoMix = 0.8
        hit.neural?.articulation?.tremolo = 0.72
        hit.neural?.articulation?.lfo = MotionWave(route: .pulse, hz: 5, depth: 0.5, wave: -0.5, quadrature: 0)
        func update(_ sources: [Hit], _ t: Double) -> [BeatEvent] {
            player.update(settings, transport: tempo, sources: sources, layers: parts,
                          blend: .rise, at: t, serial: &serial)
        }
        let start = try XCTUnwrap(update([hit], 0).first?.hit)
        XCTAssertNotNil(start.neural?.click?.harmony)
        XCTAssertEqual(start.soundingPitch, start.pitch + 1.4, accuracy: 1e-6)
        let release = update([], 0.08)
        XCTAssertEqual(release.map(\.kind), [.move])
        XCTAssertEqual(release.first?.hit.id, start.id)
        XCTAssertTrue(update([], 0.10).isEmpty)
        let next = player.advance(at: 0.25, serial: &serial)
        XCTAssertEqual(next.map(\.kind), [.off, .on])
        for event in release + next {
            XCTAssertFalse(event.repeatAttack)
            XCTAssertNil(event.hit.strikes)
            XCTAssertEqual(event.hit.soundingPitch, event.hit.pitch)
            XCTAssertEqual(event.hit.layerGains, start.layerGains)
            let tone = try XCTUnwrap(event.hit.neural)
            XCTAssertNil(tone.click)
            XCTAssertNil(tone.stretchCents)
            XCTAssertNil(tone.articulation?.lfo)
            XCTAssertEqual(tone.articulation?.tremolo, 0)
        }
    }

    func testHoldPreservesIndividualDepthThroughBlendEditsBetweenGates() throws {
        var player = Arpeggiator(), serial = 101
        var hand = HandEngine()
        hand.config.layers = Scene.seaGlass.layers
        _ = hand.frame([
            PadFinger(id: 1, x: 0.20, y: 0.45, pressure: 0.28),
            PadFinger(id: 2, x: 0.75, y: 0.45, pressure: 1),
        ], at: 0)
        let settings = ArpSettings(enabled: true, source: .touch, pattern: .up, octaves: 1, hold: true,
                                   gate: 0.5, swing: 0)
        func update(_ hits: [Hit], _ blend: LayerBlend?, _ t: Double) -> [BeatEvent] {
            player.update(settings, transport: tempo, sources: hits, layers: hand.config.layers,
                          blend: blend, at: t, serial: &serial)
        }
        let low = try XCTUnwrap(update(Array(hand.active.values), nil, 0).first?.hit)
        let deadline = player.deadline
        let edit = update([], .rise, 0.04)
        XCTAssertEqual(edit.map(\.kind), [.move])
        XCTAssertEqual(edit.first?.hit.id, low.id)
        XCTAssertEqual(edit.first?.previous?.layers, low.layers)
        XCTAssertEqual(edit.first?.hit.layerGains[2], 0)
        XCTAssertEqual(player.deadline, deadline)
        XCTAssertEqual(player.advance(at: 0.125, serial: &serial).map(\.kind), [.off])
        XCTAssertTrue(update([], .morph, 0.15).isEmpty)
        let high = try XCTUnwrap(player.advance(at: 0.25, serial: &serial).last?.hit)
        XCTAssertEqual(high.blend, .morph)
        XCTAssertEqual(high.touch, hand.active[2]?.touch)
        XCTAssertGreaterThan(high.layerGains[2], 0.67)
        let again = try XCTUnwrap(player.advance(at: 0.50, serial: &serial).last?.hit)
        XCTAssertEqual(again.blend, .morph)
        XCTAssertEqual(again.touch, low.touch)
        XCTAssertEqual(again.layerGains[2], 0)
        let restored = try XCTUnwrap(update([], nil, 0.53).first)
        XCTAssertEqual(restored.previous?.blend, .morph)
        XCTAssertNil(restored.hit.blend)
        XCTAssertEqual(restored.hit.layerGains, low.layerGains)
    }

    func testTouchBlendDoesNotRemixHeldKeysOrChords() throws {
        for source in [Routing.keys, .chords] {
            var player = Arpeggiator(), serial = 101
            let settings = ArpSettings(enabled: true, source: .all, pattern: .up, octaves: 1, hold: true, swing: 0)
            var key = triad[0], finger = triad[1]
            key.input = source
            finger.input = .pad
            func update(_ hits: [Hit], _ blend: LayerBlend?, _ t: Double) -> [BeatEvent] {
                player.update(settings, transport: tempo, sources: hits, layers: parts,
                              blend: blend, at: t, serial: &serial)
            }
            let first = try XCTUnwrap(update([key, finger], nil, 0).first?.hit)
            XCTAssertEqual(first.input, source)
            XCTAssertTrue(update([], .rise, 0.05).isEmpty)
            XCTAssertEqual(player.advance(at: 0.25, serial: &serial).last?.hit.blend, .rise)
            let next = try XCTUnwrap(player.advance(at: 0.50, serial: &serial).last?.hit)
            XCTAssertEqual(next.input, source)
            XCTAssertNil(next.blend)
            XCTAssertEqual(next.layerGains, first.layerGains)
        }
    }

    func testHeldTouchRecordsModeAndPresetChangesOnOneStep() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        s.select(.silk)
        s.arp = ArpSettings(enabled: true, source: .touch, rate: .quarter, hold: true, swing: 0)
        s.loop.toggleRecord()
        s.touches([PadFinger(id: 1, x: 0.5, y: 0.4, pressure: 0.53)])
        s.touches([])
        let start = try XCTUnwrap(s.arpVoice)
        s.scene.layerMode = .rise
        XCTAssertEqual(s.arpVoice?.blend, .rise)
        s.select(.seaGlass)
        XCTAssertEqual(s.arpVoice?.blend, .morph)
        XCTAssertEqual(s.arpVoice?.layers.map(\.patch), Scene.seaGlass.layers.map(\.patch))
        s.scene.layerMode = .stack
        XCTAssertEqual(s.arpVoice?.id, start.id)
        s.arp.hold = false
        s.loop.stop()
        let take = try XCTUnwrap(s.loop.snapshot().first)
        XCTAssertEqual(take.filter { $0.kind == .on }.map(\.hit.id), [start.id])
        XCTAssertEqual(take.filter { $0.kind == .off }.map(\.hit.id), [start.id])
        let edits = take.filter { $0.previous != nil }
        XCTAssertEqual(edits.map(\.hit.blend), [.rise, .morph, nil])
        XCTAssertEqual(edits.map { $0.previous?.blend }, [nil, .rise, .morph])
        XCTAssertTrue(edits.allSatisfy {
            $0.kind == .move && $0.hit.id == start.id && $0.hit.touch == start.touch && $0.hit.strikes == nil
        })
    }

    func testOneFingerHarmonyAndContinuousExpression() throws {
        var player = Arpeggiator(), serial = 101
        var hand = HandEngine()
        var finger = PadFinger(id: 3, x: 0.025, y: 0.48, pressure: 0.45)
        let settings = ArpSettings(enabled: true, source: .touch, octaves: 1, swing: 0)
        func press(_ t: Double) -> [BeatEvent] {
            _ = hand.frame([finger], at: t)
            return player.update(settings, transport: tempo, sources: Array(hand.active.values),
                                 layers: parts, at: t, serial: &serial)
        }
        let first = try XCTUnwrap(press(0).first?.hit)
        let map = try XCTUnwrap(first.source)
        finger.pressure = 0.88
        let move = try XCTUnwrap(press(0.02).first)
        XCTAssertEqual(move.kind, .move)
        XCTAssertEqual(move.hit.id, first.id)
        XCTAssertEqual(move.hit.pressure, hand.active[3]?.pressure)
        XCTAssertNotNil(move.hit.neural)
        XCTAssertEqual(move.hit.velocity, first.velocity)
        let third = try XCTUnwrap(player.advance(at: 0.25, serial: &serial).last?.hit)
        XCTAssertEqual(third.velocity, move.hit.touch?.velocity)
        XCTAssertGreaterThan(third.velocity, first.velocity)
        finger.pressure = 0.56
        let relax = try XCTUnwrap(press(0.28).first)
        XCTAssertEqual(relax.kind, .move)
        XCTAssertEqual(relax.hit.velocity, third.velocity)
        let fifth = try XCTUnwrap(player.advance(at: 0.5, serial: &serial).last?.hit)
        XCTAssertEqual(fifth.velocity, relax.hit.touch?.velocity)
        XCTAssertLessThan(fifth.velocity, third.velocity)
        XCTAssertLessThan(first.pitch, third.pitch)
        XCTAssertLessThan(third.pitch, fifth.pitch)
        for hit in [first, third, fifth] {
            XCTAssertTrue(map.scale.steps.contains((Int(hit.pitch) - map.root) % 12))
            XCTAssertEqual(hit.input, .pad)
        }
        XCTAssertEqual(player.stop().last?.hit.id, fifth.id)
        XCTAssertTrue(player.advance(at: 100, serial: &serial).isEmpty)
    }

    func testOctaveSplitFollowsTheUpperFingerOnItsOwnPitchAndOctave() throws {
        var player = Arpeggiator(), serial = 101
        var hand = HandEngine()
        hand.config.splitOctaves = true
        let low = PadFinger(id: 1, x: 0.04, y: 0.23, pressure: 0.45)
        var high = PadFinger(id: 2, x: 0.04, y: 0.81, pressure: 0.84)
        let settings = ArpSettings(enabled: true, source: .touch, pattern: .up, octaves: 2, swing: 0)
        func press(_ t: Double) -> [BeatEvent] {
            _ = hand.frame([low, high], at: t)
            return player.update(settings, transport: tempo, sources: Array(hand.active.values),
                                 layers: parts, at: t, serial: &serial)
        }
        let root = try XCTUnwrap(press(0).first?.hit)
        XCTAssertEqual(player.score, [50, 62, 74])
        XCTAssertEqual(root.upperRow, false)
        let upper = try XCTUnwrap(player.advance(at: 0.25, serial: &serial).last?.hit)
        XCTAssertEqual(upper.pitch, 62)
        XCTAssertEqual(upper.upperRow, true)
        XCTAssertEqual(upper.touch, hand.active[high.id]?.touch)
        high.pressure = 0.60
        let move = try XCTUnwrap(press(0.28).first)
        XCTAssertEqual(move.hit.id, upper.id)
        XCTAssertEqual(move.hit.pressure, high.pressure)
        let copy = try XCTUnwrap(player.advance(at: 0.5, serial: &serial).last?.hit)
        XCTAssertEqual(copy.pitch, 74)
        XCTAssertEqual(copy.touch, hand.active[high.id]?.touch)
        XCTAssertLessThan(copy.velocity, upper.velocity)
    }

    func testAllInputsAsPlayedRespectsChronologyAcrossIndependentIDPools() {
        var player = Arpeggiator(), serial = 101
        let s = ArpSettings(enabled: true, source: .all, pattern: .played, octaves: 1, swing: 0)
        var key = triad[0], pad = triad[1]
        key.input = .keys
        key.id = 1024
        pad.input = .pad
        pad.id = 1001
        _ = player.update(s, transport: tempo, sources: [key], layers: parts, at: 0, serial: &serial)
        _ = player.update(s, transport: tempo, sources: [pad, key], layers: parts, at: 0.02, serial: &serial)
        let next = player.advance(at: 0.25, serial: &serial).last
        XCTAssertEqual(next?.hit.input, .pad)
        XCTAssertEqual(next?.hit.pitch, pad.pitch)
        XCTAssertEqual(player.score, [key.pitch, pad.pitch])
    }

    func testTouchChordsStayInScaleAcrossRegisters() {
        let s = ArpSettings(enabled: true, source: .touch, pattern: .up, octaves: 1)
        var serial = 101
        for scale in Scale.allCases {
            let map = Keymap(root: 11, octave: 0, scale: scale)
            for lane in 0..<map.count {
                var player = Arpeggiator()
                var hit = triad[0]
                hit.input = .pad
                hit.source = map
                hit.pitch = Double(map.pitch(lane))
                _ = player.update(s, transport: tempo, sources: [hit], layers: parts, at: 0, serial: &serial)
                XCTAssertEqual(Set(player.score).count, 3, "\(scale) \(lane)")
                XCTAssertEqual(player.score.first, hit.pitch)
                for pitch in player.score {
                    XCTAssertTrue(scale.steps.contains((Int(pitch) - map.root) % 12))
                }
            }
        }
    }

    func testGlideUsesMovesAndLayerUpdatesDoNotRetrigger() throws {
        var player = Arpeggiator(), serial = 101
        let s = ArpSettings(enabled: true, swing: 0, glide: 0.2)
        _ = player.update(s, transport: tempo, sources: triad, layers: parts, at: 0, serial: &serial)
        let attack = try XCTUnwrap(player.advance(at: 0.25, serial: &serial).last)
        XCTAssertEqual(attack.hit.pitch, 50)
        let moving = try XCTUnwrap(player.advance(at: 0.275, serial: &serial).last)
        XCTAssertEqual(moving.kind, .move)
        XCTAssertEqual(moving.hit.pitch, 52, accuracy: 1e-6)
        XCTAssertEqual(moving.hit.id, attack.hit.id)
        XCTAssertEqual(player.advance(at: 0.31, serial: &serial).last?.hit.pitch, 54)
        var edit = parts
        edit[0].gain = 0.22
        let events = player.update(s, transport: tempo, sources: triad, layers: edit, at: 0.32, serial: &serial)
        XCTAssertEqual(events.map(\.kind), [.move])
        XCTAssertNotNil(events.first?.previous)
        XCTAssertEqual(events.first?.hit.layers[0].gain, 0.22)
        XCTAssertEqual(events.first?.hit.id, attack.hit.id)
    }

    func testRecordingCapturesStepsWithoutSourceChordOrDuplicateTouch() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        s.arp.enabled = true
        s.loop.toggleRecord()
        let key = PlayingKeys.chords[0]
        s.playKey(key, down: true)
        XCTAssertEqual(s.hits.count, 3)
        XCTAssertEqual(s.surfaceNotes.count, 1)
        let lead = try XCTUnwrap(s.arpVoice)
        XCTAssertEqual(s.surfaceNotes.first?.id, lead.id)
        s.playKey(key, down: false)
        XCTAssertNil(s.arpVoice)
        s.loop.stop()
        let take = try XCTUnwrap(s.loop.snapshot().first)
        XCTAssertEqual(take.filter { $0.kind == .on }.map(\.hit.id), [lead.id])
        XCTAssertEqual(take.filter { $0.kind == .off }.map(\.hit.id), [lead.id])
    }

    func testLiveRoutingChangesAndPanicClearHold() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        let key = PlayingKeys.notes[0]
        s.arp.enabled = true
        s.playKey(key, down: true)
        XCTAssertNil(s.arpVoice)
        s.arp.source = .keyboard
        XCTAssertEqual(s.arpVoice?.input, .keys)
        s.arp.source = .touch
        XCTAssertNil(s.arpVoice)
        s.playKey(key, down: false)
        s.touches([PadFinger(id: 1, x: 0.3, y: 0.5, pressure: 0.76)])
        XCTAssertEqual(s.arpVoice?.input, .pad)
        s.arp.hold = true
        s.touches([])
        XCTAssertNotNil(s.arpVoice)
        XCTAssertTrue(s.hits.isEmpty)
        s.panic()
        XCTAssertNil(s.arpVoice)
        XCTAssertTrue(s.surfaceNotes.isEmpty)
        s.arp.gate = 0.57
        XCTAssertNil(s.arpVoice)
    }

    func testLiveClockKeepsRecordingAfterReleaseAndStopsCleanly() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        s.tempo(180)
        s.arp = ArpSettings(enabled: true, pattern: .up, rate: .sixteenth, hold: true, swing: 0)
        s.loop.toggleRecord()
        let key = PlayingKeys.chords[0]
        s.playKey(key, down: true)
        s.playKey(key, down: false)
        let timeout = Date().addingTimeInterval(2)
        while (s.arpStep ?? 0) < 3 && Date() < timeout {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertGreaterThanOrEqual(s.arpStep ?? 0, 3)
        s.arp.hold = false
        XCTAssertNil(s.arpVoice)
        XCTAssertNil(s.arpStep)
        XCTAssertTrue(s.arpScore.isEmpty)
        s.loop.stop()
        let take = try XCTUnwrap(s.loop.snapshot().first)
        let on = take.filter { $0.kind == .on }
        let off = take.filter { $0.kind == .off }
        XCTAssertGreaterThanOrEqual(on.count, 4)
        XCTAssertEqual(on.map(\.hit.id), off.map(\.hit.id))
        XCTAssertEqual(Set(on.map(\.hit.id)).count, on.count)
        XCTAssertTrue(on.allSatisfy { $0.hit.arpeggiated == true })
    }
}
