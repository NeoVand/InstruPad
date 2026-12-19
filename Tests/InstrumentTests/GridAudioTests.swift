import AVFoundation
import Resonator
import XCTest

@testable import Instrument

final class GridAudioTests: XCTestCase {
    func testOldRecipeDefaultsToNoteAndAnEditTravelsWithOneLayer() throws {
        let bytes = Data(#"{"name":"Dawn","macros":[0.5,0.25,0,1],"filter":"Low pass","cutoff":0.65,"resonance":0.15,"sweep":0.5,"wave":"Sine","target":"Pan","depth":0.79,"rate":"1 bar"}"#.utf8)
        let original = try JSONDecoder().decode(SynthDesign.self, from: bytes)
        XCTAssertEqual(original.syncMode, .note)
        XCTAssertEqual(original.shape.grid, 0)
        var layer = Layer(SynthEngine.electric.rawValue, 0.42)
        layer.design = original
        var note = Hit(id: 1, pitch: 57, velocity: 0.8, pressure: 0.5, slide: 0.36, x: 0.3,
                       layers: [layer, layer], input: .keys)
        layer.design?.syncMode = .grid
        let event = note.remix([note.layers[0], layer])
        let replay = try JSONDecoder().decode(BeatEvent.self, from: JSONEncoder().encode(event))
        XCTAssertEqual(replay.hit.layers.map { $0.settings.shape.grid }, [0, 1])
        XCTAssertEqual(replay.previous?.layers.last?.design, original)
        layer.design?.syncMode = .note
        XCTAssertEqual(layer.design, original)
        XCTAssertNil((try JSONSerialization.jsonObject(with: JSONEncoder().encode(layer.design)) as? [String: Any])?["clock"])
    }

    /// Same actual arpeggiator, sixteen short gates, no pan spread. On
    /// Note we only hear the start of the sine. Grid must cross the field.
    func testPanTravelsAcrossSixteenthsWithoutMovingTheNotes() throws {
        var settings = ArpSettings(enabled: true, rate: .sixteenth, octaves: 1, gate: 0.67, swing: 0, spread: 0)
        settings.pattern = .up
        for mode in ModSync.allCases {
            var voice = Layer(SynthEngine.electric.rawValue, 0.76)
            var recipe = SynthEngine.electric.recipes[1]
            recipe.depth = 0.98
            recipe.rate = .bar
            recipe.syncMode = mode
            voice.design = recipe
            let notes = [50,57,61,66].map {
                Hit(id: $0, pitch: Double($0), velocity: 0.79, pressure: 0.59,
                    slide: 0.48, x: 0.5, layers: [voice], input: .chords)
            }
            var serial = 10, arp = Arpeggiator()
            var events = arp.update(settings, transport: .init(bpm: 120), sources: notes,
                                    layers: [voice], at: 0, serial: &serial)
            while let stamp = arp.deadline, stamp < 2 {
                for var event in arp.advance(at: stamp, serial: &serial) {
                    event.beat = stamp * 2
                    events.append(event)
                }
            }
            let attacks = events.filter { $0.kind == .on }
            XCTAssertEqual(attacks.map(\.beat), (0..<16).map { Double($0) * 0.25 })
            XCTAssertEqual(attacks.map(\.hit.pitch), (0..<16).map { notes[$0 % 4].pitch })
            XCTAssertEqual(events.count, 32)
            var dry = rsDefaults()
            dry.release = 0
            dry.reverb = 0
            dry.delay = 0
            dry.drive = 0
            dry.compression = 0
            let keep = ProcessInfo.processInfo.environment["PAD_GRID_AUDIO"] == "1"
            let url = keep ? URL(fileURLWithPath: ".build/Grid-\(mode.rawValue).wav")
                : FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
            defer { if !keep { try? FileManager.default.removeItem(at: url) } }
            try Bounce.write(events, beats: 4, bpm: 120, parameters: dry, to: url)
            let file = try AVAudioFile(forReading: url)
            let sound = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                      frameCapacity: AVAudioFrameCount(file.length)))
            try file.read(into: sound)
            let samples = try XCTUnwrap(sound.floatChannelData)
            func level(_ channel: Int, _ center: Int) -> Double {
                var energy = 0.0
                for i in (center - 9000)..<(center + 9000) {
                    let x = Double(samples[channel][i])
                    energy += x * x
                }
                return sqrt(energy / 18000)
            }
            let first = level(1, 24000) / level(0, 24000)
            let last = level(1, 72000) / level(0, 72000)
            if mode == .grid {
                XCTAssertGreaterThan(first, 2.2)
                XCTAssertLessThan(last, 0.45)
            } else {
                XCTAssertEqual(first, last, accuracy: 0.12)
                XCTAssertLessThan(first, 1.6)
            }
        }
    }

    @MainActor func testFreeArpAndLatchYieldToTransportWithoutResettingOnEachKey() {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        s.apply()
        let ptr = s.audio.synth.ptr
        func consume() -> Double {
            var l = [Float](repeating: 0, count: 128), r = l
            rsRender(ptr, &l, &r, 128)
            return s.gridBeat
        }
        rsGrid(ptr, 2.25)
        s.playKey(PlayingKeys.notes[0], down: true)
        XCTAssertGreaterThan(consume(), 2.25, "A direct note joins the current phase")
        s.arp = ArpSettings(enabled: true, source: .keyboard, hold: true)
        XCTAssertLessThan(consume(), 0.01, "A new free Arp run starts a bar")
        rsGrid(ptr, 1.25)
        s.playKey(PlayingKeys.notes[1], down: true)
        s.arp.rate = .sixteenth
        XCTAssertGreaterThan(consume(), 1.25)
        s.flow = FlowSettings(enabled: true, latch: true)
        XCTAssertLessThan(consume(), 0.1, "Duet now owns the beat")
        s.loop.play()
        rsGrid(ptr, 2.5)
        s.arp.enabled = false
        s.arp.enabled = true
        s.flow.latch = false
        s.flow.latch = true
        XCTAssertGreaterThan(consume(), 2.5, "The loop owns the beat")
    }

    // No main-thread mirror is attached. The first audio block should
    // already use the recording phase, even if the UI is busy.
    func testArmAndDisarmBeforeDirectTouch() {
        let output = Output(), hand = HandPipeline(output)
        let ptr = output.synth.ptr
        let finger = PadFinger(id: 7, x: 0.3, y: 0.5, pressure: 0.58)
        var left = [Float](repeating: 0, count: 64), right = left
        for armed in [false, true] {
            rsGrid(ptr, 3)
            hand.primeGrid(true)
            if !armed { hand.primeGrid(false) }
            hand.sync([finger])
            rsRender(ptr, &left, &right, 64)
            XCTAssertEqual(rsGridBeat(ptr), armed ? 0 : 3, accuracy: 0.02)
            rsGrid(ptr, 1)
            hand.sync([finger, PadFinger(id: 12, x: 0.64, y: 0.7, pressure: 0.47)])
            rsRender(ptr, &left, &right, 64)
            XCTAssertEqual(rsGridBeat(ptr), 1, accuracy: 0.02)
            hand.sync([])
        }
    }
}
