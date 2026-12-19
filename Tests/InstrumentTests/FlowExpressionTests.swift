import AVFoundation
import XCTest
@testable import Instrument

final class FlowExpressionTests: XCTestCase {
    func testConsistentLateEighthsDoNotMoveTheLeadOrDownbeat() {
        var touch = FlowDynamics()
        touch.hear(beat: 0.615, strength: 0.88)
        XCTAssertEqual(touch.lag(beat: 1.5, style: .ripple), 0)
        for n in 1...6 { touch.hear(beat: Double(n) + 0.615, strength: 0.88) }
        let delay = touch.lag(beat: 7.5, style: .ripple)
        XCTAssertGreaterThan(delay, 0.04)
        XCTAssertLessThanOrEqual(delay, 0.055)
        XCTAssertEqual(touch.lag(beat: 8, style: .ripple), 0)
        XCTAssertEqual(touch.lag(beat: 7.5, style: .sway), 0)
        XCTAssertLessThan(touch.accent(beat: 7.5, bass: false, answering: true),
                          touch.accent(beat: 7.5, bass: false, answering: false))
        touch.hear(beat: 14, strength: 0.1)
        XCTAssertEqual(touch.lag(beat: 14.5, style: .ripple), 0)
    }

    func testInnerVoiceRespectsPlayedChordsAndLeavesSpaceForTheLead() {
        var music = FlowHarmony()
        let chord = [48, 52, 55]
        music.harmonize(Keymap(root: 0, scale: .major), beat: 0, held: [], chord: chord)
        for pitch in 51...77 {
            if let inner = music.companion(to: pitch, lead: 75, occupied: [62, 53], below: true) {
                XCTAssertTrue([0, 4, 7].contains(inner % 12))
                XCTAssertTrue([75, 62, 53, pitch].allSatisfy { FlowHarmony.clear(inner, of: $0) })
            }
        }
        XCTAssertNotNil(music.companion(to: 64, lead: 76, occupied: [], below: true))
        XCTAssertNil(music.companion(to: 60, lead: 49, occupied: [], below: true))
    }

    func testTapThenLongPressCanOpenAnInnerVoiceWithoutOverlappingTheNextChord() {
        var flow = FlowEngine()
        let map = Keymap(root: 0, scale: .major)
        let config = FlowSettings(enabled: true, voice: .tines, fill: 1)
        _ = flow.configure(config, map: map, transport: FlowTransport(bpm: 120, anchor: 0), at: 0)
        var serial = 8
        let hand = Hit(id: 1, pitch: 76, velocity: 0.7, pressure: 0.88, slide: 0.8, x: 0.6,
                       layers: Scene.silk.layers, source: map, input: .pad)
        _ = flow.listen([hand], at: 0)
        var active = [Int: Hit](), doubled = 0
        for i in 0..<1400 {
            let events = flow.advance(at: Double(i) / 120, serial: &serial)
            if events.filter({ $0.kind == .on }).count == 2 { doubled += 1 }
            for e in events {
                if e.kind == .off { active[e.hit.id] = nil }
                if e.kind == .on {
                    XCTAssertTrue(active.values.allSatisfy { FlowHarmony.clear(Int($0.pitch), of: Int(e.hit.pitch)) })
                    active[e.hit.id] = e.hit
                }
            }
        }
        XCTAssertGreaterThan(doubled, 0)
        for e in flow.stop() { active[e.hit.id] = nil }
        XCTAssertTrue(active.isEmpty)
    }

    func testDuetListeningReel() throws {
        guard ProcessInfo.processInfo.environment["PAD_DUET35"] == "1" else {
            throw XCTSkip("Offline Duet listening study")
        }
        for voice in FlowVoice.allCases.filter({ $0.isSynth || $0 == .felt }) {
            var control = Scene.silk.parameters(bpm: EnsembleStudy.bpm, volume: 0.8)
            control.duet = 0.75
            let events = EnsembleStudy.score(voice: voice, style: .ripple, mix: 0.75, chords: false)
            let url = URL(fileURLWithPath: ".build/Duet-\(voice.rawValue).wav")
            try Bounce.write(events, beats: EnsembleStudy.beats, bpm: EnsembleStudy.bpm,
                parameters: control, to: url)
            let part = events.filter { $0.hit.flowPart != nil }
            let solo = URL(fileURLWithPath: ".build/Partner-\(voice.rawValue).wav")
            try Bounce.write(part, beats: EnsembleStudy.beats, bpm: EnsembleStudy.bpm,
                parameters: control, to: solo)
            let file = try AVAudioFile(forReading: solo)
            let audio = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                        frameCapacity: AVAudioFrameCount(file.length)))
            try file.read(into: audio)
            let channel = try XCTUnwrap(audio.floatChannelData)[0]
            var peak = 0.0, energy = 0.0
            for i in 0..<Int(file.length) {
                let value = Double(channel[i])
                peak = max(peak, abs(value))
                energy += value * value
            }
            let level = 10 * log10(energy / Double(file.length))
            print("Duet \(voice.rawValue) solo RMS \(level) dBFS, peak \(peak)")
            XCTAssertTrue((-50 ... -14).contains(level))
            XCTAssertLessThanOrEqual(peak, 0.781)
        }
    }
}
