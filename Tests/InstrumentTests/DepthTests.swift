import Foundation
import Resonator
import XCTest

@testable import Instrument

final class DepthTests: XCTestCase {
    func testVoicingsRespectEveryScaleAndExplicitChord() {
        for scale in Scale.allCases {
            for root in [0, 2, 11] {
                let map = Keymap(root: root, scale: scale)
                let legal = Set(scale.steps.map { ($0 + root) % 12 })
                for key in 0...7 {
                    let chord = key == 7 ? Set<Int>() : Set(map.chord(key).map { $0 % 12 })
                    let allowed = chord.isEmpty ? legal : chord
                    var previous: DepthHarmony?
                    for i in 0..<map.count {
                        let melody = map.pitch(i)
                        let voices = DepthHarmony.voice(melody: melody, map: map, chord: chord, from: previous)
                        XCTAssertTrue(allowed.contains(voices.bow % 12))
                        XCTAssertTrue(allowed.contains(voices.wind % 12))
                        XCTAssertGreaterThanOrEqual(voices.wind - voices.bow, 4)
                        XCTAssertNotEqual(voices.bow, melody)
                        XCTAssertNotEqual(voices.wind, melody)
                        previous = voices
                    }
                }
            }
        }
        XCTAssertEqual(DepthHarmony.voice(melody: 62, map: Keymap()), DepthHarmony(bow: 57, wind: 66))
        XCTAssertEqual(DepthHarmony.voice(melody: 62, map: Keymap(scale: .minor)), DepthHarmony(bow: 57, wind: 65))
    }

    func testLiveNumberKeyRevoicesAStationaryFingerWithDuetOff() throws {
        let studio = Studio()
        studio.select(.silk)
        XCTAssertFalse(studio.flow.enabled)
        let finger = PadFinger(id: 1, x: 0.5, y: 0.5, pressure: 0.74, deepPress: 1, pressureStage: 2)
        studio.touches([finger])
        defer { studio.touches([]) }
        let first = try XCTUnwrap(studio.hits[.finger(1)])
        let key = PlayingKeys.chords[1]
        XCTAssertTrue(studio.playKey(key, down: true))
        let changed = try XCTUnwrap(studio.hits[.finger(1)])
        XCTAssertEqual(changed.id, first.id)
        XCTAssertNil(changed.strikes)
        let pair = try XCTUnwrap(changed.neural?.click?.harmony)
        XCTAssertNotEqual(pair, first.neural?.click?.harmony)
        let allowed = studio.keymap.chord(1).map { $0 % 12 }
        XCTAssertTrue(allowed.contains(pair.bow % 12))
        XCTAssertTrue(allowed.contains(pair.wind % 12))
        let saved = try PropertyListEncoder().encode(changed)
        let replay = try PropertyListDecoder().decode(Hit.self, from: saved)
        XCTAssertEqual(replay.neural?.click?.harmony, pair)
        XCTAssertTrue(studio.playKey(key, down: false))
    }

    private func render(_ ptr: OpaquePointer, count: Int = 12_000) -> [Float] {
        var l = [Float](repeating: 0, count: count)
        var r = l
        rsRender(ptr, &l, &r, Int32(count))
        return zip(l, r).map { ($0 + $1) * 0.5 }
    }

    // Windowed sinusoidal projection, relative to the energy of this part
    // of the take. Merely making the original note louder cannot pass.
    private func share(of midi: Int, in x: [Float]) -> Double {
        let omega = 2 * Double.pi * 440 * exp2(Double(midi - 69) / 12) / 48_000
        var a = 0.0
        var b = 0.0
        var energy = 0.0
        for (i, sample) in x.enumerated() {
            let u = Double(i)
            let v = Double(sample) * (1 - cos(2 * .pi * u / Double(x.count)))
            a += v * sin(omega * u)
            b += v * cos(omega * u)
            energy += v * v
        }
        return sqrt((a * a + b * b) / max(1e-15, energy * Double(x.count)))
    }

