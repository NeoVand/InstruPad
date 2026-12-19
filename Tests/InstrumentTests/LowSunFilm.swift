import AVFoundation
import CoreImage
import CoreText
import MetalKit
import SwiftUI
import XCTest

@testable import Instrument

/// PAD_SYNTH_FILM=1 swift test -c release --filter SynthReelTests
/// Use "stills" for four preview frames. No live input, screen or audio capture.
@MainActor
final class LowSunFilm {
    private struct Cue {
        let beat: Double
        let layer: Int
        let page: SynthPage
        let title, tip: String
    }

    private let cues = [
        Cue(beat: 0, layer: 0, page: .browse, title: "Start with electric keys",
            tip: "Click the name in layer A. Choose E Piano, then Beach Bum."),
        Cue(beat: 8, layer: 1, page: .browse, title: "Let pressure bring in a voice",
            tip: "Put Vowel in B. Choose Rise, then press into a held note."),
        Cue(beat: 16, layer: 0, page: .edit, title: "Bow the next phrase",
            tip: "Choose Draemy from Axis. Slide up to brighten the bow."),
        Cue(beat: 24, layer: 1, page: .edit, title: "Shape the second layer",
            tip: "Open B’s sliders. Try Width to thin out Marigold’s pulse."),
        Cue(beat: 31.56, layer: 0, page: .edit, title: "Give each note an edge",
            tip: "Listen for Dielectric’s filter opening at the start of each note."),
        Cue(beat: 40, layer: 1, page: .edit, title: "Move through a wavetable",
            tip: "Set Vowel’s LFO to Position. One cycle takes a full bar."),
        Cue(beat: 48, layer: 2, page: .edit, title: "Reach the third layer",
            tip: "Add Draemy in C. Press deeper to hear it join the keys."),
        Cue(beat: 56, layer: 0, page: .edit, title: "Finish with finger vibrato",
            tip: "Rock gently left and right as you hold the last A."),
    ]
    private let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private let canvas = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private let pad = CGRect(x: 64, y: 334, width: 976, height: 584)
    private let panel = CGRect(x: 1074, y: 334, width: 782, height: 584)
    private let colors = [0x68ebd8, 0xffb17d, 0xbcadff]
    private let map = Keymap(root: 4, octave: 1, scale: .mixolydian, mode: .glide)
    private var panels = [CGImage]()
    private var backing = [String]()
    private var levels = SIMD3<Double>.zero
    private var current = [Layer]()
    private var waveform = CGMutablePath()

