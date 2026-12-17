import AVFoundation
import CoreImage
import MetalKit
import XCTest

@testable import Instrument

final class CovePreviewTests: XCTestCase {
    /// PAD_COVE_MOVIE=1 swift test --filter CovePreviewTests
    /// Eight seconds of the live renderer, exported as a 30 fps image sequence
    /// with the corresponding gesture performance rendered to a stereo WAV.
    @MainActor func testCovePreview() throws {
        guard ProcessInfo.processInfo.environment["PAD_COVE_MOVIE"] == "1" else {
            throw XCTSkip("Opt-in Metal movie capture")
        }
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("No Metal device") }
        let folder = URL(fileURLWithPath: ".build/cove-frames", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = CIContext(mtlDevice: device, options: [.cacheIntermediates: false])

        // Attach a drawable to an invisible window. Leave the real-time clock,
        // audio device and trackpad disconnected throughout the take.
        _ = NSApplication.shared
        let rect = CGRect(x: 0, y: 0, width: 747, height: 446)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = MTKView(frame: rect, device: device)
        view.isPaused = true
        view.autoResizeDrawable = false
        view.framebufferOnly = false
        window.contentView = view
        let pixels = CGSize(width: 1494, height: 892)
        view.drawableSize = pixels
        let studio = Studio()
        studio.undertow()
        let water = Water(studio)
        view.delegate = water
        // The first drawable can still have the window's original backing scale.
        // Present and retire it before recording the full-resolution sequence.
        water.frameTime = 0
        water.clickPreviewTime = 0
        view.draw()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        var hand = HandEngine()
        hand.config = HandConfig(
            map: studio.keymap, layers: studio.scene.layers, settings: studio.neural,
            pressureCurve: studio.pressureCurve, palette: studio.scene.palette, blend: studio.scene.blend)

        var take = [BeatEvent]()
        var timings = [Double]()
        var stages = Set<Int>()
        var mostFingers = 0
        var previous = [PadFinger]()
        for frame in 0..<480 {
            try autoreleasepool {
                let time = Double(frame) / 60
                var contacts = fingers(at: time)
                for i in contacts.indices {
                    if let old = previous.first(where: { $0.id == contacts[i].id }) {
                        contacts[i].velocityX = (contacts[i].x - old.x) * 60
                        contacts[i].velocityY = (contacts[i].y - old.y) * 60
                    }
                }
                previous = contacts
                let events = hand.frame(contacts, at: time)
                // A beat is one second on this export clock. Keep the actual
                // patch, expression and effects, including the studio delay time.
                for var event in events {
                    event.beat = time
                    take.append(event)
                }
                let active = hand.active
                studio.hits.removeAll(keepingCapacity: true)
                for (id, hit) in active { studio.hits[.finger(id)] = hit }
                studio.clicks.consume([.init(time: time, events: events)], active: active)
                stages.insert(studio.clicks.stage)
                mostFingers = max(mostFingers, active.count)

                water.frameTime = time
                water.clickPreviewTime = time
                let target = try XCTUnwrap(view.currentDrawable)
                XCTAssertEqual(target.texture.width, Int(pixels.width), "Frame \(frame)")
                XCTAssertEqual(target.texture.height, Int(pixels.height), "Frame \(frame)")
                view.draw()
                timings.append(try XCTUnwrap(water.offlineGPUTime) * 1000)
                if frame.isMultiple(of: 2) {
                    let image = try XCTUnwrap(CIImage(mtlTexture: target.texture, options: [.colorSpace: space]))
                    let file = folder.appendingPathComponent(String(format: "%04d.png", frame / 2))
                    try context.writePNGRepresentation(
                        of: image.oriented(.downMirrored), to: file, format: .RGBA8, colorSpace: space)
                }
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.001))
        }
        XCTAssertEqual(stages, [0, 1, 2])
        XCTAssertEqual(mostFingers, 3)
        XCTAssertTrue(studio.hits.isEmpty)
        let wav = folder.appendingPathComponent("Cove.wav")
        try Bounce.write(take, beats: 8, bpm: 60, parameters: studio.parameters, to: wav)
        let audio = try AVAudioFile(forReading: wav)
        XCTAssertEqual(audio.processingFormat.channelCount, 2)
        XCTAssertEqual(audio.length, 8 * 48_000)
        timings.sort()
        print(
            "Cove \(view.drawableSize), \(timings.count) frames, GPU median \(timings[timings.count / 2]) ms, p95 \(timings[timings.count * 95 / 100]) ms"
        )
    }

    private func fingers(at t: Double) -> [PadFinger] {
        func ease(_ start: Double, _ end: Double) -> Double {
            let u = unit((t - start) / (end - start))
            return u * u * (3 - 2 * u)
        }
        var touches = [PadFinger]()
        func press(_ id: Int, _ x: Double, _ y: Double, _ load: Double, _ angle: Double, stage: Int = 0) {
            guard load > 0 else { return }
            let shape = ContactFootprint(major: 9 + 10 * load, minor: 6 + 5 * load, angle: angle)
            touches.append(
                PadFinger(
                    id: id, x: x, y: y, pressure: load, area: unit(shape.major * shape.minor / 195),
                    deepPress: stage == 2 ? 1 : (stage == 1 ? load * 0.65 : 0),
                    timestamp: t, pressureStage: stage, footprint: shape))
        }

        // Settle into both physical stops, pull under the deep click, then lift.
        let glide = ease(0.35, 1.55)
        let pull = ease(2.22, 2.91)
        let load = (0.12 + 0.50 * glide + 0.33 * ease(1.57, 2.24)) * (1 - ease(2.87, 3.48))
        let stage = (2.12..<2.98).contains(t) ? 2 : ((1.30..<3.18).contains(t) ? 1 : 0)
        if t >= 0.3 {
            press(
                1, 0.37 + 0.1 * glide + 0.14 * pull, 0.42 + 0.16 * glide - 0.09 * pull, load, 1.8 - pull * 0.45,
                stage: stage)
        }

        // Arpeggiate the chord. Independent swells and trajectories move the
        // three pressure centers through one another's wakes.
        for i in 0..<3 {
            let onset = 3.75 + 0.29 * Double(i)
            let end = 6.86 + 0.2 * Double(i)
            let phase = (t - onset) * 2.9 + Double(i) * 1.7
            let weight = (0.60 + 0.19 * cos(phase)) * ease(onset, onset + 0.36) * (1 - ease(end - 0.43, end))
            let x = [0.26, 0.49, 0.77][i] + 0.029 * sin(phase)
            let y = [0.57, 0.29, 0.68][i] + 0.062 * cos(phase)
            press(i + 2, x, y, weight, [1.15, 1.93, 0.76][i] + 0.14 * sin(phase))
        }
        return touches
    }
}
