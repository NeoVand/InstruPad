import SwiftUI
import XCTest

@testable import Instrument

final class PanelPreviewTests: XCTestCase {
    /// PAD_PANEL_PREVIEW=1 swift test --filter PanelPreviewTests
    /// No live input or audio engine. Use only an isolated test session.
    @MainActor func testPanelPreviews() async throws {
        guard ProcessInfo.processInfo.environment["PAD_PANEL_PREVIEW"] == "1" else { return }
        _ = NSApplication.shared
        let id = "PanelPreviewTests." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: id))
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        let file = home.appendingPathComponent("current.loop")
        defer {
            prefs.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: home)
        }
        let s = Studio(preferences: prefs, loopFile: home.appendingPathComponent("preview.loop"))
        defer { XCTAssertNil(s.close()) }
        s.loop.onSave = {}
        let librarySize = CGSize(width: 548, height: 406)
        let first = try XCTUnwrap(SynthBank.scenes.first)
        s.favorites = Array(SynthBank.scenes.suffix(3))
        s.select(first)
        try capture("library", SoundLibraryPanel(s: s), studio: s, size: librarySize)
        let pulse = try XCTUnwrap(SynthBank.collections.last?.sounds.first)
        s.select(pulse)
        XCTAssertFalse(s.starred, "A saved sound opens Saved rather than its factory bank")
        try capture("library-grid", SoundLibraryPanel(s: s), studio: s, size: librarySize)
        var named = pulse
        named.name = "Morning Light Across the Pacific"
        XCTAssertEqual(named.name.count, 32)
        s.favorites.append(named)
        s.select(named)
        try capture("library-saved", SoundLibraryPanel(s: s), studio: s, size: librarySize)
        s.favorites.removeLast()
        s.select(first)

        try await capturePerformances(preferences: prefs, file: file)
        try captureMIDI(preferences: prefs, file: file)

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

        // Exercise the same focus, left/right and adjustment path as Perform.
        // This test session has no TrackpadView, monitor or audio callback.
        s.capturing = true
        s.focusSynth(1)
        XCTAssertEqual(s.visibleSynthSlot, 1)
        for (tab, control) in [("voice", "Detune"), ("filter", "Resonance"), ("lfo", "LFO amount"), ("grid", "LFO sync")] {
            func title() -> String { s.live.parameter.macroTitle?(s) ?? s.live.parameter.name }
            for _ in LiveControls.Parameter.layer(1) {
                if title() == control { break }
                XCTAssertTrue(s.handleLiveKey(124, repeating: false))
            }
            XCTAssertEqual(title(), control)
            let prior = s.scene.layers[1].settings
            XCTAssertTrue(s.handleLiveKey(126, repeating: false))
            XCTAssertNotEqual(s.scene.layers[1].settings, prior)
            let strip = SynthStrip(s: s, index: 1)
                .environment(\.liveName, s.live.focusedName)
                .buttonStyle(.plain).foregroundStyle(Color.pearl).background(Color.coast)
                .environment(\.colorScheme, .dark)
            try capture("strip-\(tab)", strip, studio: s, size: CGSize(width: 650, height: 154))
        }
        s.capturing = false
        XCTAssertEqual(s.scene.layers[1].settings.syncMode, .grid)
        try capture("editor-grid", SynthEditor(s: s, index: 1, page: .edit), studio: s, size: layerSize)
        s.arp = ArpSettings(enabled: true, source: .touch, pattern: .ends, style: .converge, hold: true)
        try capture("arp", ArpPanel(s: s), studio: s)
        // Show an actual pending reply, caught between lift and the first
        // scheduled gesture. Reuse the same voices and clocks as Perform.
        s.flow = FlowSettings(enabled: true, style: .answer, voice: .orbit, fill: 0.84,
                              follow: false, response: .mirror)
        var flow = FlowEngine()
        let now = ProcessInfo.processInfo.systemUptime
        let start = now - 1.8
        _ = flow.configure(s.flow, map: s.keymap, transport: FlowTransport(bpm: 96, anchor: start), at: start)
        for (i, pitch) in [62, 64, 66, 69].enumerated() {
            let stamp = start + [0, 0.44, 0.82, 1.25][i]
            let note = Hit(id: i+1, pitch: Double(pitch), velocity: 0.7, pressure: 0.81,
                           slide: 0.51, x: 0.52, layers: s.scene.layers, source: s.keymap, input: .pad)
            _ = flow.listen([note], at: stamp)
            s.flowTrace.add(note, at: stamp)
        }
        _ = flow.listen([], at: now)
        s.flowTrace.meter = flow.meter(at: now)
        XCTAssertEqual(s.flowTrace.meter.upcoming.count, 4)
        let panel = FlowPanel(s: s).buttonStyle(.plain).foregroundStyle(Color.pearl)
            .background(Color.coast).environment(\.colorScheme, .dark)
        try capture("mirror", panel, studio: s, size: CGSize(width: 750, height: 177))
        s.flow = FlowSettings()
        // Hold the Air event long enough for a deterministic offscreen image.
        let phrase = TouchPractice.score(s.keymap, lane: 5)
        var air = try XCTUnwrap(phrase.first { $0.hit.neural?.click?.stage == 2 })
        air.kind = .on
        air.beat = 0
        s.listenToLesson([air, BeatEvent(beat: 2, kind: .off, hit: air.hit)])
        let playing = LearnGuide(s: s, show: .constant(true), initial: .touch)
        try capture("lesson-touch", playing, studio: s, size: CGSize(width: 680, height: 500))
        s.lessonAudio.stop()
        for (index, lesson) in Lesson.allCases.enumerated() {
            let guide = LearnGuide(s: s, show: .constant(true), initial: lesson)
            try capture("lesson-\(index + 1)", guide, studio: s, size: CGSize(width: 680, height: 500))
        }
    }

    @MainActor private func captureMIDI(preferences: UserDefaults, file: URL) throws {
        let studio = Studio(preferences: preferences, loopFile: file)
        studio.loop.onSave = {}
        defer { studio.panic() }
        if ProcessInfo.processInfo.environment["PAD_MIDI_DEMO"] == "1" {
            let url = URL(fileURLWithPath: ".build/Backshore.instrupad")
            try studio.restorePerformance(PerformanceFile.read(from: url))
        } else {
            studio.loop.bars = 8
            let song = EnsembleStudy.score(voice: .percussion, style: .sway, mix: 0.8, chords: true)
            studio.loop.load([song], persist: false)
        }
        let export = studio.midiExport()
        let plan = try export.prepare()
        let selection = MIDISelection(route: .aftertouch)
        func screenshot(_ key: String) throws -> CGSize {
            let panel = MIDIExportPanel(plan: plan, selection: selection)
            let size = try capture(key, panel, studio: studio)
            XCTAssertEqual(size.width, 410, accuracy: 1)
            XCTAssertLessThan(size.height, 217)
            return size
        }
        let before = try screenshot("midi-tracks")
        XCTAssertTrue(plan.melodic)
        XCTAssertTrue(plan.drums)
        selection.format = .mpe
        selection.route = .neural
        let after = try screenshot("midi-mpe")
        XCTAssertEqual(before, after, "Switching format must not resize the native save panel")
        XCTAssertEqual(studio.mpeRoute, export.score.route)
    }

    @MainActor private func capturePerformances(preferences: UserDefaults, file: URL) async throws {
        @MainActor func show(_ name: String, _ studio: Studio) throws {
            let choices = PerformanceChoices(s: studio).frame(width: 282).padding(10).background(Color.coast)
            let size = try capture(name, choices, studio: studio)
            XCTAssertLessThanOrEqual(size.height - 20, 398, "All Loop actions should fit the picker without scrolling")
        }

        // Exercise the actual two saves and reopen, without touching the player's files.
        let seed = Studio(preferences: preferences, loopFile: file)
        XCTAssertFalse(seed.hasSafetyCopy)
        try show("performances-empty", seed)
        let original = Bounce.demo
        seed.loop.load([original])
        seed.select(.undertow)
        seed.loop.load([Bounce.undertow()])
        XCTAssertNil(seed.close())
        let reopened = Studio(preferences: preferences, loopFile: file)
        defer { XCTAssertNil(reopened.close()) }
        reopened.load()
        XCTAssertTrue(reopened.hasSafetyCopy)
        let copy = try await reopened.readSafetyCopy()
        XCTAssertEqual(copy.takes.first?.count, original.count)
        try reopened.restorePerformance(copy)
        XCTAssertEqual(reopened.previousPerformance?.scene.name, Scene.undertow.name)
        try show("performances", reopened)
    }

    @discardableResult @MainActor private func capture<Panel: View>(
        _ name: String, _ panel: Panel, studio: Studio, size: CGSize? = nil
    ) throws -> CGSize {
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
        return naturalSize
    }
}
