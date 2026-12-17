import Resonator
import XCTest

@testable import Instrument

final class NeuralTests: XCTestCase {
    func testInferenceAndDSPControlOrderMatchTrainingReference() throws {
        struct Reference: Decodable {
            let referenceInput, referenceOutput: [Float]
        }
        let report = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tools/Neural/validation.json")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let reference = try decoder.decode(Reference.self, from: Data(contentsOf: report))
        guard reference.referenceInput.count == 28, reference.referenceOutput.count == 15 else {
            return XCTFail("Unexpected dimensions in validation.json")
        }
        let prediction = NeuralTone.predict(reference.referenceInput, depth: 0.625)
        let color = NeuralTone(values: prediction, speed: 0, area: 0, deep: 0).color
        let controls = [
            color.energy, color.focus, color.grain, color.air, color.width, color.vibrato, color.body,
            color.h1, color.h2, color.h3, color.h4, color.h5, color.h6, color.h7, color.h8,
        ]
        for i in controls.indices {
            XCTAssertEqual(controls[i], reference.referenceOutput[i], accuracy: 0.00002, "Output \(i)")
        }
        XCTAssertEqual(color.mix, 0.625)
    }

    func testTenFingersKeepIndependentVoicesWhenTheirOrderChanges() throws {
        var hand = HandEngine()
        let map = Keymap(root: 6, scale: .hirajoshi)
        hand.config.map = map
        var down: [PadFinger] = []
        for i in 0..<10 {
            let amount = Double(i + 1) / 11
            down.append(PadFinger(id: i, x: map.center(i), y: 1 - amount, pressure: amount, area: amount * 0.6))
        }
        let strikes = hand.frame(down, at: 1)
        XCTAssertEqual(strikes.filter { $0.kind == .on }.count, 10)
        let initial = hand.active
        XCTAssertEqual(Set(initial.values.map(\.id)).count, 10)
        XCTAssertEqual(Set(initial.values.compactMap { $0.neural?.values }).count, 10)

        let crossed = down.reversed().map {
            PadFinger(id: $0.id, x: 1 - $0.x, y: $0.y, pressure: $0.pressure, area: $0.area)
        }
        let moves = hand.frame(crossed, at: 1.08)
        XCTAssertEqual(moves.filter { $0.kind == .move }.count, 10)
        for finger in crossed {
            let hit = try XCTUnwrap(hand.active[finger.id])
            XCTAssertEqual(hit.id, initial[finger.id]?.id)
            XCTAssertEqual(hit.pitch, Double(map.pitch(map.index(finger.x))))
            let tone = try XCTUnwrap(hit.neural)
            XCTAssertEqual(tone.area, Float(finger.area))
            for i in 0..<16 {
                XCTAssertTrue((0...1).contains(tone.values[i]), "Finger \(finger.id) output \(i)")
            }
        }
        let released = hand.frame([], at: 1.1)
        XCTAssertEqual(Set(released.filter { $0.kind == .off }.map(\.hit.id)), Set(initial.values.map(\.id)))
        XCTAssertTrue(hand.active.isEmpty)
    }

    func testReversalHasMemoryAndDeepClickChangesArticulation() throws {
        let end = PadFinger(id: 2, x: 0.5, y: 0.35, pressure: 0.36, area: 0.3, velocityX: 1.2)
        let settings = NeuralSettings()
        func approach(_ velocity: Double) throws -> NeuralTone {
            var model = GestureModel()
            var start = end
            start.velocityX = velocity
            _ = model.predict([start], at: 1, settings: settings)
            return try XCTUnwrap(model.predict([end], at: 1.04, settings: settings)[2])
        }
        // Identical final samples. Only the previous direction differs.
        let steady = try approach(1.2)
        let reversed = try approach(-1.2)
        XCTAssertEqual(steady.speed, reversed.speed)
        XCTAssertGreaterThan(reversed.color.vibrato, steady.color.vibrato + 0.1)

        var light = end
        light.velocityX = 0
        var deep = light
        deep.deepPress = 1
        var model = GestureModel()
        let resting = try XCTUnwrap(model.predict([light], at: 2, settings: settings)[2])
        _ = model.predict([], at: 2.1, settings: settings)
        let accent = try XCTUnwrap(model.predict([deep], at: 3, settings: settings)[2])
        XCTAssertEqual(accent.deep, 1)
        XCTAssertGreaterThan(accent.color.energy, resting.color.energy + 0.1)
        XCTAssertGreaterThan(accent.color.grain, resting.color.grain + 0.1)
    }

    func testHandSpreadAndBroadContactRespectCoupling() throws {
        func anchor(otherX: Double, area: Double = 0.3, coupling: Double) throws -> NeuralTone {
            var model = GestureModel()
            let fingers = [
                PadFinger(id: 1, x: 0.16, y: 0.6, pressure: 0.5, area: 0.28),
                PadFinger(id: 2, x: otherX, y: 0.6, pressure: 0.36, area: area),
            ]
            let tones = model.predict(fingers, at: 1, settings: NeuralSettings(coupling: coupling))
            return try XCTUnwrap(tones[1])
        }
        let narrow = try anchor(otherX: 0.24, coupling: 1)
        let wide = try anchor(otherX: 0.92, coupling: 1)
        let broad = try anchor(otherX: 0.92, area: 0.99, coupling: 1)
        XCTAssertGreaterThan(wide.color.width, narrow.color.width + 0.15)
        XCTAssertGreaterThan(broad.color.body, wide.color.body + 0.1)
        XCTAssertEqual(try anchor(otherX: 0.24, coupling: 0), try anchor(otherX: 0.92, area: 0.99, coupling: 0))
    }

