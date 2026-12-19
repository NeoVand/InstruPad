import Foundation
import Resonator
import XCTest

@testable import Instrument

final class SynthVoiceTests: XCTestCase {
    private struct Audio {
        var left, right: [Float]

        init(_ ptr: OpaquePointer, _ frames: Int) {
            left = .init(repeating: 0, count: frames)
            right = left
            rsRender(ptr, &left, &right, Int32(frames))
        }

        func rms(_ samples: [Float]) -> Double {
            sqrt(samples.reduce(0.0) { $0 + Double($1 * $1) } / Double(samples.count))
        }

        var level: Double { hypot(rms(left), rms(right)) / sqrt(2.0) }

        func difference(_ other: Self) -> Double {
            let l = rms(zip(left, other.left).map { $0 - $1 })
            let r = rms(zip(right, other.right).map { $0 - $1 })
            return hypot(l, r) / sqrt(2.0)
        }
    }

    // Fresh synth per pass for identical voice seeds, empty effects and no sample bank.
    private func render(
        _ engine: SynthEngine, _ sound: SynthDesign, bpm: Float = 120,
        skip: Int = 0, frames: Int = 11_520, start: BeatEvent? = nil, edit: ((OpaquePointer) -> Void)? = nil
    ) throws -> Audio {
        let ptr = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(ptr) }
        var controls = rsDefaults()
        controls.bpm = bpm
        controls.drive = 0
        controls.compression = 0
        controls.delay = 0
        controls.reverb = 0
        controls.vibrato = 0
        rsSet(ptr, controls)
        _ = Audio(ptr, 4096)  // settle control ramps
        if let start {
            Instrument.perform(start, on: ptr)
        } else {
            rsSynthOn(ptr, -20, Int32(engine.rawValue), 57, 0.8, 0.55, 0.5, 0.75, 0, -1,
                      sound.shape, RSLead, false, RSColor(), -1, 0)
        }
        if skip > 0 { _ = Audio(ptr, skip) }
        edit?(ptr)
        return Audio(ptr, frames)
    }

    func testEveryFactoryRecipeSoundsWithoutSamplesOrEffects() throws {
        XCTAssertGreaterThanOrEqual(SynthEngine.allCases.flatMap(\.recipes).count, 66)
        for engine in SynthEngine.allCases {
            XCTAssertFalse(engine.recipes.isEmpty, engine.title)
            for sound in engine.recipes {
                let name = "\(engine.title) / \(sound.name)"
                XCTAssertEqual(sound.macros.count, 4, name)
                XCTAssertTrue(sound.macros.allSatisfy { (0...1).contains($0) }, name)
                let audio = try render(engine, sound)
                XCTAssertGreaterThan(audio.level, 0.008, name)
                XCTAssertLessThan(audio.level, 0.25, name)
                XCTAssertTrue(audio.left.allSatisfy { abs($0) < 1 }, name)
                XCTAssertTrue(audio.right.allSatisfy { abs($0) < 1 }, name)
            }
        }
    }

    func testSharedPulseIncludesEveryEngineOnTheGrid() throws {
        let bank = try XCTUnwrap(SynthBank.collections.first { $0.title == "Shared pulse" })
        XCTAssertEqual(bank.sounds.count, 6)
        var voices = Set<SynthEngine>()
        for scene in bank.sounds {
            XCTAssertEqual(scene.layers.count, 3)
            let synced = scene.layers.filter { $0.settings.syncMode == .grid && $0.settings.depth > 0 }
            voices.formUnion(synced.compactMap(\.engine))
            XCTAssertGreaterThanOrEqual(Set(synced.map { $0.settings.rate }).count, 2, scene.name)
            XCTAssertEqual(try JSONDecoder().decode(Scene.self, from: JSONEncoder().encode(scene)), scene)
        }
        XCTAssertEqual(voices, Set(SynthEngine.allCases))
    }

    func testRecordedMacroMoveChangesHeldVoicesWithoutRestriking() throws {
        let a = SynthDesign(name: "Start", macros: [0.1, 0.24, 0.1, 0.2])
        let b = SynthDesign(name: "End", macros: [0.9, 0.78, 0.85, 0.8])
        for engine in SynthEngine.allCases {
            var layer = Layer(engine.rawValue, 0.75)
            layer.design = a
            var hit = Hit(id: -5, pitch: 57, velocity: 0.8, pressure: 0.55, slide: 0.5,
                          x: 0.5, layers: [layer], input: .keys)
            let start = BeatEvent(beat: 0, kind: .on, hit: hit)
            layer.design = b
            let data = try JSONEncoder().encode(hit.remix([layer]))
            let event = try JSONDecoder().decode(BeatEvent.self, from: data)
            XCTAssertEqual(event.previous?.layers.first?.design, a)
            XCTAssertEqual(event.hit.layers.first?.design, b)

            let baseline = try render(engine, a, skip: 7680, frames: 6144)
            let edited = try render(engine, a, skip: 7680, frames: 6144) { rsShape($0, -20, b.shape) }
            let replayed = try render(engine, a, skip: 7680, frames: 6144, start: start) { Instrument.perform(event, on: $0) }
            XCTAssertGreaterThan(edited.difference(baseline), baseline.level * 0.08, engine.title)
            // A second note-on would restart the envelope, phase and noise seed.
            XCTAssertLessThan(replayed.difference(edited), 1e-6, engine.title)
        }
    }

    func testFilterResponsesOnSustainedDrawbars() throws {
        func level(_ filter: ToneFilter, _ cutoff: Double) throws -> Double {
            let sound = SynthDesign(name: "Dry", filter: filter, cutoff: cutoff)
            return try render(.organ, sound, skip: 7680, frames: 4096).level
        }
        let dry = try level(.off, 0.05)
        XCTAssertEqual(try level(.off, 0.93), dry, accuracy: 1e-6)
        let low = try level(.low, 0.05)
        XCTAssertLessThan(low, dry * 0.25)
        XCTAssertLessThan(try level(.ladder, 0.05), low * 0.5)
        XCTAssertGreaterThan(try level(.low, 0.93), dry * 0.9)
        XCTAssertGreaterThan(try level(.high, 0.05), dry * 0.9)
        XCTAssertLessThan(try level(.high, 0.93), dry * 0.05)
        XCTAssertGreaterThan(try level(.band, 0.38), try level(.band, 0.93) * 4)
        XCTAssertLessThan(try level(.notch, 0.38), dry * 0.85)
    }

    func testPanLFOFollowsSessionTempoAndDivision() throws {
        // At 360 ms a quarter note sine is positive at 60 BPM, negative
        // at 120 BPM. Halving the division should yield the same second pass.
        var sound = SynthDesign(name: "Orbit", target: .pan, depth: 1, rate: .quarter)
        let slow = try render(.organ, sound, bpm: 60, skip: 15_360, frames: 4096)
        let fast = try render(.organ, sound, bpm: 120, skip: 15_360, frames: 4096)
        XCTAssertGreaterThan(slow.rms(slow.right), 2 * slow.rms(slow.left))
        XCTAssertGreaterThan(fast.rms(fast.left), 2 * fast.rms(fast.right))
        sound.rate = .eighth
        let eighth = try render(.organ, sound, bpm: 60, skip: 15_360, frames: 4096)
        XCTAssertLessThan(fast.difference(eighth), 1e-6)
    }

    func testLegacyLayersAndIndependentEditsSurviveReload() throws {
        let old = #"{"patch":17,"gain":0.8,"octave":0,"pan":0,"enabled":true,"route":"All inputs"}"#
        let upright = try JSONDecoder().decode(Layer.self, from: Data(old.utf8))
        XCTAssertEqual(upright, Layer(17, 0.8))
        XCTAssertNil(upright.engine)
        XCTAssertTrue(Scene.patches.indices.allSatisfy { !(19...24).contains($0) })

        var voice = Layer(SynthEngine.wave.rawValue, 0.4)
        voice.design = SynthEngine.wave.recipes[0]
        let original = Scene(name: "Split", layers: [upright, voice, voice])
        var edited = original
        edited.layers[2].design = SynthDesign(
            name: "Tides", macros: [0.15, 0.9, 0.55, 0.7], filter: .ladder, cutoff: 0.67,
            resonance: 0.42, sweep: 0.28, wave: .drift, target: .third, depth: 0.7, rate: .triplet)
        var playback = PlaybackSound()
        playback.change(from: original, to: edited, replacing: [])
        let data = try JSONEncoder().encode(playback)
        let restored = try JSONDecoder().decode(PlaybackSound.self, from: data)
        var note = Hit(id: 1, pitch: 60, velocity: 0.63, pressure: 0.52, slide: 0.3,
                       x: 0.4, layers: original.layers, input: .pad)
        restored.apply(to: &note, wide: false)
        XCTAssertEqual(note.layers, edited.layers)
        XCTAssertEqual(note.layers[1].design, SynthEngine.wave.recipes[0])
    }
}
