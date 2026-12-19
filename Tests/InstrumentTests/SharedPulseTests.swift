import Foundation
import XCTest

@testable import Instrument

/// An editable two-hand example. No saved preferences, MIDI, samples or
/// backing tracks. Render its WAV with PAD_PULSE_DEMO=1 swift test --filter SharedPulseTests.
@MainActor final class SharedPulseTests: XCTestCase {
    private let bpm = 96
    private let map = Keymap(root: 2, scale: .major)
    private let pattern = ArpSettings(enabled: true, pattern: .bounce, rate: .eighth,
                                      octaves: 2, gate: 0.86, swing: 0.16, spread: 0.10)

    private func accompaniment(_ scene: Scene) -> [BeatEvent] {
        let clock = FlowTransport(bpm: bpm, anchor: 0)
        let seconds = 60.0 / Double(bpm)
        var notes = [BeatEvent](), pitches = [Int]()
        var arp = Arpeggiator(), serial = 50_000
        // Bm7, Gmaj7, Dmaj7, A7. Reach Em7 the second time around.
        for (bar, button) in [5, 3, 0, 4, 5, 3, 1, 4].enumerated() {
            let start = Double(bar * 4)
            pitches = map.chord(button, after: pitches)
            var keys = [Hit]()
            for (i, pitch) in pitches.enumerated() {
                let y = 0.36 + Double(i) * 0.06
                let key = Hit(id: 100 + bar * 10 + i, pitch: Double(pitch),
                              velocity: 0.578 + y * 0.15, pressure: 0.43, slide: y,
                              x: map.chordLane(for: pitch).map(map.center) ?? 0.5,
                              layers: scene.layers, source: map, input: .chords,
                              chordLevel: sqrt(3.0 / Double(pitches.count)))
                keys.append(key)
            }
            func add(_ events: [BeatEvent], at beat: Double) {
                for var event in events {
                    event.beat = beat
                    notes.append(event)
                }
            }
            add(arp.update(pattern, transport: clock, sources: keys, layers: scene.layers,
                           at: start * seconds, serial: &serial), at: start)
            let end = start + (bar == 7 ? 3.25 : 3.94)
            while let t = arp.deadline, t < end * seconds {
                add(arp.advance(at: t, serial: &serial), at: t / seconds)
            }
            add(arp.update(pattern, transport: clock, sources: [], layers: scene.layers,
                           at: end * seconds, serial: &serial), at: end)
        }
        return notes
    }

    private typealias Touch = (start: Double, length: Double, lane: Int, load: Double)
    private func bass(_ scene: Scene) -> [BeatEvent] {
        // Enter on the second bar and leave room for the turnaround.
        let roots: [Touch] = [
            (4.02, 2.87, 3, 0.56), (8.01, 2.31, 0, 0.55), (11.03, 0.53, 0, 0.47),
            (12.02, 2.76, 4, 0.56), (15.54, 0.32, 4, 0.49), (16.02, 3.08, 5, 0.59),
            (20.02, 2.47, 3, 0.57), (23.06, 0.63, 2, 0.51), (24.02, 2.87, 1, 0.56),
            (27.5, 0.44, 1, 0.49), (28.02, 1.71, 4, 0.54)
        ]
        return fingers(scene, roots, upper: false)
    }

    private func melody(_ scene: Scene) -> [BeatEvent] {
        // Upper half of the split pad. Rock the long notes, breathe between phrases.
        let line: [Touch] = [
            (2.53, 0.43, 0, 0.65), (3.02, 0.69, 1, 0.68), (3.84, 2.48, 2, 0.74),
            (6.48, 0.37, 1, 0.58), (6.95, 0.82, 0, 0.65), (8.08, 1.42, 4, 0.71),
            (9.56, 0.37, 2, 0.63), (10.03, 1.72, 1, 0.63), (12.56, 2.22, 4, 0.62),
            (16.05, 1.22, 5, 0.71), (17.43, 0.47, 4, 0.65), (17.99, 1.46, 2, 0.73),
            (19.52, 0.38, 1, 0.57), (20.04, 2.28, 0, 0.69), (22.48, 0.38, 1, 0.62),
            (22.97, 0.62, 2, 0.65), (24.07, 1.98, 3, 0.68), (26.24, 0.57, 2, 0.61),
            (26.96, 2.78, 1, 0.69), (30.04, 1.32, 0, 0.56)
        ]
        return fingers(scene, line, upper: true)
    }

