import MetalKit
import SwiftUI
import XCTest

@testable import Instrument

final class VisualInspectionTests: XCTestCase {
    @MainActor func testMetalPipelines() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("No Metal device") }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Assets/Ocean.metal"), encoding: .utf8)
        let lib = try device.makeLibrary(source: source, options: nil)
        XCTAssertTrue(
            Set(["sea", "glint", "plane", "contour", "wakeField", "contact", "lens", "propagate",
                 "solarRay", "irradiance"]).isSubset(
                of: Set(lib.functionNames)))
        guard ProcessInfo.processInfo.environment["PAD_PREVIEW"] == "1" else { return }
        // Optional offscreen visual regression check. Use a separate silent
        // session and never request capture from the user's physical trackpad.
        _ = NSApplication.shared
        let s = Studio()
        if ProcessInfo.processInfo.environment["PAD_PREVIEW_MPE"] == "1" { s.mpe = true }
        s.padGeometry = .read(screen: NSScreen.main)
        s.undertow()
        if ProcessInfo.processInfo.environment["PAD_PREVIEW_SYNTH"] == "1" {
            s.select(SynthBank.scenes[0])
            s.arp.enabled = true
            if ProcessInfo.processInfo.environment["PAD_PREVIEW_STRIP"] == "1" { s.focusSynth(0) }
        }
        if ProcessInfo.processInfo.environment["PAD_PREVIEW_SPLIT"] == "1" { s.splitOctaves = true }
        if ProcessInfo.processInfo.environment["PAD_PREVIEW_DUET"] == "1" { s.toggleDuet() }
        if ProcessInfo.processInfo.environment["PAD_PREVIEW_PARTNER"] == "1" { s.flow.voice = .chamber }
        if let value = ProcessInfo.processInfo.environment["PAD_PREVIEW_REPLY"], let mode = FlowResponse(rawValue: value) {
            s.flow = FlowSettings(enabled: true, style: .answer, voice: .orbit, response: mode)
            s.showingDuet = true
        }
        if ProcessInfo.processInfo.environment["PAD_PREVIEW_LATCH"] == "1" { s.toggleLatch() }
        if ProcessInfo.processInfo.environment["PAD_PREVIEW_LIVE"] == "1" {
            s.live.active = true
            s.neural.lfoSource = .sync
        }
        #if APP_STORE
        s.pressureCurve = .balanced
        #endif
        if ProcessInfo.processInfo.environment["PAD_PREVIEW_WIDE"] == "1" {
            s.keymap.root = 1
            s.keymap.scale = .harmonic
        }
        if ProcessInfo.processInfo.environment["PAD_PREVIEW_STRUM"] == "1" {
            s.keymap.mode = .strum
            s.select(.silk)
            s.playKey(PlayingKeys.chords[0], down: true)
        }
        if ProcessInfo.processInfo.environment["PAD_PREVIEW_KEYS"] == "1" {
            s.showingKeys = true
            s.playKey(PlayingKeys.chords[0], down: true)
            s.playKey(PlayingKeys.notes[5], down: true)
        }
        s.audio.start(silent: true)
        if ProcessInfo.processInfo.environment["PAD_PREVIEW_LOOP"] == "1" {
            s.loop.load([Bounce.demo], persist: false)
        }
        if ProcessInfo.processInfo.environment["PAD_PREVIEW_TAKES"] == "1" {
            let score = EnsembleStudy.score(voice: .drums, style: .sway, mix: 0.8, chords: true)
            s.loop.bars = 8
            s.loop.load([score.filter { $0.hit.flowPart != nil },
                         score.filter { $0.hit.flowPart == nil && $0.hit.input == .chords },
                         score.filter { $0.hit.flowPart == nil && $0.hit.input == .pad }], persist: false)
            s.loop.setTakeMix(TakeMix(level: 0.78, solo: true), at: 2)
            s.capturing = true
            s.fullscreen = true
            s.toggleTakeMixer()
            _ = s.handleLiveKey(124, repeating: false)
        }
        var contacts = [
            PadFinger(id: 1, x: 0.26, y: 0.57, pressure: 0.45, area: 0.43, velocityY: 0.15, deepPress: 0.08),
            PadFinger(id: 2, x: 0.49, y: 0.29, pressure: 0.65, area: 0.42, velocityX: 0.12, deepPress: 0.08),
            PadFinger(id: 3, x: 0.77, y: 0.68, pressure: 0.82, area: 0.49, velocityY: 0.71, deepPress: 0.08),
        ]
        if ProcessInfo.processInfo.environment["PAD_PREVIEW_DISCOVER"] == "1" {
            s.toggleDiscovery()
            s.discovery = Discovery(seed: 42)
            // Edit only this isolated in-memory model, never user ratings.
            for (i, scene) in Scene.library.prefix(6).enumerated() { s.discovery.rate(scene, liked: i % 2 == 0) }
            s.scene = s.discovery.next(bank: TimbreBank.build(useMetal: false))
        }
        #if APP_STORE
        // Touch the melody before the accompanying notes. AppKit supplies
        // one shared pressure stream, with no measured contact ellipses.
        let onset = ProcessInfo.processInfo.systemUptime
        var appKit = PadExpression(enhanced: false)
        contacts = zip([2, 1, 3], contacts).map { id, position in
            PadFinger(id: id, x: position.x, y: position.y, pressure: 0.30, timestamp: onset)
        }
        _ = appKit.update(contacts)
        if ProcessInfo.processInfo.environment["PAD_PREVIEW_CLICK"] == nil {
            contacts = try XCTUnwrap(appKit.pressure(stage: 1, value: 0.65, time: onset + 0.05))
                .sorted { $0.x < $1.x }
        }
        #else
        for i in contacts.indices {
            let shape = ContactFootprint(
                major: [10, 17, 21][i], minor: [7, 8, 13][i], angle: [1.15, 1.93, 0.76][i])
            contacts[i].footprint = shape
            contacts[i].area = unit(shape.major * shape.minor / 195)
        }
        #endif
        if ProcessInfo.processInfo.environment["PAD_PREVIEW_IDLE"] == "1" { contacts.removeAll() }
        if let value = ProcessInfo.processInfo.environment["PAD_PREVIEW_CHORD"],
            let number = Int(value), PlayingKeys.chords.indices.contains(number - 1)
        {
            s.playKey(PlayingKeys.chords[number - 1], down: true)
        }
        s.touches(contacts)
        for size in [
            CGSize(width: 990, height: 620), CGSize(width: 1440, height: 900),
            CGSize(width: 1666, height: 1041), CGSize(width: 1710, height: 1074),
        ] {
            // Preview both shields without attaching a TrackpadView, capturing
            // a device, requesting permission or creating a system event tap.
            if ProcessInfo.processInfo.environment["PAD_PREVIEW_LOCK"] == "1" {
                s.fullscreen = true
                s.capturing = true
                #if !APP_STORE
                s.rawActive = true
                s.gestureStatus = size.width == 990 ? .needsAccess : .active
                #endif
            }
            if ProcessInfo.processInfo.environment["PAD_PREVIEW_CURVE"] == "1" {
                s.showingPressure = true
                s.editingAftertouch = ProcessInfo.processInfo.environment["PAD_PREVIEW_AFTERTOUCH"] == "1"
                s.capturing = size.width > 990
                if ProcessInfo.processInfo.environment["PAD_PREVIEW_FIT"] == "1" {
                    s.capturing = true
                    #if !APP_STORE
                    s.rawActive = true
                    #endif
                    s.pressureFit = PressureFit(phase: .comparing, message: "Play a few notes and compare.",
                        proposed: .init(light: 0.245, full: 0.7, sensitivity: 0.44), hearingFit: true,
                        shared: !s.rawActive)
                }
                s.fullscreen = s.capturing
                #if !APP_STORE
                s.gestureStatus = s.capturing ? .active : .idle
                s.rawActive = s.capturing
                #endif
            }
            let rect = CGRect(origin: .zero, size: size)
            let win = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
            win.isReleasedWhenClosed = false
            if ProcessInfo.processInfo.environment["PAD_PREVIEW_PARAMETER"] == "1" { s.scene.feedback = 0.72 }
            let feedback = ParameterFeedback()
            if ProcessInfo.processInfo.environment["PAD_PREVIEW_PARAMETER"] == "1" { feedback.preview() }
            let view = NSHostingView(rootView: Deck(s: s, feedback: feedback))
            view.sizingOptions = []
            win.contentView = view
            view.frame = rect
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.17))
            func locate(_ v: NSView) -> MTKView? {
                if let mtk = v as? MTKView { return mtk }
                for sub in v.subviews {
                    if let found = locate(sub) { return found }
                }
                return nil
            }
            let ocean = try XCTUnwrap(locate(view))
            let actual = ocean.convert(ocean.bounds, to: view)
            print("Water bounds in points", actual)
            let settings = UserDefaults.standard
            let displayWidth = settings.double(forKey: "displayWidthMM")
            let sensor = s.padGeometry.size(
                widthMM: settings.double(forKey: "padWidthMM"),
                heightMM: settings.double(forKey: "padHeightMM"), displayWidthMM: displayWidth)
            let offset = s.padGeometry.offset(
                pointsForMM: settings.double(forKey: "padOffsetMM"), displayWidthMM: displayWidth)
            let layout = PadLayout(canvas: size, sensor: sensor, offset: offset)
            let expected = layout.water
            XCTAssertEqual(actual.midX, expected.midX, accuracy: 0.6)
            XCTAssertEqual(actual.width, expected.width, accuracy: 0.6)
            XCTAssertEqual(actual.height, expected.height, accuracy: 0.6)
            let d = try XCTUnwrap(ocean.device)
            ocean.framebufferOnly = false
            let water = try XCTUnwrap(ocean.delegate as? Water)
            XCTAssertEqual(CGFloat(water.padFraction) * actual.width, layout.pad.width, accuracy: 0.6)
            // Every rendered note and impulse must stay on its actual key
            // when the water extends into the surroundings.
            for i in 0..<s.keymap.count {
                let x = s.keymap.center(i)
                let glassX = actual.minX + actual.width * CGFloat(water.waterX(Float(x)))
                XCTAssertEqual(glassX, layout.pad.minX + x * layout.pad.width, accuracy: 0.6)
            }
            water.frameTime = 0.5
            s.touches(contacts)
            let rocking = ProcessInfo.processInfo.environment["PAD_PREVIEW_BEND"] == "1"
            let lfo = ProcessInfo.processInfo.environment["PAD_PREVIEW_LFO"] == "1"
            let stretch = ProcessInfo.processInfo.environment["PAD_PREVIEW_STRETCH"] == "1"
            if stretch {
                var sim = HandEngine()
                for i in 0...50 {
                    let time = Double(i) / 120
                    var frame = contacts
                    let x = 0.49 + max(0, Double(i - 15) / 300)
                    frame[1] = PadFinger(
                        id: 2, x: x, y: 0.29, pressure: 0.78, area: contacts[1].area,
                        deepPress: 1, pressureStage: i > 10 ? 2 : 1, footprint: contacts[1].footprint)
                    _ = sim.frame(frame, at: time)
                }
                s.touches([])
                for (id, hit) in sim.active { s.hits[.finger(id)] = hit }
                XCTAssertGreaterThan(try XCTUnwrap(sim.active[2]?.neural?.stretchCents), 30)
            }
            if rocking || lfo {
                var sim = HandEngine()
                if rocking { sim.config.settings.vibratoCents = 36 }
                for i in 0...125 {
                    let time = Double(i) / 120
                    let x = 0.49 + 0.015 * sin(time * 12 * .pi)
                    var frame = contacts
                    frame[1] = PadFinger(id: 2, x: x, y: 0.29, pressure: 0.65, area: 0.42)
                    _ = sim.frame(frame, at: time)
                }
                s.touches([])
                for (id, hit) in sim.active { s.hits[.finger(id)] = hit }
                if rocking {
                    XCTAssertGreaterThan(try XCTUnwrap(sim.active[2]?.neural?.articulation?.vibratoCents), 10)
                } else {
                    XCTAssertGreaterThan(try XCTUnwrap(sim.active[2]?.neural?.articulation?.lfo?.depth), 0.6)
                    XCTAssertEqual(sim.active[2]?.soundingPitch, sim.active[2]?.pitch)
                }
            }
            if let value = ProcessInfo.processInfo.environment["PAD_PREVIEW_CLICK"], let stage = Int(value) {
                s.touches([])
                s.touches(contacts)
                #if APP_STORE
                var pressed = appKit
                let fingers = try XCTUnwrap(pressed.pressure(stage: stage, value: 0.85, time: onset + 0.05))
                #else
                var fingers = contacts
                fingers[1].pressureStage = stage
                fingers[1].pressure = 0.95
                #endif
                s.touches(fingers)
                XCTAssertEqual(s.clicks.stage, stage)
                water.clickPreviewTime = try XCTUnwrap(s.clicks.impulses.last?.start) + 0.24
            }
            var timings = [Double]()
            for _ in 0..<9 {
                ocean.draw()
                timings.append(try XCTUnwrap(water.offlineGPUTime) * 1000)
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.018))
            }
            print("Ocean at \(ocean.drawableSize) median GPU time \(timings.sorted()[4]) ms")
            let target = try XCTUnwrap(ocean.currentDrawable)
            ocean.draw()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
            let ci = try XCTUnwrap(
                CIImage(mtlTexture: target.texture, options: [.colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!]))
            let cg = try XCTUnwrap(CIContext(mtlDevice: d).createCGImage(ci.oriented(.downMirrored), from: ci.extent))
            let iv = NSImageView(frame: ocean.bounds)
            iv.image = NSImage(cgImage: cg, size: ocean.bounds.size)
            ocean.addSubview(iv)
            view.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
            view.cacheDisplay(in: rect, to: bitmap)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: ".build/visual-\(Int(size.width)).png"))
            win.close()
        }
    }
}
