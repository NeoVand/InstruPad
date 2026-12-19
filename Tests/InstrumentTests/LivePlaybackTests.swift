import Resonator
import XCTest

@testable import Instrument

final class LivePlaybackTests: XCTestCase {
    private func note(_ id: Int, _ input: Routing = .pad) -> Hit {
        Hit(
            id: id, pitch: 62, velocity: 0.8, pressure: 0.67, slide: 0.43, x: 0.6,
            layers: Scene.library[0].layers, source: Keymap(), input: input)
    }

    private func held(_ hit: Hit, start: Double = 0, end: Double = 3) -> [BeatEvent] {
        [.init(beat: start, kind: .on, hit: hit), .init(beat: end, kind: .off, hit: hit)]
    }

    @MainActor func testKeyboardDownbeatAheadOfTimerStartsArmedTake() throws {
        let s = Studio()
        var now = 100.0
        let loop = Looper(ptr: s.audio.synth.ptr, uptime: { now })
        loop.onSave = {}
        defer { loop.stop() }
        loop.load([held(note(1))], persist: false)
        loop.bars = 1
        let length = Double(loop.beats) * loop.secondsPerBeat
        // Simulate a delayed main run loop. No Timer can run while this
        // synchronous keyboard callback is on the main thread.
        loop.play()
        loop.toggleRecord()
        XCTAssertTrue(loop.armed)
        now += length + 0.001
        for event in held(note(2, .keys)) { loop.record(event) }
        loop.stop()
        let take = try XCTUnwrap(loop.snapshot().last)
        XCTAssertEqual(loop.count, 2)
        XCTAssertEqual(take.map(\.kind), [.on, .off])
        XCTAssertEqual(take.first?.hit.id, 2)
        XCTAssertLessThan(try XCTUnwrap(take.first?.beat), 0.01)
    }

