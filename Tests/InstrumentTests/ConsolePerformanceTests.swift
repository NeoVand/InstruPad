import MetalKit
import SwiftUI
import XCTest

@testable import Instrument

/// Opt in with PAD_BENCH=1. Exercise the real hosting view, event loop and
/// drawable acquisition. The temporary test window never takes keyboard focus
/// or opens a physical trackpad, MIDI endpoint or user session.
final class ConsolePerformanceTests: XCTestCase {
    private final class Counter: NSObject, MTKViewDelegate {
        let wrapped: MTKViewDelegate
        var draws = [Double]()
        var costs = [Double]()
        init(_ wrapped: MTKViewDelegate) { self.wrapped = wrapped }
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            wrapped.mtkView(view, drawableSizeWillChange: size)
        }
        func draw(in view: MTKView) {
            let start = CACurrentMediaTime()
            draws.append(start)
            wrapped.draw(in: view)
            costs.append(CACurrentMediaTime() - start)
        }
    }

    @MainActor func testResponsiveness() throws {
        guard ProcessInfo.processInfo.environment["PAD_BENCH"] == "1" else { return }
        _ = NSApplication.shared
        let s = Studio()
        s.padGeometry = .read(screen: NSScreen.main)
        s.audio.start(silent: true)
        let frame = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let win = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        let view = NSHostingView(rootView: Deck(s: s))
        view.sizingOptions = []
        win.contentView = view
        view.frame = frame
        win.center()
        win.orderFront(nil)
        defer { win.close() }
        view.layoutSubtreeIfNeeded()
        func ocean(_ v: NSView) -> MTKView? {
            if let mtk = v as? MTKView { return mtk }
            for child in v.subviews {
                if let found = ocean(child) { return found }
            }
            return nil
        }
        let metal = try XCTUnwrap(ocean(view))
        let counter = Counter(try XCTUnwrap(metal.delegate))
        metal.delegate = counter
        defer { metal.delegate = counter.wrapped }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.6))
        func percentile(_ samples: [Double], _ p: Double) -> Double {
            guard !samples.isEmpty else { return -1 }
            return 1000 * samples.sorted()[Int(Double(samples.count - 1) * p)]
        }
        for mode in ["play", "drag", "idle"] {
            let start = CACurrentMediaTime()
            counter.draws.removeAll(keepingCapacity: true)
            counter.costs.removeAll(keepingCapacity: true)
            var times = [Double]()
            var lastDraw = 0.0
            let tick: @MainActor () -> Void = {
                let now = CACurrentMediaTime()
                let t = now - start
                times.append(now)
                // Exercise the renderer even if a test runner never receives an
                // occlusion notification from the window server.
                if !win.occlusionState.contains(.visible), now - lastDraw > (mode == "idle" ? 0.048 : 0.015) {
                    metal.draw()
                    lastDraw = now
                }
                if mode == "play" {
                    let fingers = (0..<5).map { i -> PadFinger in
                        let phase = t * 7 + Double(i)
                        return PadFinger(
                            id: i + 1, x: 0.11 + 0.19 * Double(i) + 0.032 * sin(phase),
                            y: 0.5 + 0.23 * cos(phase), pressure: 0.6 + 0.29 * sin(phase * 1.4),
                            area: 0.53 + 0.26 * cos(phase * 0.85))
                    }
                    s.player.submit(fingers)
                } else if mode == "drag" {
                    s.scene.tone = 0.5 + 0.45 * cos(5 * t)
                }
            }
            let timer = Timer(timeInterval: 1 / 120, repeats: true) { _ in
                MainActor.assumeIsolated { tick() }
            }
            RunLoop.main.add(timer, forMode: .common)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 2.5))
            timer.invalidate()
            let elapsed = CACurrentMediaTime() - start
            if mode == "play" {
                XCTAssertEqual(s.lights.contacts.count, 5)
                XCTAssertGreaterThan(s.lights[.pressure], 0)
                XCTAssertGreaterThan(s.lights[.master], 0)
            }
            XCTAssertFalse(counter.draws.isEmpty)
            let timesMS = zip(times.dropFirst(), times).map(-)
            let draws = zip(counter.draws.dropFirst(), counter.draws).map(-)
            print(
                String(
                    format:
                        "BENCH %@  main %.1f/s gap p95 %.2f ms worst %.2f ms  water %.1f/s gap p95 %.2f ms  draw p95 %.2f ms",
                    mode, Double(times.count) / elapsed, percentile(timesMS, 0.95), percentile(timesMS, 1),
                    Double(counter.draws.count) / elapsed, percentile(draws, 0.95), percentile(counter.costs, 0.95)))
            s.touches([])
            if mode == "drag" { RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.0)) }
        }
    }
}
