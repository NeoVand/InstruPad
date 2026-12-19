import SwiftUI
import XCTest

@testable import Instrument

@MainActor final class PressureFitPreviewTests: XCTestCase {
    /// PAD_PANEL_PREVIEW=1 swift test --filter PressureFitPreviewTests
    /// No live input, audio output, session load or save.
    func testPressureFitPreviews() throws {
        guard ProcessInfo.processInfo.environment["PAD_PANEL_PREVIEW"] == "1" else { return }
        _ = NSApplication.shared
        let s = Studio()
        s.loop.onSave = {}
        defer {
            s.hits.removeAll()
            s.pressureFit = nil
            s.capturing = false
        }
        s.pressureCurve = .gentle
        s.pressureFit = PressureFit(phase: .waiting, message: "Find your natural pressure range.",
                                   trace: [], proposed: nil, hearingFit: false, shared: false)
        try capture(s, "waiting")

        s.capturing = true
        let trace = (0..<92).map { i -> Double in
            let x = Double(i)
            let t = unit((x - 13) / 66)
            return 0.15 + 0.66 * t * t * (3 - 2 * t) + 0.012 * sin(x / 3) + 0.008 * sin(x / 1.7)
        }
        s.pressureFit = PressureFit(phase: .measuring, message: "Press slowly, then hold and lift.",
                                   trace: trace, proposed: nil, hearingFit: false, shared: false)
        try capture(s, "measuring")
        s.pressureFit = PressureFit(phase: .retry, message: "Try a wider range of pressure.",
                                   trace: Array(trace.prefix(30)), proposed: nil, hearingFit: false, shared: true)
        try capture(s, "retry")

        let fitted = PressureCurve(light: 0.244, full: 0.693, sensitivity: 0.382)
        for hearFit in [true, false] {
            let curve = hearFit ? fitted : s.pressureCurve
            s.pressureFit = PressureFit(phase: .comparing, message: "Play a few notes and compare.",
                                       trace: trace, proposed: fitted, hearingFit: hearFit, shared: false)
            let finger = PadFinger(id: 9, x: 0.5, y: 0.6, pressure: 0.55)
            s.hits[.finger(finger.id)] = Hit(id: 99, pitch: 62, velocity: 0.7, pressure: finger.load,
                                             slide: finger.y, x: finger.x, layers: s.scene.layers,
                                             touch: TouchDynamics(finger, curve: curve), input: .pad)
            s.lights.sample(s, at: ProcessInfo.processInfo.systemUptime)
            XCTAssertEqual(s.lights.contacts, [finger.load])
            try capture(s, hearFit ? "comparing" : "original")
            XCTAssertEqual(s.pressureCurve, .gentle)
        }
    }

    private func capture(_ s: Studio, _ name: String) throws {
        let panel = PressureFitView(s: s).padding(.horizontal, 12).padding(.vertical, 5)
            .frame(width: 740, height: 187).background(Color.coast).consoleBank(.neural)
            .environment(s.lights).environment(\.colorScheme, .dark)
        let view = NSHostingView(rootView: panel)
        let rect = CGRect(origin: .zero, size: view.fittingSize).integral
        XCTAssertEqual(rect.size, CGSize(width: 740, height: 187))
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        view.sizingOptions = []
        window.contentView = view
        view.frame = rect
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.12))
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
        view.cacheDisplay(in: rect, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: URL(fileURLWithPath: ".build/panel-fit-\(name).png"), options: .atomic)
    }
}
