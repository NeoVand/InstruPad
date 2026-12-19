import AVFoundation
import Resonator
import XCTest

@testable import Instrument

/// Synthetic 120 Hz contacts enter the real hand model. All measurements
/// come from stereo WAVs without normalization or a running audio engine.
@MainActor final class PressureFitAudioTests: XCTestCase {
    private let map = Keymap(root: 2, scale: .major)
    private let bpm = 96
    private let hz = 120.0

    // One short-travel press, including a little shake in both plateaus.
    // Feather contact, rise over 560 ms, hold, then unload before lifting.
    private func swell(_ t: Double) -> PadFinger {
        let ramp = unit((t - 0.28) / 0.56) * unit((1.30 - t) / 0.15)
        let load = 0.24 + 0.44 * ramp + 0.003 * sin(37 * t)
        return PadFinger(id: 1, x: map.center(2), y: 0.67, pressure: load,
                         area: 0.16 + 0.23 * load, timestamp: t)
    }

    private func fit() throws -> PressureCurve {
        var capture = PressureSwell()
        for frame in 0..<156 {
            let t = Double(frame) / hz
            capture.observe(swell(t).load, at: t)
        }
        return try capture.finish(at: 1.30).get()
    }

    private func play(_ frames: [[PadFinger]], curve: PressureCurve) -> [BeatEvent] {
        var hand = HandEngine()
        hand.config.layers = Scene.silk.layers
        hand.config.blend = Scene.silk.blend
        hand.config.map = map
        hand.config.splitOctaves = true
        hand.config.pressureCurve = curve
        var score = [BeatEvent]()
        for (frame, contacts) in frames.enumerated() {
            let t = Double(frame) / hz
            for var event in hand.frame(contacts, at: t) {
                event.beat = t * Double(bpm) / 60
                score.append(event)
            }
        }
        XCTAssertTrue(hand.active.isEmpty)
        return score
    }

    private struct Audio {
        let bytes: Data
        let power: [Double]
        let peak: Double

        func dB(_ seconds: Range<Double>? = nil) -> Double {
            let range = seconds.map { Int($0.lowerBound * 48_000)..<Int($0.upperBound * 48_000) }
                ?? power.indices
            let mean = power[range].reduce(0, +) / Double(range.count)
            return 10 * log10(max(mean, 1e-16))
        }
    }

    private func bounce(_ events: [BeatEvent], beats: Int, controls: RSControls, name: String? = nil) throws -> Audio {
        let keep = name != nil && (ProcessInfo.processInfo.environment["PAD_FIT_AUDIO"] == "1"
            || ProcessInfo.processInfo.environment["PAD_FIT_FILM"] != nil)
        let url = keep ? URL(fileURLWithPath: ".build/Fit-\(name ?? "").wav")
                       : FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { if !keep { try? FileManager.default.removeItem(at: url) } }
        try Bounce.write(events, beats: beats, bpm: bpm, parameters: controls, to: url)
        let file = try AVAudioFile(forReading: url)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                    frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let stereo = try XCTUnwrap(buffer.floatChannelData)
        var power = [Double](), peak = 0.0
        power.reserveCapacity(Int(buffer.frameLength))
        for i in 0..<Int(buffer.frameLength) {
            let l = Double(stereo[0][i]), r = Double(stereo[1][i])
            peak = max(peak, abs(l), abs(r))
            power.append((l * l + r * r) * 0.5)
        }
        XCTAssertTrue(power.allSatisfy(\.isFinite))
        XCTAssertLessThanOrEqual(peak, 0.781)
        return Audio(bytes: try Data(contentsOf: url), power: power, peak: peak)
    }

    func testSoftLandingAndCrescendoWithoutRewritingTheEarlierTake() throws {
        let suite = "PressureFitAudioTests." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            prefs.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        let s = Studio(preferences: prefs, loopFile: folder.appendingPathComponent("current.loop"))
        s.loop.onSave = {}
        defer { s.panic() }
        s.loop.bars = 1
        s.loop.bpm = bpm
        s.keymap = map
        s.splitOctaves = true
        s.select(.silk)
        // A loop warms up the previous pass. Keep its room and long tails
        // out of the light-touch window, then restore them in the song.
        s.scene.reverb = 0
        s.scene.delay = 0
        s.scene.release = 0.08
        let frames = (0..<156).map { [swell(Double($0) / hz)] } + [[]]
        s.pressureCurve = .gentle
        s.loop.load([play(frames, curve: s.pressureCurve)], persist: false)
        let original = try bounce(s.loop.score, beats: s.loop.beats, controls: s.exportParameters)
        s.pressureCurve = try fit()
        let data = try JSONEncoder().encode(PerformanceFile(s))
        try s.restorePerformance(PerformanceFile.decode(data))
        let previous = try bounce(s.loop.score, beats: s.loop.beats, controls: s.exportParameters)
        XCTAssertTrue(previous.bytes == original.bytes, "Only new playing should follow the new curve")
        let score = play(frames, curve: s.pressureCurve)
        XCTAssertEqual(score.filter { $0.kind == .on || $0.repeatAttack }.count, 1)
        s.loop.load([score], persist: false)
        let personal = try bounce(s.loop.score, beats: s.loop.beats, controls: s.exportParameters)
        let soft = 0.065..<0.235, middle = 0.55..<0.675, firm = 0.945..<1.125
        for (label, a) in [("Gentle", original), ("Personal", personal)] {
            print(String(format: "%@ Silk, dBFS • contact %.2f, rise %.2f, hold %.2f",
                         label, a.dB(soft), a.dB(middle), a.dB(firm)))
        }
        XCTAssertGreaterThan(personal.dB(soft), -90)
        XCTAssertLessThan(personal.dB(soft), -42)
        XCTAssertLessThanOrEqual(personal.dB(soft), original.dB(soft) + 0.5)
        XCTAssertGreaterThan(personal.dB(middle), personal.dB(soft) + 10)
        XCTAssertGreaterThan(personal.dB(firm), personal.dB(middle) + 3)
        XCTAssertGreaterThan(personal.dB(firm), original.dB(firm) + 5)
    }

