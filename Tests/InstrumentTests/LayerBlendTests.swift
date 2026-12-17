import Foundation
import Resonator
import XCTest

@testable import Instrument

final class LayerBlendTests: XCTestCase {
    private func seaGlass() -> HandEngine {
        var hand = HandEngine()
        hand.config.layers = Scene.seaGlass.layers
        hand.config.blend = Scene.seaGlass.blend
        return hand
    }

    func testMorphHasContinuousPowerAndRiseKeepsFirstLayer() {
        for count in [2, 3] {
            var previous = SIMD3<Double>(1, 0, 0)
            for step in 0...1000 {
                let p = Double(step) / 1000
                let w = LayerBlend.morph.weights(at: p, count: count)
                XCTAssertEqual((w * w).sum(), 1, accuracy: 1e-10)
                XCTAssertLessThan(((w - previous) * (w - previous)).sum(), 0.0001)
                previous = w
                let rise = LayerBlend.rise.weights(at: p, count: count)
                XCTAssertEqual(rise[0], 1)
                XCTAssertGreaterThanOrEqual(rise[1], rise[2])
            }
            XCTAssertEqual(previous[count - 1], 1)
        }
    }

    func testOnlyEnabledSurfaceVoicesMoveAndModelCannotStealEndpoints() throws {
        var hand = seaGlass()
        _ = hand.frame([PadFinger(id: 1, x: 0.4, y: 0.6, pressure: 0.66)], at: 0)
        var hit = try XCTUnwrap(hand.active[1])
        hit.neural?.values[15] = 1
        hit.neural?.values[0] = 0
        let low = hit.layerPosition
        hit.neural?.values[0] = 1
        XCTAssertGreaterThan(hit.layerPosition - low, 0.05)
        hit.layers[1].enabled = false
        XCTAssertEqual(hit.layerGains[1], 0)
        XCTAssertGreaterThan(hit.layerGains[2], 0.12)
        hit.layers[0].gain = 0
        XCTAssertEqual(hit.layerGains, SIMD3(0, 0, hit.layers[2].gain))
        hit.layers = Scene.seaGlass.layers
        hit.input = .keys
        XCTAssertEqual(hit.layerGains, SIMD3(0.82, 0.72, 0.68))
        hit.input = .pad
        hit.blend = nil
        let older = try JSONDecoder().decode(Hit.self, from: JSONEncoder().encode(hit))
        XCTAssertEqual(older.layerGains, SIMD3(0.82, 0.72, 0.68))
        let scene = try JSONDecoder().decode(Scene.self, from: JSONEncoder().encode(Scene.seaGlass))
        XCTAssertEqual(scene.layerMode, .morph)
    }

    func testTwoHeldNotesChangeModeAndReverseWithoutAttacks() throws {
        let s = Studio()
        s.undertow()
        s.change(1)
        XCTAssertEqual(s.scene, Scene.seaGlass)
        let contacts = [
            PadFinger(id: 1, x: 0.2, y: 0.5, pressure: 0.2),
            PadFinger(id: 2, x: 0.8, y: 0.5, pressure: 1),
        ]
        s.touches(contacts)
        let a = try XCTUnwrap(s.hits[.finger(1)])
        let b = try XCTUnwrap(s.hits[.finger(2)])
        XCTAssertEqual(a.layerGains[2], 0)
        XCTAssertGreaterThan(b.layerGains[2], 0.67)
        for mode in [LayerBlend.stack, .rise, .morph] {
            s.scene.layerMode = s.scene.layerMode.next
            XCTAssertEqual(s.scene.layerMode, mode)
            let updated = try XCTUnwrap(s.hits[.finger(1)])
            XCTAssertEqual(a.id, updated.id)
            XCTAssertEqual(b.id, s.hits[.finger(2)]?.id)
            XCTAssertNil(updated.strikes)
            XCTAssertEqual(updated.layerGains[2], mode == .stack ? 0.68 : 0)
        }
        s.touches([])
    }