    func testBothSwitchesAddDistinctPitchesWithoutNeedingMoreLoad() throws {
        for enhanced in [false, true] {
            let synth = Synth(rate: 48_000)
            var hand = HandEngine()
            hand.config.layers = Scene.silk.layers
            hand.config.settings.enabled = enhanced
            hand.config.pressureCurve = enhanced ? .gentle : .balanced
            var pad = PadExpression(enhanced: enhanced)
            let first = PadFinger(id: 4, x: 0.5, y: 0.51, pressure: enhanced ? 0.74 : 0.30)
            var mix = Scene.silk.parameters(bpm: 90, volume: 0.74)
            mix.delay = 0
            mix.reverb = 0
            rsSet(synth.ptr, mix)
            _ = render(synth.ptr)
            var time = 0.0
            var note = 0
            func hold(_ stage: Int, _ value: Double) throws -> [Float] {
                let frame = try XCTUnwrap(
                    stage < 0 ? pad.update([first]) : pad.pressure(stage: stage, value: value, time: time))
                let event = try XCTUnwrap(hand.frame(frame, at: time).first)
                if stage < 0 { note = event.hit.id }
                XCTAssertEqual(event.hit.id, note)
                XCTAssertNil(event.hit.strikes)
                Instrument.perform(event, on: synth.ptr)
                _ = render(synth.ptr, count: 9600)
                time += 0.45
                return render(synth.ptr)
            }
            let solo = try hold(-1, 0)
            let bow = try hold(1, 0)
            let full = try hold(1, 1)
            let both = try hold(2, 0)
            let back = try hold(1, 1)
            let plain = try hold(0, 0)
            let a = [solo, bow, full, both, back, plain].map { share(of: 57, in: $0) }
            let f = [solo, bow, full, both, back, plain].map { share(of: 66, in: $0) }
            print("Depth enhanced=\(enhanced) A3 \(a), F♯4 \(f)")
            XCTAssertGreaterThan(a[1], max(0.04, a[0] * 5))
            XCTAssertGreaterThan(a[3], 0.035)
            XCTAssertGreaterThan(f[3], max(0.045, f[2] * 5))
            XCTAssertLessThan(f[4], f[3] * 0.35)
            XCTAssertLessThan(a[5], a[1] * 0.35)
        }
    }

