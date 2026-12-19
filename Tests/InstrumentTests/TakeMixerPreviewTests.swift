import SwiftUI
import XCTest

@testable import Instrument

@MainActor final class TakeMixerPreviewTests: XCTestCase {
    func testSummaryDistinguishesThePlayerFromTheDrummer() {
        let drum = Hit(id: 1, pitch: 36, velocity: 0.54, pressure: 0.5, slide: 0.4, x: 0.4,
                       layers: [Layer(Drum.kick.rawValue, 0.6)], input: .chords, flowPart: .rhythm)
        let hit = Hit(id: 2, pitch: 69, velocity: 0.72, pressure: 0.6, slide: 0.5, x: 0.6,
                      layers: [Layer(17, 0, on: false), Layer(13, 0.7)], input: .pad)
        let beat = [BeatEvent(beat: 0, kind: .on, hit: drum), BeatEvent(beat: 0.5, kind: .off, hit: drum)]
        let drums = TakeSummary(beat, beats: 4)
        XCTAssertNil(drums.lead)
        XCTAssertEqual(drums.role, "Duet rhythm")
        XCTAssertTrue(drums.notes.isEmpty)
        XCTAssertFalse(drums.backing.isEmpty)
        let mixed = TakeSummary(beat + [BeatEvent(beat: 1, kind: .on, hit: hit),
                                        BeatEvent(beat: 3, kind: .off, hit: hit)], beats: 4)
        XCTAssertTrue(mixed.hasDuet)
        XCTAssertEqual(mixed.role, "Touch + Duet")
        XCTAssertEqual(mixed.title(PlaybackSound()), "Solo Violin")
        XCTAssertTrue(mixed.notes.boundingRect.minX > mixed.backing.boundingRect.maxX)
        var selected = PlaybackSound()
        selected.change(from: .silk, to: .seaGlass, replacing: [0, 1, 2])
        XCTAssertEqual(mixed.title(selected), "Sea Glass")
        XCTAssertEqual(drums.title(selected), "Duet rhythm")
    }

    func testChordDownbeatDoesNotHideTheMelodyInAMixedTake() {
        let hit = Hit(id: 1, pitch: 68, velocity: 0.7, pressure: 0.6, slide: 0.5, x: 0.6,
                      layers: [Layer(18, 0.7)], input: .pad)
        var chord = hit
        chord.input = .chords
        chord.layers = [Layer(17, 0.5)]
        var silent = hit
        silent.layers = [Layer(18, 0.7, on: false)]
        func summary(_ voices: [Hit]) -> TakeSummary {
            var beat = 0.0
            var score = [BeatEvent]()
            for note in voices {
                score.append(BeatEvent(beat: beat, kind: .on, hit: note))
                beat += 0.75
                score.append(BeatEvent(beat: beat, kind: .off, hit: note))
            }
            return TakeSummary(score, beats: 4)
        }
        for combined in [summary([chord, hit]), summary([hit, chord]), summary([silent, chord, hit])] {
            XCTAssertEqual(combined.role, "Touch + chords")
            XCTAssertEqual(combined.title(PlaybackSound()), "Silk")
        }
        XCTAssertEqual(summary([silent, chord]).title(PlaybackSound()), "Upright")
        XCTAssertEqual(summary([chord, silent]).role, "Chords")
    }

    /// PAD_PANEL_PREVIEW=1 swift test --filter TakeMixerPreviewTests
    func testTakeMixerPreviews() async throws {
        guard ProcessInfo.processInfo.environment["PAD_PANEL_PREVIEW"] == "1" else { return }
        _ = NSApplication.shared
        let name = "TakeMixerPreviewTests." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defer {
            prefs.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: home)
        }
        let s = Studio(preferences: prefs, loopFile: home.appendingPathComponent("current.loop"))
        s.loop.onSave = {}
        defer { s.panic() }

        // A real touch, chord and drum performance, split along its three parts.
        let score = EnsembleStudy.score(voice: .drums, style: .sway, mix: 0.8, chords: true)
        let lead = score.filter { $0.hit.flowPart == nil && $0.hit.input == .pad }
        let chords = score.filter { $0.hit.flowPart == nil && $0.hit.input == .chords }
        let rhythm = score.filter { $0.hit.flowPart != nil }
        XCTAssertFalse(lead.isEmpty || chords.isEmpty || rhythm.isEmpty)
        s.keymap = Keymap(root: 4, scale: .minor)
        s.loop.bars = 8
        s.loop.load([lead, chords, rhythm], persist: false)
        s.loop.setTakeScene(try XCTUnwrap(SynthBank.scenes.first { $0.name == "Moon Pool" }), at: 0)
        s.loop.setTakeMix(TakeMix(level: 0.84, solo: true, pinned: true), at: 0)
        s.loop.setTakeMix(TakeMix(level: 0.63, solo: true), at: 1)
        s.loop.setTakeMix(TakeMix(level: 0.51, muted: true), at: 2)
        s.loop.play(at: ProcessInfo.processInfo.systemUptime - 6.5)
        s.loop.pause()
        try capture(s, name: "takes", maxHeight: 300)