    func testLoopBypassesAndMixChangesAreReversible() throws {
        let s = Studio()
        s.loop.onSave = {}
        var hand = seaGlass()
        var attack = try XCTUnwrap(hand.frame([PadFinger(id: 4, x: 0.3, y: 0.6, pressure: 1)], at: 0).first)
        attack.hit.neural?.articulation?.tremolo = 0.84
        s.select(.seaGlass)
        s.loop.load([[attack, BeatEvent(beat: 3, kind: .off, hit: attack.hit)]], persist: false)
        s.loop.play()
        defer { s.loop.stop() }
        let id = -attack.hit.id
        let beat = s.loop.position
        XCTAssertEqual(s.loop.sounding[id]?.layerGains[0], 0)
        s.scene.layerMode = .stack
        XCTAssertEqual(s.loop.sounding[id]?.layerGains[0], 0.82)
        s.scene.layers[0].gain = 0.37
        s.scene.layerMode = .rise
        XCTAssertEqual(s.loop.score.first?.hit.layerGains[0], 0.37)
        s.neural.tremoloAmount = 0.53
        s.neural.tremoloBypassed = true
        s.echoBypassed = true
        XCTAssertEqual(s.loop.sounding[id]?.neural?.articulation?.tremolo, 0)
        XCTAssertEqual(s.loop.score.first?.hit.neural?.articulation?.tremolo, 0)
        XCTAssertEqual(s.parameters.delay, 0)
        s.neural.tremoloBypassed = false
        s.echoBypassed = false
        XCTAssertEqual(s.parameters.delay, Float(Scene.seaGlass.delay))
        XCTAssertEqual(s.neural.tremoloAmount, 0.53)
        XCTAssertEqual(s.loop.sounding[id]?.neural?.articulation?.tremolo, 0.84)
        XCTAssertEqual(s.loop.position, beat)
        s.loop.restoreInstruments()
        XCTAssertEqual(s.loop.sounding[id]?.layerGains[0], 0)
        XCTAssertEqual(s.loop.snapshot()[0][0].hit.blend, .morph)
    }

    func testMixerChangesPreserveBothKeyAndTouchAndRecordOnlyOneAttackEach() throws {
        let s = Studio()
        s.loop.onSave = {}
        s.select(.seaGlass)
        s.loop.toggleRecord()
        s.touches([PadFinger(id: 4, x: 0.5, y: 0.5, pressure: 0.58)])
        s.playKey(18, down: true)
        let finger = try XCTUnwrap(s.hits[.finger(4)])
        let key = try XCTUnwrap(s.hits[.key(18, 0)])
        let count = s.hits.count
        s.scene.layers[0].pan = 0.2
        s.scene.layers[1].gain = 0.3
        s.selectPatch(12, at: 2)
        XCTAssertEqual(s.hits[.finger(4)]?.id, finger.id)
        XCTAssertEqual(s.hits[.key(18, 0)]?.id, key.id)
        XCTAssertEqual(s.hits[.finger(4)]?.layers[1].gain, 0.3)
        XCTAssertEqual(s.hits[.key(18, 0)]?.layers.filter(\.enabled).map(\.patch), [12])
        s.select(.undertow)
        XCTAssertEqual(s.hits[.finger(4)]?.layers.filter(\.enabled).map(\.patch), [16])
        XCTAssertEqual(s.hits[.key(18, 0)]?.layers.filter(\.enabled).map(\.patch), [2, 4])
        s.touches([])
        s.playKey(18, down: false)
        s.loop.stop()
        let score = s.loop.score
        XCTAssertEqual(score.filter { $0.kind == .on }.count, count)
        XCTAssertEqual(score.filter { $0.kind == .off }.count, count)
        let captured = try PropertyListEncoder().encode(s.loop.snapshot())
        let tracks = try PropertyListDecoder().decode([[BeatEvent]].self, from: captured)
        XCTAssertTrue(tracks[0].contains { $0.previous != nil })
        s.loop.load(tracks, persist: false)
        s.loop.play()
        defer { s.loop.stop() }
        s.select(.seaGlass)
        let moves = s.loop.score.filter { $0.previous != nil }
        XCTAssertFalse(moves.isEmpty)
        for move in moves { XCTAssertEqual(move.previous?.layers, move.hit.layers) }
    }

