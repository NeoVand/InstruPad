import AVFoundation
import CoreImage
import ImageIO
import MetalKit
import XCTest

@testable import Instrument

final class PerformanceMovieTests: XCTestCase {
    func testStudyTracksManualVibrato() throws {
        let events = TheLastLight.score()
        var playing = Set<Int>()
        var patches = Set<Int>()
        var vibrato = [Double]()
        var started = [Int: Double]()
        var age = 0.0
        for event in events {
            XCTAssertGreaterThanOrEqual(event.beat, age)
            age = event.beat
            let hit = event.hit
            if event.kind == .on {
                XCTAssertTrue(playing.insert(hit.id).inserted)
                started[hit.id] = age
                patches.insert(try XCTUnwrap(hit.layers.first?.patch))
            } else if event.kind == .off {
                XCTAssertNotNil(playing.remove(hit.id))
            } else if hit.input == .pad {
                let bend = (hit.soundingPitch - hit.pitch) * 100
                if age - (started[hit.id] ?? 0) < 0.10 { XCTAssertEqual(bend, 0, accuracy: 0.01) }
                vibrato.append(bend)
            }
        }
        XCTAssertEqual(patches, [3, 13, 14])
        XCTAssertTrue(playing.isEmpty)
        XCTAssertLessThan(age, Double(TheLastLight.seconds))
        XCTAssertLessThan(try XCTUnwrap(vibrato.min()), -18)
        XCTAssertGreaterThan(try XCTUnwrap(vibrato.max()), 18)
        XCTAssertGreaterThan(vibrato.filter { abs($0) > 12 }.count, 260)
        print(
            "Finger vibrato, \(vibrato.filter { abs($0) > 12 }.count) samples beyond 12 cents, \(vibrato.min() ?? 0) to \(vibrato.max() ?? 0) cents"
        )
    }

    /// Set PAD_LAST_LIGHT=1 to render, or use Tools/Performance/render.sh.
    @MainActor func testRenderPerformance() throws {
        guard ProcessInfo.processInfo.environment["PAD_LAST_LIGHT"] == "1" else {
            throw XCTSkip("Opt-in violin performance export")
        }
        let folder = URL(fileURLWithPath: ".build/last-light", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let events = TheLastLight.score()
        let wav = folder.appendingPathComponent("the-last-light.wav")
        try Bounce.write(
            events, beats: TheLastLight.seconds, bpm: 60,
            parameters: TheLastLight.scene.parameters(bpm: 72, volume: 0.76), to: wav)
        let audio = try AVAudioFile(forReading: wav)
        XCTAssertEqual(audio.length, Int64(48_000 * TheLastLight.seconds))
        XCTAssertEqual(audio.processingFormat.channelCount, 2)

        let gpu = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let renderer = CIContext(mtlDevice: gpu, options: [.cacheIntermediates: false])
        _ = NSApplication.shared
        let rect = CGRect(x: 0, y: 0, width: 747, height: 446)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = MTKView(frame: rect, device: gpu)
        view.isPaused = true
        view.autoResizeDrawable = false
        view.framebufferOnly = false
        window.contentView = view
        view.drawableSize = CGSize(width: 1494, height: 892)
        let studio = Studio()
        studio.keymap = TheLastLight.map
        let water = Water(studio)
        view.delegate = water
        water.frameTime = 0
        water.clickPreviewTime = 0
        view.draw()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        let overlay = PerformanceFrame()
        var cursor = 0
        // Feed the same event stream as the audio bounce, including changes
        // shorter than a rendered frame. Draw water at 60 Hz and export at 30.
        for i in 0..<(TheLastLight.seconds * 60) {
            try autoreleasepool {
                let time = Double(i) / 60
                while cursor < events.count && events[cursor].beat <= time {
                    let event = events[cursor]
                    let hit = event.hit
                    let key: InputID = hit.input == .pad ? .finger(hit.id) : .key(0, hit.id)
                    studio.hits[key] = event.kind == .off ? nil : hit
                    cursor += 1
                }
                water.frameTime = time
                water.clickPreviewTime = time
                let target = try XCTUnwrap(view.currentDrawable)
                view.draw()
                _ = try XCTUnwrap(water.offlineGPUTime)
                guard i.isMultiple(of: 2) else { return }
                let violin = studio.hits.values.filter { $0.input == .pad }.max { $0.id < $1.id }
                let ci = try XCTUnwrap(CIImage(mtlTexture: target.texture, options: [.colorSpace: space]))
                let pad = try XCTUnwrap(renderer.createCGImage(ci.oriented(.downMirrored), from: ci.extent))
                XCTAssertEqual(pad.width, 1494)
                let frame = try overlay.image(
                    water: pad, time: time, cents: violin.map { ($0.soundingPitch - $0.pitch) * 100 },
                    note: violin.map { noteName(Int($0.pitch.rounded())) })
                let path = folder.appendingPathComponent(String(format: "%04d.jpg", i / 2))
                let jpeg = try XCTUnwrap(
                    CGImageDestinationCreateWithURL(path as CFURL, "public.jpeg" as CFString, 1, nil))
                CGImageDestinationAddImage(
                    jpeg, frame, [kCGImageDestinationLossyCompressionQuality: 0.96] as CFDictionary)
                XCTAssertTrue(CGImageDestinationFinalize(jpeg))
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.001))
        }
        XCTAssertEqual(cursor, events.count)
        XCTAssertTrue(studio.hits.isEmpty)
    }
}