    @MainActor func testFilterEditsLeaveOtherTakesIntactThroughBounceAndRestore() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.loop.stop() }
        let initial = try XCTUnwrap(SynthBank.scenes.first)
        s.select(initial)
        var piano = note(1), variant = note(2), third = note(3)
        piano.layers = initial.layers
        variant.layers = piano.layers
        variant.layers[0].design = SynthEngine.electric.recipes[1]
        third.layers = Scene.silk.layers
        let original = [held(piano), held(variant), held(third)]
        s.loop.load(original, persist: false)
        s.loop.play()
        s.scene.layers[0].design?.cutoff = 0.275
        XCTAssertEqual(s.loop.sounding[-1]?.layers[0].design?.cutoff, 0.275)
        XCTAssertEqual(s.loop.sounding[-2]?.layers[0], variant.layers[0])
        XCTAssertEqual(s.loop.sounding[-3]?.layers[0], third.layers[0])
        let saved = try JSONEncoder().encode(s.loop.instruments)
        s.loop.stop()
        s.loop.load(original, persist: false,
                    instruments: try JSONDecoder().decode([PlaybackSound].self, from: saved))
        let resolved = s.loop.score.filter { $0.kind == .on }
        XCTAssertEqual(resolved.first { $0.hit.id == -1 }?.hit.layers[0].design?.cutoff, 0.275)
        XCTAssertEqual(resolved.first { $0.hit.id == -2 }?.hit.layers[0], variant.layers[0])
        XCTAssertEqual(resolved.first { $0.hit.id == -3 }?.hit.layers[0], third.layers[0])
        s.loop.play()
        s.selectPatch(SynthEngine.prism.rawValue, at: 0)
        XCTAssertTrue(s.loop.sounding.values.allSatisfy { $0.layers[0].engine == .prism })
    }

    @MainActor func testSwitchDuringGesturePreservesClockRoutingTouchAndLaterEvents() throws {
        let s = Studio()
        s.loop.onSave = {}
        var finger = note(3)
        finger.neural = NeuralTone(
            values: .init(repeating: 0.3), speed: 0.2, area: 0.4, deep: 0.6,
            stretchCents: 52)
        finger.touch = TouchDynamics(.init(id: 3, x: 0.5, y: 0.7, pressure: 0.65), curve: .gentle)
        var moved = finger
        moved.pressure = 0.95
        moved.slide = 0.2
        var phrase = held(finger)
        phrase.insert(.init(beat: 0.05, kind: .move, hit: moved), at: 1)
        s.loop.load([phrase, held(note(4, .chords), start: 0.15)], persist: false)
        defer { s.loop.stop() }
        s.playStop()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.065))
        XCTAssertGreaterThan(s.loop.position, 0.05)
        let beat = s.loop.position
        s.change(2)
        XCTAssertTrue(s.loop.playing)
        XCTAssertEqual(s.loop.position, beat)
        let playing = try XCTUnwrap(s.loop.sounding[-3])
        XCTAssertEqual(playing.layers.filter(\.enabled).map(\.patch), [12])
        XCTAssertEqual(playing.neural, moved.neural)
        XCTAssertEqual(playing.touch, moved.touch)
        XCTAssertEqual(playing.pressure, moved.pressure)
        XCTAssertEqual(playing.slide, moved.slide)
        XCTAssertEqual(playing.soundingPitch, moved.soundingPitch)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
        XCTAssertEqual(s.loop.sounding[-4]?.layers.filter(\.enabled).map(\.patch), [2, 4])
        s.keymap.root = 5
        let transposed = try XCTUnwrap(s.loop.sounding[-3]?.pitch)
        XCTAssertNotEqual(transposed, moved.pitch)
        s.scene.layers[0].patch = 11
        XCTAssertEqual(s.loop.sounding[-3]?.pitch, transposed)
        XCTAssertEqual(s.loop.sounding[-3]?.layers.first?.patch, 11)
        XCTAssertEqual(s.loop.sounding[-4]?.layers.filter(\.enabled).map(\.patch), [2, 4])
        XCTAssertTrue(s.loop.score.allSatisfy { $0.hit.layers[0].patch == 11 })
        XCTAssertEqual(s.loop.snapshot()[0][0].hit.layers, finger.layers)
        s.loop.restoreInstruments()
        XCTAssertEqual(s.loop.sounding[-3]?.layers, finger.layers)
        XCTAssertEqual(s.loop.sounding[-3]?.pitch, transposed)
        XCTAssertTrue(s.loop.playing)
    }

    func testMixEditsDoNotReplaceOtherPatchesAndOverdubKeepsOwnStack() throws {
        let s = Studio()
        s.loop.onSave = {}
        var part = note(20, .keys)
        part.layers = Scene.library[1].layers
        s.loop.load([held(part)], persist: false)
        s.loop.play()
        s.scene.layers[1].gain = 0.13
        XCTAssertEqual(s.loop.sounding[-20]?.layers.map(\.patch), part.layers.map(\.patch))
        XCTAssertEqual(s.loop.sounding[-20]?.layers[1].gain, 0.13)
        s.scene.layers[0].patch = 9
        XCTAssertEqual(s.loop.sounding[-20]?.layers.map(\.patch), [9, 4, 3])
        s.scene.layers[0].enabled = false
        XCTAssertEqual(s.loop.sounding[-20]?.layers[0].enabled, false)
        s.scene.layers[0].enabled = true
        XCTAssertEqual(s.loop.sounding[-20]?.layers[0].enabled, true)
        s.loop.stop()
        s.select(.undertow)
        s.loop.toggleRecord()
        let other = note(22)
        s.loop.record(.init(beat: 0, kind: .on, hit: other))
        s.loop.stop()
        let data = try JSONEncoder().encode(s.loop.instruments)
        let mix = try JSONDecoder().decode([PlaybackSound].self, from: data)
        s.loop.load(s.loop.snapshot(), persist: false, instruments: mix)
        XCTAssertEqual(s.loop.count, 2)
        XCTAssertEqual(s.loop.score.first { $0.hit.id == -22 }?.hit.layers, other.layers)
        XCTAssertEqual(s.loop.score.first { $0.hit.id == -20 }?.hit.layers.map(\.patch), [9, 4, 3])
        s.loop.play()
        XCTAssertEqual(s.loop.sounding[-20]?.layers.map(\.patch), [9, 4, 3])
        s.loop.undo()
        XCTAssertEqual(s.loop.instruments.count, 1)
        s.loop.undo()
        XCTAssertTrue(s.loop.instruments.isEmpty)
    }

    @MainActor func testLegacyDemoReselectionAndLoopBoundary() throws {
        let s = Studio()
        s.loop.onSave = {}
        var demo = Bounce.demo.filter { $0.beat < 4 }
        for i in demo.indices { demo[i].hit.input = nil }
        s.loop.bars = 1
        s.tempo(200)
        s.loop.load([demo], persist: false)
        s.loop.play()
        defer { s.loop.stop() }
        let bass = try XCTUnwrap(s.loop.sounding.values.first { $0.layers.count == 1 })
        let chord = try XCTUnwrap(s.loop.sounding.values.first { $0.layers.count == 3 })
        XCTAssertEqual(bass.layers[0].patch, 8)
        s.selectPatch(s.scene.layers[0].patch, at: 0)
        XCTAssertEqual(s.loop.sounding[bass.id]?.layers[0].patch, 2)
        s.select(.undertow)
        func patches(_ id: Int) -> [Int]? {
            s.loop.sounding[id]?.layers.filter(\.enabled).map(\.patch)
        }
        XCTAssertEqual(patches(bass.id), [16])
        XCTAssertEqual(patches(chord.id), [2, 4])
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.60))
        XCTAssertNil(patches(bass.id))
        XCTAssertNil(patches(chord.id))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.66))
        XCTAssertEqual(patches(bass.id), [16])
        XCTAssertEqual(patches(chord.id), [2, 4])
        s.loop.restoreInstruments()
        XCTAssertEqual(s.loop.sounding[bass.id]?.layers, bass.layers)
        XCTAssertEqual(s.loop.sounding[chord.id]?.layers, chord.layers)
    }

    func testOldRecordingAndShortDemoLayersUseNewRoutesAndStrikes() throws {
        let s = Studio()
        s.loop.onSave = {}
        var chord = note(5)
        chord.input = nil
        chord.pressure = 0.43
        chord.slide = 0.48
        let old = try JSONDecoder().decode(Hit.self, from: JSONEncoder().encode(chord))
        var first = note(7)
        first.layers = [Layer(4, 0.8)]
        var next = first
        next.pitch += 2
        next.strikes = 0
        var wide = next
        wide.pitch += 6
        var phrase = held(first)
        phrase.insert(.init(beat: 0.4, kind: .move, hit: next), at: 1)
        phrase.insert(.init(beat: 0.8, kind: .move, hit: wide), at: 2)
        s.loop.load([held(old), phrase], persist: false)
        s.loop.play()
        defer { s.loop.stop() }
        s.select(.undertow)
        XCTAssertEqual(s.loop.sounding[-5]?.layers.filter(\.enabled).map(\.patch), [2, 4])
        XCTAssertEqual(s.loop.sounding[-7]?.layers.filter(\.enabled).map(\.patch), [16])
        s.select(Scene.library[0])
        XCTAssertEqual(s.loop.score.first { $0.kind == .move }?.hit.strikes, 0b101)
        s.select(Scene.library[2])
        let steps = s.loop.score.filter { $0.kind == .move }
        XCTAssertEqual(steps[0].hit.strikes, 0b010)
        XCTAssertEqual(steps[1].hit.strikes, 0b011)
        s.loop.restoreInstruments()
        XCTAssertEqual(s.loop.sounding[-7]?.layers, first.layers)
    }

    func testAudioSwitchMatchesDirectSynthChangeWithNoRestart() throws {
        let ptr = try XCTUnwrap(rsCreate(48_000))
        let ref = try XCTUnwrap(rsCreate(48_000))
        defer {
            rsDestroy(ptr)
            rsDestroy(ref)
        }
        func render(_ synth: OpaquePointer) -> [Float] {
            var left = [Float](repeating: 0, count: 4800)
            var right = left
            rsRender(synth, &left, &right, 4800)
            return left + right
        }
        let loop = Looper(ptr: ptr)
        var original = note(19)
        original.layers = [Layer(0, 0.72)]
        let before = Scene(name: "A", layers: original.layers)
        let after = Scene(name: "B", layers: [Layer(7, 0.58)])
        loop.load([held(original)], persist: false)
        loop.play()
        rsOn(ref, -76, 0, 62, 0.8, 0.67, 0.43, 0.72, 0)
        XCTAssertTrue(render(ptr) == render(ref))
        loop.changeSound(from: before, to: after, replacing: [0])
        rsOn(ref, -76, 7, 62, 0.8, 0.67, 0.43, 0.58, 0)
        let switched = render(ptr)
        XCTAssertGreaterThan(switched.map(abs).max() ?? 0, 0.01)
        XCTAssertTrue(switched == render(ref))
        loop.stop()
        rsOff(ref, -76)
        XCTAssertTrue(render(ptr) == render(ref))
    }

    @MainActor func testAuditionDoesNotRestartOrStopWhenLayerChanges() throws {
        let s = Studio()
        s.discovering = true
        s.audition()
        defer { s.release() }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        let original = try XCTUnwrap(s.hits[.audition])
        s.scene.layers[0].patch = 7
        XCTAssertTrue(s.auditioning)
        XCTAssertEqual(s.hits[.audition]?.id, original.id)
        XCTAssertEqual(s.hits[.audition]?.layers[0].patch, 7)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.04))
        XCTAssertEqual(s.hits[.audition]?.layers[0].patch, 7)
    }
}
