import MetalKit
import SwiftUI
import XCTest

@testable import Instrument

/// PAD_PRACTICE_PREVIEW=1 swift test --filter PracticeCaptureTests
/// Use the shipped songs and the real Backing action, with no audio output,
/// MIDI connection, TrackpadView or visible window.
@MainActor final class PracticeCaptureTests: XCTestCase {
    func testBackingGuideOnDeckAndTakeMixer() throws {
        guard ProcessInfo.processInfo.environment["PAD_PRACTICE_PREVIEW"] == "1" else { return }
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No Metal device") }
        _ = NSApplication.shared
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let name = "PracticeCapture." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let songs = folder.appendingPathComponent("Songs")
        defer {
            prefs.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: folder)
        }
        let package = Process()
        package.executableURL = URL(fileURLWithPath: "/bin/bash")
        package.arguments = [root.appendingPathComponent("Tools/Distribution/package-songs.sh").path, songs.path]
        try package.run()
        package.waitUntilExit()
        XCTAssertEqual(package.terminationStatus, 0)

        // B4 → C♯5 → D5 at the right edge, then F♯4 → E4 → D4 on the
        // upper left. Show two incoming notes over active accompaniment.
        for (song, beat) in [(Song.backshore, 8.21), (Song.moonPool, 6.08)] {
            let source = try song.read(in: songs)
            let s = Studio(preferences: prefs, loopFile: folder.appendingPathComponent(song.rawValue + ".loop"))
            s.loop.onSave = {}
            s.loop.onTransport = { _ in }
            defer { s.panic() }
            try s.openSong(source, muteLead: song.lead)
            let guide = try XCTUnwrap(s.loop.guidedTake)
            XCTAssertFalse(s.loop.isTakeAudible(guide))
            XCTAssertEqual(s.splitOctaves, song == .moonPool)

            // The playhead never moves backwards before its time anchor.
            // Chase the notes at this beat with a future timestamp so the
            // 3 ms timer cannot drift between layouts or during GPU work.
            s.loop.follow(ClockBeat(position: beat, time: ProcessInfo.processInfo.systemUptime + 120,
                                    bpm: Double(source.bpm), seek: true))
            XCTAssertFalse(s.loop.sounding.isEmpty)
            let cues = s.loop.padCues(map: s.keymap, split: s.splitOctaves)
            XCTAssertEqual(cues.map(\.lane), song == .backshore ? [8, 9, 10] : [2, 1, 0])
            XCTAssertEqual(cues.first?.until, 0)
            XCTAssertTrue(cues.allSatisfy { $0.upper == s.splitOctaves })
            for size in [CGSize(width: 990, height: 620), CGSize(width: 1440, height: 900)] {
                try autoreleasepool {
                    s.padGeometry = PadGeometry(screenPoints: size, displayMM: CGSize(width: 286, height: 179),
                                                sensorMM: CGSize(width: 130, height: 80), isBuiltin: true)
                    let view = NSHostingView(rootView: Deck(s: s).defaultAppStorage(prefs))
                    try capture(view, size: size, name: "\(song.rawValue)-\(Int(size.width))",
                                waterTime: beat * 60 / Double(source.bpm))
                }
            }
            let mixer = NSHostingView(rootView: TakeMixer(s: s).environment(s.lights)
                .environment(ParameterFeedback()).defaultAppStorage(prefs))
            try capture(mixer, size: mixer.fittingSize, name: song.rawValue + "-takes")
            XCTAssertEqual(s.loop.position, beat, accuracy: 0.0001)
        }
    }

    private func capture<Content: View>(_ view: NSHostingView<Content>, size: CGSize, name: String,
                                        waterTime: Double? = nil) throws {
        let rect = CGRect(origin: .zero, size: size).integral
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        view.sizingOptions = []
        window.contentView = view
        view.frame = rect
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.18))
        if let waterTime { try compositeWater(in: view, time: waterTime) }
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
        view.cacheDisplay(in: rect, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: ".build/practice-\(name).png"), options: .atomic)
    }

    /// AppKit's display cache omits the Metal drawable. Composite its
    /// completed texture at the real water view's bounds before capture.
    private func compositeWater(in root: NSView, time: Double) throws {
        func surface(in view: NSView) -> MTKView? {
            if let ocean = view as? MTKView { return ocean }
            for subview in view.subviews {
                if let ocean = surface(in: subview) { return ocean }
            }
            return nil
        }
        let ocean = try XCTUnwrap(surface(in: root))
        let water = try XCTUnwrap(ocean.delegate as? Water)
        ocean.framebufferOnly = false
        water.frameTime = time
        for _ in 0..<9 {
            ocean.draw()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.018))
        }
        let drawable = try XCTUnwrap(ocean.currentDrawable)
        ocean.draw()
        XCTAssertNotNil(water.offlineGPUTime)
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let image = try XCTUnwrap(CIImage(mtlTexture: drawable.texture, options: [.colorSpace: space]))
        let context = CIContext(mtlDevice: try XCTUnwrap(ocean.device))
        let frame = try XCTUnwrap(context.createCGImage(image.oriented(.downMirrored), from: image.extent))
        let layer = NSImageView(frame: ocean.bounds)
        layer.image = NSImage(cgImage: frame, size: ocean.bounds.size)
        ocean.addSubview(layer)
    }
}