    func render(_ events: [BeatEvent], bpm: Int, audio: AVAudioPCMBuffer, url: URL, stills: Bool) throws {
        _ = NSApplication.shared
        let isolated = try XCTUnwrap(UserDefaults(suiteName: "LowSun." + UUID().uuidString))
        let studio = Studio(discoveryDefaults: isolated)
        studio.loop.onSave = {}
        studio.keymap = map
        let melody = events.filter { $0.hit.input == .pad }
        for cue in cues {
            let start = try XCTUnwrap(melody.first { $0.kind == .on && $0.beat >= cue.beat })
            let stack = start.hit.layers
            if current.isEmpty { current = stack }
            XCTAssertTrue(stack.indices.contains(cue.layer))
            let silent = Array(repeating: Layer(0, 0, on: false), count: 3 - stack.count)
            studio.scene = Scene(name: "Low Sun", layers: stack + silent, blend: .rise)
            panels.append(try snapshot(studio, cue: cue))
        }
        for section in 0..<4 {
            var voices = [String]()
            for e in events where e.kind == .on && e.hit.input == .keys && Int(e.beat / 16) == section {
                for l in e.hit.layers where !voices.contains(l.name) { voices.append(l.name) }
            }
            backing.append(voices.joined(separator: "   ·   "))
        }
        let channels = try XCTUnwrap(audio.floatChannelData)
        let samples = Int(audio.frameLength)
        for i in 0..<186 {
            var energy: Double = 0
            let range = (i * samples / 186)..<((i + 1) * samples / 186)
            for n in range {
                let a = channels[0][n], b = channels[1][n]
                energy += Double(a * a + b * b)
            }
            let height = 2 + min(24, 74 * sqrt(energy / Double(range.count)))
            let x = Double(585 + 4 * i)
            waveform.move(to: CGPoint(x: x, y: 998 - height))
            waveform.addLine(to: CGPoint(x: x, y: 998 + height))
        }

        let gpu = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let renderer = CIContext(mtlDevice: gpu, options: [.cacheIntermediates: false])
        let rect = CGRect(x: 0, y: 0, width: 732, height: 438)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = MTKView(frame: rect, device: gpu)
        view.isPaused = true
        view.autoResizeDrawable = false
        view.framebufferOnly = false
        window.contentView = view
        view.drawableSize = CGSize(width: 1464, height: 876)
        let water = Water(studio)
        view.delegate = water
        water.frameTime = 0
        water.clickPreviewTime = 0
        view.draw()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))

        let duration = Double(samples) / audio.format.sampleRate
        let encoder = stills ? nil : try encoder(wav: url, duration: duration)
        let pipe = (encoder?.standardInput as? Pipe)?.fileHandleForWriting
        defer {
            try? pipe?.close()
            encoder?.waitUntilExit()
        }
        var cursor = 0
        let shots = [2.12, 17.27, 36.37, 50.16].map { 2 * Int(($0 * 1800 / Double(bpm)).rounded()) }
        // The water simulation runs at its native 60 Hz. Only read back
        // every other frame. Sample the very same gesture stream as the WAV.
        for i in 0..<(2 * Int(ceil(duration * 30))) {
            if stills && !shots.contains(where: { $0 >= i && $0 - i <= 48 }) { continue }
            try autoreleasepool {
                let time = Double(i) / 60
                let beat = time * Double(bpm) / 60
                while cursor < melody.count && melody[cursor].beat <= beat {
                    let event = melody[cursor]
                    var hit = event.hit
                    // Project the played pitch, including the scoops and
                    // glides, onto E Mixolydian's eleven visible lanes.
                    let lo = (0..<map.count - 1).last { Double(map.pitch($0)) <= hit.pitch } ?? 0
                    let ratio = (hit.pitch - Double(map.pitch(lo))) / Double(map.pitch(lo + 1) - map.pitch(lo))
                    hit.x = unit(map.center(lo) + ratio / Double(map.count))
                    studio.hits[.finger(hit.id)] = event.kind == .off ? nil : hit
                    cursor += 1
                }
                let active = studio.hits.values.max { $0.id < $1.id }
                if let active { current = active.layers }
                let weight = sqrt(active?.touch?.level ?? 0)
                let target = (active?.layerGains ?? .zero) * weight
                for k in 0..<3 { levels[k] += (target[k] - levels[k]) * (target[k] > levels[k] ? 0.5 : 0.16) }
                water.frameTime = time
                water.clickPreviewTime = time
                let screen = try XCTUnwrap(view.currentDrawable)
                view.draw()
                _ = try XCTUnwrap(water.offlineGPUTime)
                guard stills ? shots.contains(i) : i.isMultiple(of: 2) else { return }
                let ci = try XCTUnwrap(CIImage(mtlTexture: screen.texture, options: [.colorSpace: space]))
                let image = try XCTUnwrap(renderer.createCGImage(ci.oriented(.downMirrored), from: ci.extent))
                let surface = try compose(image, beat: beat, hits: studio.surfaceNotes, bpm: bpm)
                if let pipe {
                    let bytes = try XCTUnwrap(surface.data)
                    try pipe.write(contentsOf: Data(bytesNoCopy: bytes, count: 1920 * 1080 * 4, deallocator: .none))
                } else {
                    let image = try XCTUnwrap(surface.makeImage())
                    let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                    try png.write(to: URL(fileURLWithPath: ".build/LowSun-\(i).png"), options: .atomic)
                }
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.001))
        }
        if let encoder {
            try pipe?.close()
            encoder.waitUntilExit()
            XCTAssertEqual(encoder.terminationStatus, 0)
            XCTAssertEqual(cursor, melody.count)
            XCTAssertTrue(studio.hits.isEmpty)
        }
    }

    // Capture the shipping editor directly, including the actual recipe
    // controls, using an off-screen hosting view for the native menus.
    private func snapshot(_ studio: Studio, cue: Cue) throws -> CGImage {
        let editor = SynthEditor(s: studio, index: cue.layer, page: cue.page)
            .environment(studio.lights).environment(ParameterFeedback())
        let view = NSHostingView(rootView: editor)
        let rect = CGRect(x: 0, y: 0, width: 556, height: 415)
        let win = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        defer { win.close() }
        view.sizingOptions = []
        win.contentView = view
        view.frame = rect
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.15))
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
        view.cacheDisplay(in: rect, to: bitmap)
        return try XCTUnwrap(bitmap.cgImage)
    }

    // Stream opaque RGBA frames. Avoid a directory full of intermediate JPEGs.
    private func encoder(wav: URL, duration: Double) throws -> Process {
        let tool = Process()
        let paths = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]
        let ffmpeg = try XCTUnwrap(paths.first { FileManager.default.isExecutableFile(atPath: $0) })
        tool.executableURL = URL(fileURLWithPath: ffmpeg)
        tool.standardInput = Pipe()
        tool.arguments = [
            "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "1920x1080",
            "-framerate", "30", "-i", "pipe:0", "-i", wav.path, "-map", "0:v", "-map", "1:a",
            "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p,fade=out:st=\(duration - 1.4):d=1.4",
            "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
            "-c:v", "libx264", "-preset", "fast", "-crf", "17", "-maxrate", "5600k", "-bufsize", "8000k",
            "-c:a", "aac", "-b:a", "256k", "-af", "afade=t=out:st=\(duration - 1.8):d=1.8",
            "-shortest", "-movflags", "+faststart", wav.deletingLastPathComponent().appending(path: "LowSun.mp4").path,
        ]
        try tool.run()
        return tool
    }
}