    func testLegacyClicksDecodeAndPedalReleasesOnlyNewSection() throws {
        let legacy = try JSONDecoder().decode(ClickLayers.self, from: Data(#"{"stage":2,"body":0.6,"air":0.5}"#.utf8))
        XCTAssertNil(legacy.harmony)
        var hand = HandEngine()
        hand.config.pedal = true
        hand.config.settings.enabled = false
        let finger = PadFinger(id: 1, x: 0.5, y: 0.5, pressure: 0.72, pressureStage: 2)
        let onset = try XCTUnwrap(hand.frame([finger], at: 0).first)
        let relax = try XCTUnwrap(hand.frame([], at: 0.3).first)
        XCTAssertEqual(relax.kind, .move)
        XCTAssertEqual(relax.hit.id, onset.hit.id)
        XCTAssertNil(relax.hit.neural?.click)
        XCTAssertEqual(hand.lift().first?.kind, .off)
    }

    func testBriefDeepClickBetweenCallbacksAndIndividualMutes() throws {
        func play(body: Double, air: Double) throws -> [Float] {
            let synth = try XCTUnwrap(rsCreate(48_000))
            defer { rsDestroy(synth) }
            var hand = HandEngine()
            hand.config.layers = [Layer(18, 0.7)]
            hand.config.settings.bodyLevel = body
            hand.config.settings.airLevel = air
            var f = PadFinger(id: 1, x: 0.5, y: 0.5, pressure: 0.71)
            for (i, stage) in [0, 1, 2, 1].enumerated() {
                f.pressureStage = stage
                let t = i == 0 ? 0.0 : 0.2 + 0.0002 * Double(i)
                let event = try XCTUnwrap(hand.frame([f], at: t).first)
                Instrument.perform(event, on: synth)
                if i == 0 { _ = render(synth, count: 9600) }
            }
            return render(synth, count: 4608)
        }
        let dry = try play(body: 0, air: 0)
        let low = try play(body: 1, air: 0)
        let high = try play(body: 0, air: 1)
        XCTAssertGreaterThan(share(of: 57, in: low), share(of: 57, in: dry) + 0.04)
        XCTAssertGreaterThan(share(of: 66, in: high), share(of: 66, in: dry) + 0.04)
    }

    func testTenSilkContactsWithMovingClickInSmallBuffers() {
        let synth = Synth(rate: 48_000)
        var hand = HandEngine()
        hand.config.layers = Scene.silk.layers
        var l = [Float](repeating: 0, count: 64)
        var r = l
        var peak: Float = 0
        for tick in 0..<120 {
            var fingers = [PadFinger]()
            for i in 0..<10 {
                let u = Double(tick) / 120
                let x = hand.config.map.center(i) + 0.01 * sin(31 * u)
                fingers.append(
                    PadFinger(
                        id: i, x: x, y: 0.52, pressure: i == 4 ? 0.94 : 0.67,
                        pressureStage: tick / 10 % 3))
            }
            for e in hand.frame(fingers, at: Double(tick) / 120) {
                Instrument.perform(e, on: synth.ptr)
            }
            for _ in 0..<6 {
                rsRender(synth.ptr, &l, &r, 64)
                for i in l.indices { peak = max(peak, abs(l[i]), abs(r[i])) }
            }
            if tick == 0 { XCTAssertGreaterThan(peak, 0) }
        }
        print("Silk 10 touches, 64 frames, peak \(peak), render p95 \(rsRenderStats(synth.ptr).p95 * 100)%")
        XCTAssertGreaterThan(peak, 0.05)
        XCTAssertLessThan(peak, 0.79)
    }

    func testEveryPatchHasBothHarmoniesWithColorBypassed() {
        let synth = Synth(rate: 48_000)
        var mix = rsDefaults()
        mix.reverb = 0
        mix.delay = 0
        mix.drive = 0
        rsSet(synth.ptr, mix)
        _ = render(synth.ptr)
        for patch in Scene.patches.indices {
            rsPanic(synth.ptr)
            var hand = HandEngine()
            hand.config.layers = [Layer(patch, 0.72)]
            hand.config.settings.enabled = false
            for stage in 0...2 {
                let finger = PadFinger(id: 2, x: 0.5, y: 0.51, pressure: 0.74, pressureStage: stage)
                for event in hand.frame([finger], at: Double(stage) * 0.50) { Instrument.perform(event, on: synth.ptr) }
                _ = render(synth.ptr)
                let audio = render(synth.ptr)
                if stage == 1 { XCTAssertGreaterThan(share(of: 57, in: audio), 0.03, "Body on \(Scene.patches[patch])") }
                if stage == 2 { XCTAssertGreaterThan(share(of: 66, in: audio), 0.03, "Air on \(Scene.patches[patch])") }
            }
        }
    }

    @MainActor func testClickPreviewUsesTheSelectedSoundAndDoesNotRecord() throws {
        let s = Studio()
        s.loop.onSave = {}
        s.select(.silk)
        s.auditionClick(2)
        defer { s.release() }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.45))
        let hit = try XCTUnwrap(s.hits[.audition])
        XCTAssertEqual(hit.layers.first?.patch, 18)
        XCTAssertEqual(hit.neural?.click?.stage, 2)
        XCTAssertNotNil(hit.neural?.click?.harmony)
        XCTAssertTrue(s.loop.snapshot().isEmpty)
        s.touches([PadFinger(id: 10, x: 0.8, y: 0.4, pressure: 0.65)])
        XCTAssertNil(s.hits[.audition])
        XCTAssertFalse(s.auditioning)
    }
}
