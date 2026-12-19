import SwiftUI
import XCTest

@testable import Instrument

final class PanelPreviewTests: XCTestCase {
    /// PAD_PANEL_PREVIEW=1 swift test --filter PanelPreviewTests
    /// No live input, audio engine, session loading or preference writes.
    @MainActor func testPanelPreviews() throws {
        guard ProcessInfo.processInfo.environment["PAD_PANEL_PREVIEW"] == "1" else { return }
        _ = NSApplication.shared
        let s = Studio()
        s.loop.onSave = {}
        s.favorites = Array(SynthBank.scenes.suffix(3))
        s.select(try XCTUnwrap(SynthBank.scenes.first))
        try capture("library", SoundLibraryPanel(s: s), studio: s, size: CGSize(width: 548, height: 406))

        // A bank with nine recipes, a shorter bank, an edited resonant
        // filter with macro modulation and an unmodified legacy voice.
        let layerSize = CGSize(width: 556, height: 415)
        s.selectPatch(SynthEngine.wave.rawValue, at: 0, design: try XCTUnwrap(SynthEngine.wave.recipes.last))
        try capture("browser", SynthEditor(s: s, index: 0, page: .browse), studio: s, size: layerSize)
        var voice = try XCTUnwrap(SynthEngine.prism.recipes.first)
        voice.filter = .ladder
        voice.resonance = 0.68
        voice.wave = .triangle
        voice.target = .third
        voice.depth = 0.54
        s.selectPatch(SynthEngine.prism.rawValue, at: 1, design: voice)
        try capture("prism", SynthEditor(s: s, index: 1, page: .browse), studio: s, size: layerSize)
        try capture("editor", SynthEditor(s: s, index: 1, page: .edit), studio: s, size: layerSize)
        s.selectPatch(18, at: 2)
        try capture("legacy", SynthEditor(s: s, index: 2, page: .edit), studio: s, size: layerSize)

        s.arp = ArpSettings(enabled: true, source: .touch, pattern: .ends, style: .converge, hold: true)
        try capture("arp", ArpPanel(s: s), studio: s)
    }

    @MainActor private func capture<Panel: View>(
        _ name: String, _ panel: Panel, studio: Studio, size: CGSize? = nil
    ) throws {
        let view = NSHostingView(rootView: panel.environment(studio.lights).environment(ParameterFeedback()))
        let naturalSize = view.fittingSize
        let rect = CGRect(origin: .zero, size: size ?? naturalSize).integral
        print("Panel \(name) fits \(naturalSize), rendering \(rect.size)")
        let win = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        defer { win.close() }
        view.sizingOptions = []
        win.contentView = view
        view.frame = rect
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.14))
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
        view.cacheDisplay(in: rect, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: ".build/panel-\(name).png"), options: .atomic)
    }
}
