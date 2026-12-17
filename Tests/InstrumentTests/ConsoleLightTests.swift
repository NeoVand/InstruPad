import Resonator
import XCTest

@testable import Instrument

final class ConsoleLightTests: XCTestCase {
    private func render(_ s: Studio, blocks: Int) {
        var left = [Float](repeating: 0, count: 128)
        var right = left
        for _ in 0..<blocks {
            rsRender(s.audio.synth.ptr, &left, &right, 128)
        }
    }

    @MainActor func testHandsAndKeyboardHaveDifferentSignalsAndShareTheRail() {
        let studio = Studio()
        studio.undertow()
        let lights = ConsoleLights()
        studio.begin(.key(18, 0), pitch: 55, x: 0.32, y: 0.6, pressure: 0.4, input: .chords)
        render(studio, blocks: 90)
        lights.sample(studio, at: 10)
        XCTAssertEqual(lights[.a], 0)
        XCTAssertGreaterThan(lights[.b], 0)
        XCTAssertGreaterThan(lights[.c], 0)
        XCTAssertEqual(lights.points.map(\.x), [0.32])
        XCTAssertEqual(lights[.pressure], 0)
        XCTAssertEqual(lights[.attack], 1)
        studio.touches([
            PadFinger(id: 2, x: 0.27, y: 0.32, pressure: 0.98, area: 0.7, deepPress: 1, pressureStage: 1),
            PadFinger(id: 3, x: 0.79, y: 0.60, pressure: 0.61, area: 0.58),
        ])
        render(studio, blocks: 60)
        lights.sample(studio, at: 11)
        XCTAssertGreaterThan(lights[.a], 0)
        XCTAssertGreaterThan(lights[.pressure], 0.5)
        XCTAssertGreaterThan(lights[.hand], 0.5)
        XCTAssertEqual(lights[.body], 1)
        XCTAssertEqual(lights[.air], 0)
        XCTAssertEqual(lights.points.count, 3)
        XCTAssertEqual(lights.points.filter { $0.stage == 1 }.count, 1)
        studio.touches([])
        studio.end(.key(18, 0))
        lights.sample(studio, at: ProcessInfo.processInfo.systemUptime + 1)
        XCTAssertTrue(lights.points.isEmpty)
        XCTAssertEqual(lights[.release], 1)
        XCTAssertEqual(lights[.body], 0)
        XCTAssertGreaterThan(lights[.master], 0)
        XCTAssertGreaterThan(lights[.reverb], 0)
    }

    @MainActor func testSilentPressurePreviewsStayIndependentOfTheMix() {
        let studio = Studio()
        let lights = ConsoleLights()
        for stage in 1...2 {
            let start = Double(stage)
            studio.clicks.preview(stage, at: start)
            lights.sample(studio, at: start + 0.01)
            XCTAssertGreaterThan(lights[stage == 1 ? .body : .air], 0.9)
            XCTAssertEqual(lights[stage == 1 ? .air : .body], 0)
            XCTAssertEqual(lights[.master], 0)
            XCTAssertEqual(lights[.voices], 0)
            XCTAssertEqual(lights[.wet], 0)
            XCTAssertTrue(lights.points.isEmpty)
        }
        lights.sample(studio, at: 3)
        for channel in Circuit.allCases { XCTAssertEqual(lights[channel], 0) }
    }

    @MainActor func testMotionAndAreaPlaybackSurviveLegacyTakes() throws {
        let studio = Studio()
        let lights = ConsoleLights()
        var engine = HandEngine()
        for i in 0...130 {
            let t = Double(i) / 120
            let finger = PadFinger(id: 8, x: 0.4 + 0.016 * sin(t * 12 * .pi), y: 0.35, pressure: 0.73, area: 0.82)
            _ = engine.frame([finger], at: t)
        }
        var hit = try XCTUnwrap(engine.active[8])
        hit.touch = nil
        studio.loop.load([[BeatEvent(beat: 0, kind: .on, hit: hit)]], persist: false)
        studio.loop.play()
        defer { studio.loop.stop() }
        lights.sample(studio, at: 10)
        XCTAssertGreaterThan(lights[.motion], 0.1)
        XCTAssertGreaterThan(lights[.lfo], 0.1)
        XCTAssertGreaterThan(lights[.beat], 0)
        XCTAssertGreaterThan(lights[.transport], 0)
        XCTAssertEqual(lights.points.count, 1)
        XCTAssertGreaterThan(lights.points[0].width, 0.5)
        XCTAssertEqual(LightSource.dial("Depth").circuit(in: .neural), .expression)
        XCTAssertEqual(LightSource.dial("Depth").circuit(in: .motion), .lfo)
        XCTAssertEqual(LightSource.dial("Pan").circuit(in: .layer(2)), .c)
    }
}
