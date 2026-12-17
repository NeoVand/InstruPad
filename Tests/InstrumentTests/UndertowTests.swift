import Resonator
import XCTest

@testable import Instrument

final class UndertowTests: XCTestCase {
    func testDirectVoiceSoundsInFirstSmallRenderBuffer() throws {
        let synth = try XCTUnwrap(rsCreate(48000))
        defer { rsDestroy(synth) }
        var hand = HandEngine()
        hand.config.layers = Scene.undertow.layers
        hand.config.settings.depth = 1
        rsSet(synth, Scene.undertow.parameters(bpm: 96, volume: 0.74))
        let touch = PadFinger(id: 1, x: 0.52, y: 0.6, pressure: 0.59, area: 0.39)
        let e = try XCTUnwrap(hand.frame([touch], at: 0).first)
        Instrument.perform(e, on: synth)
        var left = [Float](repeating: 0, count: 64)
        var right = left
        rsRender(synth, &left, &right, 64)
        XCTAssertGreaterThan((left + right).map { abs($0) }.max() ?? 0, 0.001)
        XCTAssertEqual(e.hit.layers.filter(\.enabled).map(\.patch), [16])
        let color = try XCTUnwrap(e.hit.neural?.color)
        let raw = e.hit.mpeExpression(useModel: false)
        let learned = e.hit.mpeExpression(useModel: true)
        let level = PressureCurve.gentle.level(touch.pressure)
        XCTAssertEqual(e.hit.pressure, touch.pressure)
        XCTAssertEqual(raw.pressure, level)
        XCTAssertEqual(raw.timbre, touch.y)
        XCTAssertEqual(learned.pressure, level * (1 + 0.78 * (Double(color.energy) - 0.5)), accuracy: 0.00001)
        XCTAssertEqual(learned.timbre, Double(color.focus))
    }
    func testStudyPreservesPitchInABComparison() {
        let a = Bounce.undertow()
        let b = Bounce.undertow(depth: 0)
        XCTAssertEqual(a.map(\.beat), b.map(\.beat))
        XCTAssertEqual(a.map(\.hit.pitch), b.map(\.hit.pitch))
        XCTAssertTrue(a.allSatisfy { (0..<16).contains($0.beat) })
        XCTAssertTrue(a.contains { $0.hit.neural?.deep == 1 })
        XCTAssertTrue(a.contains { ($0.hit.neural?.color.mix ?? 0) > 0 })
        XCTAssertTrue(b.allSatisfy { ($0.hit.neural?.color.mix ?? 0) == 0 })
        var active = Set<Int>()
        for e in a {
            XCTAssertTrue(Keymap().scale.steps.contains((Int(e.hit.pitch) - Keymap().root) % 12))
            switch e.kind {
            case .on: XCTAssertTrue(active.insert(e.hit.id).inserted)
            case .move: XCTAssertTrue(active.contains(e.hit.id))
            case .off: XCTAssertNotNil(active.remove(e.hit.id))
            }
        }
        XCTAssertTrue(active.isEmpty)
    }
}
