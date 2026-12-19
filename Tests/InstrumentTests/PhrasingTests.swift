import Foundation
import Resonator
import XCTest

@testable import Instrument

final class PhrasingTests: XCTestCase {
    func testTinyPositionDriftAllowsRepeatsWhilePitchHoldPreservesTremolo() {
        for mode in PitchMode.allCases {
            for locked in [true, false] {
                var hand = HandEngine()
                hand.config.map.mode = mode
                hand.config.settings.pressureRepeats.enabled = true
                hand.config.pitchHeld = locked
                var count = 0
                for i in 0...240 {
                    let t = Double(i) / 120
                    let f = PadFinger(
                        id: 8, x: 0.35 + 0.0001 * sin(19 * t), y: 0.4,
                        pressure: 0.65 + 0.25 * cos(8 * .pi * t))
                    if hand.frame([f], at: t).first?.repeatAttack == true { count += 1 }
                }
                XCTAssertEqual(count, locked ? 0 : 8, mode.rawValue)
            }
        }
    }

    func testArmingBetweenTwoAccentsCapturesANewVoiceAndShowsItsRhythm() throws {
        let s = try XCTUnwrap(rsCreate(48000))
        defer { rsDestroy(s) }
        let loop = Looper(ptr: s)
        let attacks = Bounce.phrasingStudy().filter { $0.repeatAttack }
        let first = try XCTUnwrap(attacks.first)
        let next = try XCTUnwrap(attacks.dropFirst().first { $0.hit.id == first.hit.id })
        loop.toggleRecord()
        loop.record(first)
        XCTAssertTrue(loop.recording)
        loop.record(next)
        loop.stop()
        let pass = try XCTUnwrap(loop.snapshot().first)
        XCTAssertEqual(pass.map(\.kind), [.on, .move, .off])
        XCTAssertEqual(loop.noteEdges.map(\.kind), [.on, .on, .off])
        loop.load([pass, pass], persist: false)
        let active = Set(loop.score.filter { $0.kind == .on }.map(\.hit.id))
        XCTAssertEqual(active.count, 2)
        XCTAssertEqual(Set(loop.score.filter { $0.kind == .off }.map(\.hit.id)), active)
        XCTAssertEqual(Set(loop.score.filter { $0.kind == .move }.map(\.hit.id)), active)
    }

    func testSustainDetachesLiftedFingerFromNextChord() throws {
        var hand = HandEngine()
        hand.config.pedal = true
        let fingers = [
            PadFinger(id: 4, x: 0.5, y: 0.2, pressure: 0.35),
            PadFinger(id: 5, x: 0.95, y: 0.4, pressure: 0.7),
        ]
        _ = hand.frame(fingers, at: 0)
        let release = hand.frame([], at: 0.3)
        XCTAssertEqual(release.count, 2)
        for change in release {
            XCTAssertEqual(change.kind, .move)
            XCTAssertEqual(change.hit.phrase?.link, 0)
            XCTAssertNil(change.hit.strikes)
            XCTAssertNil(change.hit.neural?.handLink)
        }
        XCTAssertEqual(hand.lift().count, 2)
    }

    func testSameFingerPlaysAWholePhraseWithoutBreakingTheBed() throws {
        var hand = HandEngine()
        hand.config.layers = [Layer(3, 0.6), Layer(4, 0.45), Layer(13, 0.25)]
        hand.config.settings.pressureRepeats.enabled = true
        var pad = PadExpression(enhanced: true)
        var score = [BeatEvent]()
        for i in 0...240 {
            let t = Double(i) / 120
            let moving = PadFinger(id: 1, x: 0.35, y: 0.4, pressure: 0.65 + 0.25 * cos(8 * .pi * t), timestamp: t)
            let quiet = PadFinger(id: 7, x: 0.78, y: 0.4, pressure: 0.46, timestamp: t)
            let frame = try XCTUnwrap(pad.update([moving, quiet]))
            score += hand.frame(frame, at: t)
        }
        score += hand.frame([], at: 2.01)
        let tape = try PropertyListEncoder().encode(score)
        let playback = try PropertyListDecoder().decode([BeatEvent].self, from: tape)
        XCTAssertEqual(playback.filter { $0.kind == .on }.count, 2)
        XCTAssertEqual(playback.filter { $0.kind == .off }.count, 2)
        let hits = playback.filter { $0.kind == .move && $0.hit.phrase?.repeated == true }
        XCTAssertEqual(hits.count, 8)
        for var e in hits {
            XCTAssertEqual(e.hit.id, score.first?.hit.id)
            XCTAssertEqual(e.hit.strikes, 0b101)
            XCTAssertGreaterThan(e.hit.velocity, 0.3)
            var edit = PlaybackSound()
            edit.change(from: Scene.library[0], to: .undertow, replacing: [0, 1, 2])
            edit.apply(to: &e.hit, wide: false)
            XCTAssertTrue((e.hit.strikes ?? 0) & 1 != 0)
        }
    }

    func testAcousticAndPluckedLayersKeepIndependentAttacks() throws {
        for mode in PitchMode.allCases {
            var hand = HandEngine()
            hand.config.map.mode = mode
            hand.config.layers = [Layer(13, 0.7), Layer(5, 0.45), Layer(0, 0.25)]
            let start = try XCTUnwrap(hand.frame([PadFinger(id: 1, x: 0.15, y: 0.3, pressure: 0.6)], at: 0).first)
            let slide = try XCTUnwrap(hand.frame([PadFinger(id: 1, x: 0.85, y: 0.3, pressure: 0.6)], at: 0.2).first)
            XCTAssertEqual(start.hit.id, slide.hit.id)
            XCTAssertGreaterThan(slide.hit.pitch - start.hit.pitch, 6)
            XCTAssertEqual(slide.hit.strikes ?? 0, [.snap, .strum].contains(mode) ? 0b111 : mode == .guided ? 0b010 : 0)
            if mode == .guided {
                var old = slide.hit
                old.phrase = nil
                old.updateStrikes(wide: true)
                XCTAssertEqual(old.strikes, 0b011)
            }
        }
    }

    func testSixBarsOfFingersAndAccents() {
        let score = Bounce.phrasingStudy()
        let violin = score.filter { $0.beat < 8 && $0.hit.touch != nil }
        XCTAssertEqual(violin.filter { $0.kind == .on }.count, 1)
        XCTAssertFalse(violin.contains { ($0.hit.strikes ?? 0) != 0 })
        let koto = score.filter { (8..<16).contains($0.beat) && $0.hit.touch != nil }
        XCTAssertEqual(koto.filter { $0.kind == .on }.count, 3)
        XCTAssertEqual(koto.filter { $0.kind == .move && $0.hit.strikes == 1 }.count, 13)
        XCTAssertTrue(score.contains { $0.beat > 16 && ($0.hit.phrase?.link ?? 0) > 0.8 })
        XCTAssertEqual(
            score.filter { $0.kind == .on }.map(\.hit.id).sorted(),
            score.filter { $0.kind == .off }.map(\.hit.id).sorted())
    }
}