    func testPedalSeparatesSustainedNotesFromReusedContactIDs() throws {
        var hand = HandEngine()
        hand.config.pedal = true
        let finger = PadFinger(id: 7, x: 0.48, y: 0.61, pressure: 0.55)
        let first = try XCTUnwrap(hand.frame([finger], at: 1).first?.hit)
        XCTAssertTrue(hand.frame([], at: 1.1).isEmpty)
        XCTAssertTrue(hand.active.isEmpty)
        let second = try XCTUnwrap(hand.frame([finger], at: 1.2).first?.hit)
        XCTAssertNotEqual(first.id, second.id)
        let lifted = hand.lift()
        XCTAssertEqual(lifted.map(\.hit.id), [first.id])
        XCTAssertEqual(lifted.first?.kind, .off)
        XCTAssertTrue(hand.lift().isEmpty)
        XCTAssertEqual(hand.active[7]?.id, second.id)
        XCTAssertEqual(hand.reset().map(\.hit.id), [second.id])
        XCTAssertTrue(hand.reset().isEmpty)
    }

    func testStudioRemovesTheLastSustainedTouchWithoutDroppingTheKeyboard() throws {
        let studio = Studio()
        studio.loop.onSave = {}
        defer { studio.panic() }
        let key = InputID.key(0, 0)
        studio.begin(key, pitch: 60, x: 0.3, y: 0.35, pressure: 0.5, input: .keys)
        let keyboard = try XCTUnwrap(studio.hits[key])
        studio.sustain = true
        studio.touches([PadFinger(id: 3, x: 0.2, y: 0.45, pressure: 0.4)])
        let touch = try XCTUnwrap(studio.hits[.finger(3)])
        XCTAssertNotEqual(touch.id, keyboard.id)
        XCTAssertNotNil(touch.neural)
        XCTAssertNil(keyboard.neural)
        studio.touches([])
        XCTAssertNil(studio.hits[.finger(3)])
        XCTAssertEqual(studio.hits[key]?.id, keyboard.id)
        studio.sustain = false
        XCTAssertEqual(studio.hits[key]?.id, keyboard.id)
        studio.end(key)
        XCTAssertTrue(studio.hits.isEmpty)
    }

    func testNeuralBypassRendersTheOriginalSynth() throws {
        var hand = HandEngine()
        hand.config.layers = [Layer(0, 0.75)]
        let finger = PadFinger(id: 4, x: 0.32, y: 0.7, pressure: 0.78, area: 0.6, deepPress: 0.85)
        let enabled = try XCTUnwrap(hand.frame([finger], at: 1).first)
        var bypass = enabled
        bypass.hit.neural?.values[15] = 0
        var original = enabled
        original.hit.neural = nil

        func render(_ event: BeatEvent) throws -> [Float] {
            let synth = try XCTUnwrap(rsCreate(48_000))
            defer { rsDestroy(synth) }
            Instrument.perform(event, on: synth)
            var left = [Float](repeating: 0, count: 8192)
            var right = left
            rsRender(synth, &left, &right, 8192)
            return left + right
        }
        let dry = try render(original)
        let wet = try render(enabled)
        XCTAssertTrue(try render(bypass) == dry)
        XCTAssertTrue(wet.allSatisfy(\.isFinite))
        let difference = zip(wet, dry).reduce(Float.zero) { $0 + abs($1.0 - $1.1) }
        XCTAssertGreaterThan(difference / Float(wet.count), 0.0001)
    }

    func testPipelineAndStudioRetainPredictionsAcrossBypassAndLoopReload() throws {
        let studio = Studio()
        studio.loop.onSave = {}
        defer { studio.panic() }
        studio.loop.toggleRecord()
        let finger = PadFinger(id: 12, x: 0.18, y: 0.67, pressure: 0.41, area: 0.52, deepPress: 0.47)
        // Configure synchronously drains frames already enqueued by the sensor.
        studio.player.submit([finger])
        studio.neural.enabled.toggle()
        let bypass = try XCTUnwrap(studio.hits[.finger(12)])
        XCTAssertEqual(bypass.neural?.color.mix, 0)
        studio.neural.enabled.toggle()
        let restored = try XCTUnwrap(studio.hits[.finger(12)])
        XCTAssertEqual(restored.id, bypass.id)
        XCTAssertEqual(restored.pitch, bypass.pitch)
        XCTAssertEqual(restored.neural?.color.mix, Float(studio.neural.depth))
        studio.player.submit([PadFinger(id: 12, x: 0.91, y: 0.1, pressure: 0.86, velocityY: -0.7)])
        studio.player.sync([])
        XCTAssertTrue(studio.hits.isEmpty)
        XCTAssertTrue(try XCTUnwrap(studio.player.p95).isFinite)
        studio.loop.stop()

        let takes = studio.loop.snapshot()
        let notes = try XCTUnwrap(takes.first)
        XCTAssertEqual(notes.filter { $0.kind == .on }.count, 1)
        XCTAssertEqual(notes.filter { $0.kind == .off }.count, 1)
        XCTAssertTrue(notes.contains { $0.kind == .move && $0.hit.neural?.color.mix == 0 })
        XCTAssertTrue(notes.allSatisfy { $0.hit.neural != nil && $0.hit.id == restored.id })
        let data = try PropertyListEncoder().encode(takes)
        let decoded = try PropertyListDecoder().decode([[BeatEvent]].self, from: data)
        studio.neural.profile = .glass
        studio.keymap = Keymap(root: 5, scale: .minor)
        studio.loop.load(decoded, persist: false)
        XCTAssertEqual(studio.loop.score.map(\.hit.neural), notes.map(\.hit.neural))
        for event in studio.loop.score {
            XCTAssertTrue(studio.keymap.scale.steps.contains((Int(event.hit.pitch) - studio.keymap.root) % 12))
        }
    }
}
