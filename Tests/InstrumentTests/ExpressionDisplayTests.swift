import SwiftUI
import XCTest

@testable import Instrument

final class ExpressionDisplayTests: XCTestCase {
    func testDifferentFingersCanLeadDifferentDisplays() {
        var left = NeuralTone(values: SIMD16<Float>(repeating: 0.75), speed: 0, area: 0.7, deep: 0.6)
        left.areaBlend = 0.82
        left.handLink = 0.67
        let right = NeuralTone(values: .init(repeating: 0.90), speed: 0.72, area: 0, deep: 0)
        var a = ExpressionDisplay()
        a.include(left, level: 0.2)
        a.include(right, level: 1)
        var b = ExpressionDisplay()
        b.include(right, level: 1)
        b.include(left, level: 0.2)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a.depth, 0.90, accuracy: 0.001)
        XCTAssertEqual(a.link, 0.67, accuracy: 0.001)
        XCTAssertEqual(a.motion, 0.72, accuracy: 0.001)
        XCTAssertEqual(a.blend, 0.82, accuracy: 0.001)
    }

    func testDisplayDoesNotJumpAtOnsetOrFreeRunAtRest() {
        let on = ExpressionDisplay(depth: 1, motion: 1, link: 1, blend: 1)
        for fps in [30, 60, 120] {
            let dt = 1.0 / Double(fps)
            var filter = ExpressionDisplayFilter()
            var sample = filter.sample(on, elapsed: dt)
            XCTAssertTrue((0.0...0.40).contains(sample.depth))
            for _ in 1..<fps / 10 { sample = filter.sample(on, elapsed: dt) }
            XCTAssertEqual(sample.depth, 1 - 5 * exp(-4.0), accuracy: 0.0001)
            XCTAssertEqual(sample.depth, sample.link)
            XCTAssertEqual(sample.motion, sample.blend)
            XCTAssertGreaterThan(sample.phase, 0)
            sample = filter.sample(ExpressionDisplay(), elapsed: dt)
            XCTAssertGreaterThan(sample.blend, 0.8)
            for _ in 1..<fps { sample = filter.sample(ExpressionDisplay(), elapsed: dt) }
            XCTAssertEqual(sample, ExpressionDisplay())
        }
    }

    func testHandLinkIsRecordedWithItsOriginalGesture() throws {
        var engine = HandEngine()
        engine.config.settings.coupling = 0.5
        let a = PadFinger(id: 1, x: 0.1, y: 0.6, pressure: 0.35)
        let b = PadFinger(id: 2, x: 0.9, y: 0.6, pressure: 0.67)
        _ = engine.frame([a, b], at: 0)
        let hit = try XCTUnwrap(engine.active[2])
        let data = try PropertyListEncoder().encode(hit)
        let stored = try PropertyListDecoder().decode(Hit.self, from: data)
        let link = try XCTUnwrap(stored.neural?.handLink)
        XCTAssertEqual(link, 0.426, accuracy: 0.0001)
        // Old files have no link metadata. Do not invent a second finger.
        var older = try XCTUnwrap(hit.neural)
        older.handLink = nil
        let legacy = try JSONDecoder().decode(NeuralTone.self, from: JSONEncoder().encode(older))
        var display = ExpressionDisplay()
        display.include(legacy, level: 1)
        XCTAssertEqual(display.link, 0)
        XCTAssertGreaterThan(display.depth, 0)
    }

    /// Optional silent film of the actual rack with simulated gestures. No
    /// trackpad capture, audio session or access to the player's saved loop.
    @MainActor func testRenderExpressionSequence() throws {
        guard ProcessInfo.processInfo.environment["PAD_DIAL_FILM"] == "1" else { return }
        _ = NSApplication.shared
        let s = Studio()
        var engine = HandEngine()
        let rect = CGRect(x: 0, y: 0, width: 736, height: 194)
        let panel = ExpressionBank(s: s)
            .background(NeuralCurrent(enabled: true))
            .consoleBank(.neural)
            .background(Chassis())
            .foregroundStyle(Color.pearl)
            .environment(s.lights)
            .environment(\.colorScheme, .dark)
            .buttonStyle(.plain).drawingGroup()
        let win = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        defer { win.close() }
        let view = NSHostingView(rootView: panel)
        view.sizingOptions = []
        win.contentView = view
        view.frame = rect
        view.layoutSubtreeIfNeeded()
        let dir = URL(fileURLWithPath: ".build/expression-film")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func ease(_ x: Double) -> Double {
            let u = unit(x)
            return u * u * (3 - 2 * u)
        }
        for i in 0..<840 {
            let t = Double(i) / 120
            let lean = ease((t - 0.3) / 1.2) * ease((6.3 - t) / 1.3)
            let spread = ease((t - 2.9) / 1.1) * ease((5.9 - t) / 0.8)
            let slide = ease((t - 1.3) / 0.8) * ease((4.4 - t) / 0.8)
            let broad = ease((t - 3.65) / 0.9) * ease((6.1 - t) / 0.8)
            var hand = [PadFinger]()
            if (0.22..<6.28).contains(t) {
                hand.append(
                    PadFinger(
                        id: 1, x: 0.45 + slide * 0.036 * sin(t * 10 * .pi) - spread * 0.26,
                        y: 0.45, pressure: 0.31 + 0.62 * lean, area: 0.12 + 0.80 * broad))
            }
            if (2.88..<5.93).contains(t) {
                hand.append(PadFinger(id: 2, x: 0.59 + spread * 0.27, y: 0.58, pressure: 0.52, area: 0.12))
            }
            _ = engine.frame(hand, at: t)
            guard i.isMultiple(of: 2) else { continue }
            s.hits.removeAll(keepingCapacity: true)
            for (id, hit) in engine.active { s.hits[.finger(id)] = hit }
            s.lights.sample(s, at: t)
            guard i.isMultiple(of: 4) else { continue }
            try autoreleasepool {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.012))
                view.layoutSubtreeIfNeeded()
                let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
                view.cacheDisplay(in: rect, to: bitmap)
                let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                try png.write(to: dir.appendingPathComponent(String(format: "%03d.png", i / 4)))
            }
        }
    }
}