    func testTenFingersAcrossThirtyLayers() {
        let synth = Synth(rate: 48000)
        var hand = seaGlass()
        var left = [Float](repeating: 0, count: 64)
        var right = left
        rsSet(synth.ptr, Scene.seaGlass.parameters(bpm: 96, volume: 0.72))
        var peak: Float = 0
        for tick in 0..<150 {
            let t = Double(tick) / 125
            var contacts = [PadFinger]()
            for i in 0..<10 {
                let x = hand.config.map.center(i)
                let p = 0.7 + 0.28 * sin(t * 6 + Double(i))
                contacts.append(PadFinger(id: i, x: x, y: 0.5, pressure: p))
            }
            for e in hand.frame(contacts, at: t) { Instrument.perform(e, on: synth.ptr) }
            for _ in 0..<6 {
                rsRender(synth.ptr, &left, &right, 64)
                for j in left.indices { peak = max(peak, abs(left[j]), abs(right[j])) }
            }
        }
        print("Sea Glass 30 layers, 64 frames, peak \(peak), render p95 \(rsRenderStats(synth.ptr).p95 * 100)%")
        XCTAssertEqual(hand.active.count, 10)
        XCTAssertGreaterThan(peak, 0.1)
        XCTAssertLessThan(peak, 1)
    }

    func testSeaGlassStudyIsOneSwellAndADuet() {
        let score = Bounce.seaGlassStudy()
        XCTAssertEqual(score.filter { $0.kind == .on }.count, 3)
        XCTAssertEqual(score.filter { $0.kind == .off }.count, 3)
        XCTAssertFalse(score.contains(where: \.repeatAttack))
        let opening = score.prefix { $0.beat < 8 }
        XCTAssertEqual(Set(opening.map { $0.hit.pitch }), [62])
        XCTAssertTrue(opening.allSatisfy { $0.hit.blend == .morph && $0.hit.strikes == nil })
        for slot in 0..<3 {
            XCTAssertTrue(opening.contains { $0.hit.layerGains[slot] > 0.64 })
        }
    }

    func testSoundReachesEachLayerInBothDirectionsWithoutReattacking() throws {
        let synth = Synth(rate: 48000)
        var hand = seaGlass()
        rsSet(synth.ptr, Scene.seaGlass.parameters(bpm: 96, volume: 0.7))
        var left = [Float](repeating: 0, count: 400)
        var right = left
        var starts = 0
        for (step, z) in [0.43, 0.63, 0.97, 0.63, 0.43].enumerated() {
            var meters = SIMD3<Float>.zero
            for tick in 0..<80 {
                let f = PadFinger(id: 4, x: 0.51, y: 0.5, pressure: z)
                let event = try XCTUnwrap(hand.frame([f], at: Double(step * 80 + tick) / 120).first)
                if event.kind == .on { starts += 1 }
                XCTAssertNil(event.hit.strikes)
                Instrument.perform(event, on: synth.ptr)
                rsRender(synth.ptr, &left, &right, 400)
                if tick > 55 {
                    let light = rsLights(synth.ptr)
                    meters += SIMD3(light.a, light.b, light.c)
                }
            }
            let target = [0, 1, 2, 1, 0][step]
            print("Sea Glass load \(z), layer peaks \(meters / 24)")
            XCTAssertGreaterThan(meters[target], 0.001)
            XCTAssertEqual(meters[target], meters.max())
        }
        XCTAssertEqual(starts, 1)
    }
}