private extension LowSunFilm {
    func tint(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }

    func text(_ c: CGContext, _ string: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
              _ rgb: Int, anchor: CGFloat = 0, weight: NSFont.Weight = .medium,
              tracking: CGFloat = 0, serif: Bool = false, limit: CGFloat = 1920) {
        var font = NSFont.systemFont(ofSize: size, weight: weight)
        if serif, let descriptor = font.fontDescriptor.withDesign(.serif) {
            font = NSFont(descriptor: descriptor, size: size) ?? font
        }
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: string, attributes: [.font: font, .foregroundColor: tint(rgb), .kern: tracking]))
        let box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let scale = min(1, limit / max(1, box.width))
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.scaleBy(x: scale, y: scale)
        c.textPosition = CGPoint(x: -box.minX - anchor * box.width, y: -font.capHeight / 2)
        CTLineDraw(line, c)
        c.restoreGState()
    }

    func compose(_ image: CGImage, beat: Double, hits: [Hit], bpm: Int) throws -> CGContext {
        let c = try XCTUnwrap(CGContext(
            data: nil, width: 1920, height: 1080, bitsPerComponent: 8, bytesPerRow: 1920 * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.interpolationQuality = .high
        c.setLineCap(.round)
        let ocean = [0x0c2232, 0x07121e, 0x0a1d29].map { tint($0).cgColor }
        let gradient = try XCTUnwrap(CGGradient(colorsSpace: space, colors: ocean as CFArray, locations: nil))
        c.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: canvas.maxX, y: canvas.maxY), options: [])
        header(c, beat: beat, bpm: bpm)
        trackpad(c, image: image, hits: hits)

        let index = cues.lastIndex { $0.beat <= beat } ?? 0
        let cue = cues[index]
        let u = index == 0 ? 1 : unit((beat - cue.beat) / 0.32)
        let mix = u * u * (3 - 2 * u)
        c.saveGState()
        c.addPath(CGPath(roundedRect: panel, cornerWidth: 28, cornerHeight: 28, transform: nil))
        c.clip()
        if mix < 1 { c.draw(panels[index - 1], in: panel) }
        c.setAlpha(mix)
        c.draw(panels[index], in: panel)
        c.restoreGState()
        func caption(_ i: Int, alpha: Double, offset: Double) {
            let part = cues[i]
            c.saveGState()
            c.setAlpha(alpha)
            let name = String(format: "%02d   /   ", i + 1) + (part.page == .edit ? "EDIT" : "BROWSE")
            text(c, name, pad.minX, 252 + offset, 21, colors[part.layer], tracking: 2.5)
            text(c, part.title, pad.minX, 183 + offset, 52, 0xf0f6fc, weight: .semibold, tracking: -1, limit: 973)
            text(c, part.tip, pad.minX, 115 + offset, 31, 0xb3ccdf, weight: .regular, limit: 970)
            c.restoreGState()
        }
        if mix < 1 { caption(index - 1, alpha: 1 - mix, offset: 12 * mix) }
        caption(index, alpha: mix, offset: -12 * (1 - mix))
        layers(c, beat: beat)
        return c
    }

    func header(_ c: CGContext, beat: Double, bpm: Int) {
        c.saveGState()
        c.translateBy(x: 91, y: 998)
        c.rotate(by: -.pi / 10)
        c.setStrokeColor(tint(colors[0]).cgColor)
        c.setLineWidth(4)
        for (i, length) in [21.0, 36, 51, 36, 21].enumerated() {
            let x = Double(i - 2) * 10
            c.move(to: CGPoint(x: x, y: -length / 2))
            c.addLine(to: CGPoint(x: x, y: length / 2))
        }
        c.strokePath()
        c.restoreGState()
        text(c, "InstruPad", 139, 998, 40, 0xeaf4fa, weight: .semibold, tracking: -1.25)
        text(c, "Low Sun", 362, 998, 39, 0xffd5af, serif: true)
        text(c, "9 SYNTHS    /    \(bpm) BPM", panel.maxX, 998, 22, 0xb8cfdf, anchor: 1, tracking: 2.6)

        c.saveGState()
        c.setLineWidth(2.3)
        c.addPath(waveform)
        c.setStrokeColor(tint(0x385468).cgColor)
        c.strokePath()
        c.clip(to: CGRect(x: 583, y: 950, width: 744 * beat / 68, height: 92))
        c.addPath(waveform)
        c.setStrokeColor(tint(colors[0]).cgColor)
        c.strokePath()
        c.restoreGState()
    }

    func trackpad(_ c: CGContext, image: CGImage, hits: [Hit]) {
        c.saveGState()
        c.addPath(CGPath(roundedRect: pad, cornerWidth: 31, cornerHeight: 31, transform: nil))
        c.clip()
        c.draw(image, in: pad)
        let lanes = LaneSignal.read(map, hits)
        for (i, lane) in lanes.enumerated() {
            let x = pad.minX + pad.width * map.center(i)
            text(c, noteName(lane.pitch), x, pad.maxY - 40, 23, lane.on ? 0xffbb87 : 0xe2edf4, anchor: 0.5)
            if lane.on {
                let cents = Int((100 * lane.bend).rounded())
                text(c, String(format: "%+d¢", cents), x, pad.maxY - 66, 16, 0xffd5af, anchor: 0.5)
            }
            c.setFillColor(tint(lane.on ? colors[0] : 0xb5daeb, lane.on ? 1 : 0.13).cgColor)
            c.fillEllipse(in: CGRect(x: x - 20, y: pad.minY + 20, width: 40, height: 40))
            text(c, Keymap.keys[i], x, pad.minY + 40, 20, lane.on ? 0x07141e : 0xdcebf5, anchor: 0.5)
        }
        c.restoreGState()
        c.saveGState()
        c.addPath(PadPerimeter(cornerRadius: 31).path(in: pad).cgPath)
        c.setStrokeColor(tint(0xbcdeeb, 0.62).cgColor)
        c.setLineWidth(1.4)
        c.strokePath()
        c.restoreGState()
    }

    func layers(_ c: CGContext, beat: Double) {
        for i in 0..<3 {
            let x = panel.minX + 273 * CGFloat(i)
            let layer = current.indices.contains(i) ? current[i] : nil
            let color = layer == nil ? 0x627b8e : colors[i]
            text(c, ["LAYER A", "LAYER B", "LAYER C"][i], x, 252, 20, color, tracking: 1.9)
            text(c, layer?.name ?? "—", x, 199, 33, layer == nil ? color : 0xe2edf4, limit: 230)
            c.setLineWidth(5)
            c.setStrokeColor(tint(0x284556).cgColor)
            c.move(to: CGPoint(x: x, y: 156))
            c.addLine(to: CGPoint(x: x + 230, y: 156))
            c.strokePath()
            if levels[i] > 0.005, layer != nil {
                c.setStrokeColor(tint(color).cgColor)
                c.move(to: CGPoint(x: x, y: 156))
                c.addLine(to: CGPoint(x: x + 230 * unit(levels[i] * 1.85), y: 156))
                c.strokePath()
            }
        }
        text(c, "BACKING", panel.minX, 83, 18, 0x89a5b9, tracking: 1.7)
        text(c, backing[min(3, Int(beat / 16))], panel.minX + 128, 83, 25, 0xb5ccdb, limit: 648)
    }
}