    /// PAD_FIT_AUDIO=1 swift test -c release --filter PressureFitAudioTests
    /// The identical finger stream and master settings feed both renders.
    func testSameFourBarPerformanceBeforeAndAfterTheFit() throws {
        let frames = phrase()
        let before = play(frames, curve: .gentle)
        let after = play(frames, curve: try fit())
        XCTAssertEqual(before.map(\.hit.touch?.input), after.map(\.hit.touch?.input))
        XCTAssertEqual(before.map(\.hit.pitch), after.map(\.hit.pitch))
        XCTAssertEqual(before.map(\.beat), after.map(\.beat))
        let mix = Scene.silk.parameters(bpm: bpm, volume: 0.74)
        let original = try bounce(before, beats: 16, controls: mix, name: "Original")
        let personal = try bounce(after, beats: 16, controls: mix, name: "Personal")
        print(String(format: "Silk phrase • original %.2f dBFS, fitted %.2f dBFS, fitted peak %.3f",
                     original.dB(), personal.dB(), personal.peak))
        XCTAssertGreaterThan(personal.dB(), original.dB() + 4)
        XCTAssertGreaterThan(personal.dB(), -38)
        XCTAssertGreaterThan(personal.peak, 0.06)
        if let mode = ProcessInfo.processInfo.environment["PAD_FIT_FILM"], ["1", "stills"].contains(mode) {
            try PressureFitFilm.render(original: before, fitted: after, curve: fit(), stills: mode == "stills")
        }
    }

    private func phrase() -> [[PadFinger]] {
        // Upper hand answers the opening F♯ swell. Lower hand walks
        // from G to B minor, then lets an A suspension resolve into D.
        typealias Note = (beat: Double, length: Double, lane: Int, peak: Double)
        let upper: [Note] = [
            (2.26, 0.53, 1, 0.53), (2.93, 0.80, 0, 0.59),
            (4.01, 1.32, 2, 0.61), (5.43, 0.44, 4, 0.55), (5.94, 1.84, 5, 0.67),
            (8.03, 0.78, 4, 0.54), (8.95, 0.46, 2, 0.51), (9.48, 1.32, 1, 0.63),
            (10.91, 0.46, 2, 0.54), (11.46, 0.42, 4, 0.58),
            (12.02, 0.85, 2, 0.59), (12.99, 0.62, 1, 0.53), (13.76, 1.92, 0, 0.65)
        ]
        let lower: [Note] = [
            // Leave the opening calibration gesture completely alone.
            (2.13, 1.33, 0, 0.50), (2.58, 1.08, 4, 0.47),
            (3.98, 2.94, 3, 0.55), (4.74, 1.84, 7, 0.47), (6.76, 0.85, 5, 0.49),
            (7.98, 1.93, 5, 0.53), (8.53, 1.03, 2, 0.46), (10.01, 1.63, 4, 0.54),
            (10.52, 0.91, 7, 0.48), (11.95, 1.72, 4, 0.51), (12.80, 0.75, 6, 0.46),
            (13.72, 1.81, 0, 0.56), (14.47, 0.95, 4, 0.47)
        ]
        let notes = upper + lower
        return (0..<(16 * 75)).map { i in
            let t = Double(i) / hz, beat = t * Double(bpm) / 60
            var contacts = i < 156 ? [swell(t)] : []
            for (index, note) in notes.enumerated() {
                let u = (beat - note.beat) / note.length
                guard (0..<1).contains(u) else { continue }
                let high = index < upper.count
                let travel = min(unit(4 * u), unit(4.8 * (1 - u)))
                let load = 0.24 + (note.peak - 0.24) * sin(.pi * 0.5 * travel)
                let arc = sin(.pi * u)
                let rock = high && note.length > 1 ? 0.012 * arc * sin(2 * .pi * 5.1 * t) : 0
                contacts.append(PadFinger(id: index + 2, x: map.center(note.lane) + rock,
                                          y: (high ? 0.65 : 0.26) + 0.10 * arc, pressure: load,
                                          area: 0.16 + 0.23 * load, timestamp: t))
            }
            return contacts
        }
    }
}