        let composer = DuetDraft(s)
        composer.settings.voice = .tines
        composer.settings.style = .answer
        composer.settings.response = .mirror
        await composer.prepare()
        XCTAssertTrue(composer.ready)
        try capture(s, name: "takes-duet", maxHeight: 450, draft: composer)
        let drums = DuetDraft(s)
        drums.source = 0
        drums.settings.voice = .percussion
        drums.settings.style = .sway
        await drums.prepare()
        XCTAssertTrue(drums.ready)
        try capture(s, name: "takes-rhythm", maxHeight: 450, draft: drums)
        drums.close()
        composer.close()

        var named = Scene.silk
        named.name = "Morning Light Across the Pacific"
        s.favorites = [named]
        s.loop.load([score, chords, lead, rhythm, score, lead, chords], persist: false)
        s.loop.setTakeScene(named, at: 0)
        try capture(s, name: "takes-long", maxHeight: 450)
    }

    /// Route events only into a private, offscreen window. This exercises
    /// SwiftUI hit-testing and teardown without touching the system mouse.
    func testMixerButtonsCompareCancelAndAddAPartner() async throws {
        guard ProcessInfo.processInfo.environment["PAD_PANEL_PREVIEW"] == "1" else { return }
        _ = NSApplication.shared
        let name = "MixerButtons." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defer {
            prefs.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: folder)
        }
        let s = Studio(preferences: prefs, loopFile: folder.appendingPathComponent("current.loop"))
        s.loop.onSave = {}
        defer { s.panic() }
        let lead = EnsembleStudy.score(voice: .drums, style: .sway, mix: 0.8, chords: true)
            .filter { $0.hit.flowPart == nil }
        s.loop.bars = 8
        s.loop.load([lead], persist: false)
        let view = NSHostingView(rootView: TakeMixer(s: s).environment(s.lights).environment(ParameterFeedback()))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = view
        window.alphaValue = 0.01
        window.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        window.orderBack(nil)
        func settle() async throws {
            try await Task.sleep(for: .milliseconds(110))
            window.setContentSize(view.fittingSize)
            view.layoutSubtreeIfNeeded()
        }
        func tap(_ x: CGFloat, _ top: CGFloat) async throws {
            let point = NSPoint(x: x, y: view.frame.height - top)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                window.sendEvent(event)
                try await Task.sleep(for: .milliseconds(32))
            }
            try await settle()
        }
        let monitor = s.loop.duetMonitor
        func awaitPreview(replacing previous: UUID? = nil) async throws {
            for _ in 0..<16 {
                if let id = monitor.token, id != previous { return }
                try await settle()
            }
            XCTFail("Duet did not install the expected preview")
        }
        try await settle()
        XCTAssertNil(s.loop.guidedTake)
        let revision = s.loop.revision
        try await tap(73, view.frame.height - 24)
        XCTAssertEqual(s.loop.guidedTake, 0)
        XCTAssertTrue(s.loop.isTakeAudible(0))
        try await tap(73, view.frame.height - 24)
        XCTAssertNil(s.loop.guidedTake)
        XCTAssertEqual(s.loop.revision, revision)
        try await tap(430, view.frame.height - 24)
        try await awaitPreview()
        XCTAssertGreaterThan(view.frame.height, 350)
        try await tap(66, view.frame.height - 27) // compare
        XCTAssertNil(monitor.token)
        try await tap(66, view.frame.height - 27)
        try await awaitPreview()
        try await tap(28, 26) // back
        XCTAssertNil(monitor.token)
        XCTAssertEqual(s.loop.count, 1)
        XCTAssertLessThan(view.frame.height, 220)
        try await tap(430, view.frame.height - 24)
        try await awaitPreview()
        let initial = try XCTUnwrap(monitor.token)
        try await tap(296, 157) // Percussion
        try await awaitPreview(replacing: initial)
        try await tap(415, view.frame.height - 27)
        XCTAssertNil(monitor.token)
        XCTAssertEqual(s.loop.count, 2)
        XCTAssertEqual(s.loop.snapshot().last?.first?.partner, .percussion)
        XCTAssertLessThan(view.frame.height, 270)
        try capture(s, name: "takes-added", maxHeight: 270)
    }

    private func capture(_ s: Studio, name: String, maxHeight: CGFloat, draft: DuetDraft? = nil) throws {
        let view = NSHostingView(rootView: TakeMixer(s: s, draft: draft).environment(s.lights).environment(ParameterFeedback()))
        let rect = CGRect(origin: .zero, size: view.fittingSize).integral
        XCTAssertEqual(rect.width, 490, accuracy: 1)
        XCTAssertLessThanOrEqual(rect.height, maxHeight)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        view.sizingOptions = []
        window.contentView = view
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