    private func fingers(_ scene: Scene, _ line: [Touch], upper: Bool) -> [BeatEvent] {
        var hand = HandEngine()
        hand.config.map = map
        hand.config.layers = scene.layers
        hand.config.blend = scene.blend
        hand.config.splitOctaves = true
        var notes = [BeatEvent]()
        for i in 0..<(32 * 50) {
            let beat = Double(i) / 50, time = beat * 60 / Double(bpm)
            var contacts = [PadFinger]()
            for (id, n) in line.enumerated() where beat >= n.start && beat < n.start + n.length {
                let age = beat - n.start
                let arch = sin(.pi * age / n.length)
                let rock = upper ? unit((age - 0.55) / 0.48) * arch * sin(2 * .pi * 5.15 * time) : 0
                let load = n.load * (0.86 + 0.14 * arch)
                contacts.append(PadFinger(id: id + 1, x: map.center(n.lane) + 0.012 * rock,
                                          y: (upper ? 0.64 : 0.24) + 0.12 * arch, pressure: load,
                                          area: 0.13 + 0.34 * load, timestamp: time))
            }
            for var event in hand.frame(contacts, at: time) {
                event.beat = beat
                notes.append(event)
            }
        }
        return notes
    }

    func testMoonPool() throws {
        let studio = Studio()
        studio.loop.onSave = {}
        defer { studio.panic() }
        studio.loop.bpm = bpm
        studio.loop.bars = 8
        studio.keymap = map
        studio.splitOctaves = true
        studio.arp = pattern
        let keys = try XCTUnwrap(SynthBank.scenes.first { $0.name == "Moon Pool" })
        let lead = try XCTUnwrap(SynthBank.scenes.first { $0.name == "Wind Harp" })
        let undertone = try XCTUnwrap(SynthBank.scenes.first { $0.name == "Undercurrent" })
        studio.select(keys)
        studio.chordMix = 0.51
        let lower = accompaniment(keys), roots = bass(undertone), upper = melody(lead)
        XCTAssertEqual(lower.filter { $0.kind == .on }.count, 63)
        XCTAssertEqual(upper.filter { $0.kind == .on }.count, 20)
        studio.loop.load([lower, roots, upper], persist: false)
        let data = try JSONEncoder().encode(PerformanceFile(studio))
        let example = try PerformanceFile.decode(data)
        try studio.restorePerformance(example)
        studio.loop.undo()
        XCTAssertTrue(studio.loop.score.allSatisfy { $0.hit.upperRow != true })
        studio.loop.undo()
        XCTAssertTrue(studio.loop.score.allSatisfy { $0.hit.arpeggiated == true })
        studio.loop.redo()
        studio.loop.redo()
        XCTAssertEqual(studio.loop.score.count, lower.count + roots.count + upper.count)
        XCTAssertTrue(studio.loop.score.allSatisfy { $0.hit.layers[0].settings.syncMode == .grid })
        guard ProcessInfo.processInfo.environment["PAD_PULSE_DEMO"] == "1" else { return }
        let base = URL(fileURLWithPath: ".build/MoonPool")
        try data.write(to: base.appendingPathExtension("instrupad"), options: .atomic)
        try Bounce.write(studio.loop.score, beats: 32, bpm: bpm, parameters: studio.parameters,
                         to: base.appendingPathExtension("wav"))
    }
}
