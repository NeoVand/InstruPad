import AVFoundation
import CoreImage
import CoreText
import MetalKit
import XCTest

@testable import Instrument

/// PAD_DUET_FILM=1 swift test -c release --filter DuetFilmTests
/// Use "stills" for four frames or "audio" to skip Metal and ffmpeg.
/// Everything comes from synthetic gestures, not a saved session or live device.
@MainActor
final class DuetFilmTests: XCTestCase {
    func testSecondTide() throws {
        let mode = ProcessInfo.processInfo.environment["PAD_DUET_FILM"] ?? ""

        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SecondTide." + UUID().uuidString))
        let studio = Studio(discoveryDefaults: defaults)
        studio.loop.onSave = {}
        studio.loop.bars = 8
        studio.loop.bpm = 96
        studio.scene = try XCTUnwrap(Scene.library.first { $0.name == "Sunbreak" })
        studio.keymap = Keymap(root: 2, scale: .majorPent, mode: .guided)
        studio.neural.vibratoCents = 19
        studio.flow = FlowSettings(enabled: true, style: .answer, voice: .orbit,
                                   fill: 0.84, mix: 0.86, follow: false, tails: true, latch: false)
        studio.flow.response = .mirror
        studio.chordMix = 0.45

        // The last take is the partner. A single Undo leaves the original
        // player intact, so the listener can try answering the same calls.
        let score = SecondTide.perform(studio)
        let partner = score.filter { $0.hit.flowPart != nil }
        let player = score.filter { $0.hit.flowPart == nil }
        let keys = player.filter { $0.hit.playbackInput == .chords }
        let fingers = player.filter { $0.hit.playbackInput == .pad }
        XCTAssertEqual(fingers.filter { $0.kind == .on }.count, 16)
        for n in 0..<4 {
            let phrase = partner.filter { $0.kind == .on && Int($0.beat / 8) == n }
            XCTAssertEqual(phrase.count, 4, "Unexpected number of answers in phrase \(n + 1)")
            XCTAssertTrue(phrase.allSatisfy { $0.hit.flowPart == .reply && $0.beat >= Double(n * 8 + 4) })
            for (a, b) in zip(phrase, phrase.dropFirst()) {
                XCTAssertTrue(n < 2 ? b.hit.pitch < a.hit.pitch : b.hit.pitch > a.hit.pitch,
                              "Answer must invert the question in phrase \(n + 1)")
            }
        }
        studio.loop.load([keys, fingers, partner], persist: false)
        studio.loop.undo()
        XCTAssertEqual(studio.loop.count, 2)
        XCTAssertFalse(studio.loop.score.contains { $0.hit.flowPart != nil })
        studio.loop.redo()
        XCTAssertEqual(studio.loop.score.filter { $0.kind == .on && $0.hit.flowPart != nil }.count, 16)
        guard ["audio", "stills", "1"].contains(mode) else { return }
        let base = URL(fileURLWithPath: ".build/DuetLesson")
        let file = base.appendingPathExtension("instrupad")
        try PerformanceFile(studio).write(to: file)
        // Both the film and the accompanying WAV follow the same portable
        // performance after reopening it, including its per-take ID remap.
        try studio.restorePerformance(PerformanceFile.read(from: file))
        XCTAssertEqual(studio.loop.count, 3)
        XCTAssertEqual(studio.flow.response, .mirror)
        let events = studio.loop.score
        let wav = base.appendingPathExtension("wav")
        try Bounce.write(events, beats: studio.loop.beats, bpm: studio.loop.bpm,
                         parameters: studio.parameters, to: wav)
        let audio = try AVAudioFile(forReading: wav)
        XCTAssertEqual(audio.length, 20 * 48_000)
        if mode != "audio" {
            try TideMovie().render(studio, events: events, wav: wav, stills: mode == "stills")
        }
    }
}

/// Four questions, each in one bar. The score contains only what the two
/// hands do. The second bar of every pair belongs to the live Duet engine.
private enum SecondTide {
    static let chords = [0, 5, 4, 6]
    static let names = ["Solo", "Bm7", "Asus2", "Dadd9"]
    static let phrases: [[(at: Double, lane: Int, length: Double, load: Double)]] = [
        [(0.03, 5, 0.61, 0.67), (0.78, 6, 0.54, 0.65), (1.50, 7, 0.91, 0.72), (2.57, 8, 1.58, 0.76)],
        [(0.04, 7, 0.36, 0.69), (0.53, 8, 0.81, 0.66), (1.52, 9, 1.16, 0.75), (2.96, 10, 1.23, 0.74)],
        [(0.05, 9, 0.75, 0.72), (0.98, 8, 1.11, 0.75), (2.19, 6, 0.28, 0.65), (2.54, 5, 1.68, 0.76)],
        [(0.02, 8, 0.61, 0.69), (0.74, 7, 0.60, 0.72), (1.47, 6, 0.42, 0.66), (2.02, 5, 2.23, 0.77)]
    ]

    private static func touches(_ phrase: Int, at beat: Double, time: Double) -> [PadFinger] {
        guard let note = phrases[phrase].last(where: { beat >= $0.at }) else { return [] }
        let age = beat - note.at
        let left = note.length - age
        guard left > 0 else { return [] }
        let shape = sin(.pi * age / note.length)
        let pressure = (note.load + 0.023 * shape) * (0.91 + 0.09 * unit(age / 0.08))
            * (0.90 + 0.10 * unit(left / 0.17))
        let rock = unit((age - 0.31) / 0.40) * unit(left / 0.24) * sin(time * 2 * .pi * 5.15)
        let spread = 1.0 + 0.13 * shape
        return [PadFinger(
            id: 1, x: Keymap().center(note.lane) + 0.012 * rock, y: 0.51 + 0.18 * shape,
            pressure: pressure, area: 0.44 * spread, timestamp: time,
            footprint: ContactFootprint(major: 13 * spread, minor: 7, angle: 1.03 + 0.14 * shape))]
    }

    private static func chord(_ pitches: [Int], map: Keymap, layers: [Layer], phrase: Int) -> [Hit] {
        var backing = layers
        for i in backing.indices where !backing[i].route.allows(.chords) { backing[i].enabled = false }
        return pitches.enumerated().map { n, pitch in
            let y = 0.36 + 0.06 * Double(n)
            let lane = map.chordLane(for: pitch).map(map.center) ?? 0.5
            return Hit(id: 2 * (1 + 4 * phrase + n), pitch: Double(pitch),
                       velocity: 0.35 + 0.43 * 0.53 + y * 0.15, pressure: 0.43, slide: y, x: lane,
                       layers: backing, source: map, input: .chords, chordLevel: sqrt(3 / Double(pitches.count)))
        }
    }

    @MainActor static func perform(_ s: Studio) -> [BeatEvent] {
        var hand = HandEngine()
        hand.config = HandConfig(map: s.keymap, layers: s.scene.layers, settings: s.neural,
                                 pressureCurve: s.pressureCurve, blend: s.scene.blend)
        var sensor = PadExpression(enhanced: true)
        var duet = FlowEngine()
        let clock = FlowTransport(bpm: s.loop.bpm, anchor: 0)
        hand.transport = clock
        var score = duet.configure(s.flow, map: s.keymap, transport: clock, at: 0)
        var keys = [Hit]()
        var prior = [Int]()
        // At 96 BPM, 300 ticks per beat gives a 480 Hz transport and
        // exactly 120 Hz contact frames.
        let ticks = s.loop.beats * 300
        for tick in 0...ticks {
            let beat = Double(tick) / 300
            let time = beat * 60 / Double(s.loop.bpm)
            func emit(_ batch: [BeatEvent]) {
                for var event in batch {
                    event.beat = beat
                    score.append(event)
                }
            }
            if tick == ticks {
                emit(duet.stop())
                break
            }
            if tick.isMultiple(of: 4) {
                let index = Int(beat / 8)
                let position = beat - Double(index * 8)
                let number = chords[index]
                var changed = false
                if number > 0 && tick.isMultiple(of: 2400) {
                    prior = s.keymap.chord(number - 1, after: prior)
                    keys = chord(prior, map: s.keymap, layers: s.scene.layers, phrase: index)
                    emit(keys.map { BeatEvent(beat: beat, kind: .on, hit: $0) })
                    changed = true
                } else if !keys.isEmpty && position >= 7.24 {
                    emit(keys.map { BeatEvent(beat: beat, kind: .off, hit: $0) })
                    keys.removeAll()
                    changed = true
                }
                if changed { _ = hand.setKeys(keys) }
                let frame = sensor.update(touches(index, at: position, time: time))
                if let frame { emit(hand.frame(frame, at: time)) }
                if frame != nil || changed { emit(duet.listen(Array(hand.active.values) + keys, at: time)) }
            }
            emit(duet.advance(at: time, serial: &hand.serial))
        }
        return score
    }
}

@MainActor
private final class TideMovie {
    private let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private let pad = CGRect(x: 72, y: 302, width: 1034, height: 618)
    private let lead = 0x63edd6, reply = 0xffb17f, keys = 0xc1acff
    private let pearl = 0xf0f6ff, muted = 0xa3bace
    // Note spans come from the reopened score, never from the lesson text.
    private struct Mark {
        let pitch: Int
        let partner: Bool
        let start: Double
        var end: Double
    }
    private var marks = [Mark]()
    private let captions = [
        ("Play four notes, then lift", "Press 8 for Duet. Choose Orbit, Answer and Mirror."),
        ("Hold 5 under the melody", "Play F♯, A, B, D. Keep the chord down as Orbit answers."),
        ("Reverse your direction", "Hold 4. Descend from B to D and leave the next bar open."),
        ("Come home to D", "Hold 6. Rock gently on the final D, then lift your finger.")
    ]

    func render(_ studio: Studio, events: [BeatEvent], wav: URL, stills: Bool) throws {
        _ = NSApplication.shared
        var active = [Int: Int]()
        for event in events where event.hit.flowPart != nil || event.hit.playbackInput == .pad {
            let hit = event.hit
            if event.kind == .on {
                active[hit.id] = marks.count
                marks.append(Mark(pitch: Int(hit.pitch.rounded()), partner: hit.flowPart != nil,
                                  start: event.beat, end: event.beat))
            } else if event.kind == .off {
                let index = try XCTUnwrap(active.removeValue(forKey: hit.id))
                marks[index].end = event.beat
            }
        }
        XCTAssertTrue(active.isEmpty)

        // Use the same offscreen Water path as the other performance films.
        // Every frame is a simulation step, including those between captures.
        let gpu = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let renderer = CIContext(mtlDevice: gpu, options: [.cacheIntermediates: false])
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
        let water = Water(studio)
        view.delegate = water
        water.frameTime = 0
        water.clickPreviewTime = 0
        view.draw()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))

        let video = stills ? nil : try encode(wav)
        let pipe = (video?.standardInput as? Pipe)?.fileHandleForWriting
        defer {
            try? pipe?.close()
            video?.waitUntilExit()
        }
        let touches = events.filter { $0.hit.flowPart == nil }
        let samples = [119, 501, 694, 1112]
        var cursor = 0
        let duration = Double(studio.loop.beats * 60) / Double(studio.loop.bpm)
        for i in 0..<Int(duration * 60) {
            if stills && !samples.contains(where: { $0 >= i && $0 - i <= 83 }) { continue }
            try autoreleasepool {
                let time = Double(i) / 60
                let beat = time * Double(studio.loop.bpm) / 60
                while cursor < touches.count && touches[cursor].beat <= beat {
                    let event = touches[cursor]
                    let hit = event.hit
                    let key: InputID = hit.playbackInput == .pad ? .finger(hit.id) : .key(0, hit.id)
                    studio.hits[key] = event.kind == .off ? nil : hit
                    cursor += 1
                }
                water.frameTime = time
                water.clickPreviewTime = time
                let drawable = try XCTUnwrap(view.currentDrawable)
                view.draw()
                _ = try XCTUnwrap(water.offlineGPUTime)
                guard stills ? samples.contains(i) : i.isMultiple(of: 2) else { return }
                let source = try XCTUnwrap(CIImage(mtlTexture: drawable.texture, options: [.colorSpace: space]))
                let sea = try XCTUnwrap(renderer.createCGImage(source.oriented(.downMirrored), from: source.extent))
                let c = try picture(sea, beat: beat, studio: studio)
                if let pipe {
                    let raw = try XCTUnwrap(c.data)
                    try pipe.write(contentsOf: Data(bytesNoCopy: raw, count: 1920 * 1080 * 4, deallocator: .none))
                } else {
                    let image = try XCTUnwrap(c.makeImage())
                    let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                    try png.write(to: URL(fileURLWithPath: ".build/DuetLesson-\(i).png"), options: .atomic)
                }
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.001))
        }
        if let video {
            try pipe?.close()
            video.waitUntilExit()
            XCTAssertEqual(video.terminationStatus, 0)
            XCTAssertEqual(cursor, touches.count)
            XCTAssertTrue(studio.hits.isEmpty)
        }
    }

    private func encode(_ wav: URL) throws -> Process {
        let encoder = Process()
        let paths = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]
        let path = try XCTUnwrap(paths.first { FileManager.default.isExecutableFile(atPath: $0) })
        encoder.executableURL = URL(fileURLWithPath: path)
        encoder.standardInput = Pipe()
        encoder.arguments = [
            "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "1920x1080",
            "-framerate", "30", "-i", "pipe:0", "-i", wav.path, "-map", "0:v", "-map", "1:a",
            "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p",
            "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
            "-c:v", "libx264", "-preset", "fast", "-crf", "17", "-maxrate", "5600k", "-bufsize", "8000k",
            "-c:a", "aac", "-b:a", "256k", "-shortest", "-movflags", "+faststart",
            wav.deletingPathExtension().appendingPathExtension("mp4").path,
        ]
        try encoder.run()
        return encoder
    }
}

private extension TideMovie {
    func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }

    func text(_ c: CGContext, _ label: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
              _ tint: Int, anchor: CGFloat = 0, weight: NSFont.Weight = .medium,
              tracking: CGFloat = 0, serif: Bool = false, width: CGFloat = 1920) {
        var font = NSFont.systemFont(ofSize: size, weight: weight)
        if serif, let design = font.fontDescriptor.withDesign(.serif) {
            font = NSFont(descriptor: design, size: size) ?? font
        }
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: label, attributes: [.font: font, .foregroundColor: color(tint), .kern: tracking]))
        let box = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let scale = min(1, width / max(box.width, 1))
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.scaleBy(x: scale, y: scale)
        c.textPosition = CGPoint(x: -box.minX - anchor * box.width, y: -font.capHeight / 2)
        CTLineDraw(line, c)
        c.restoreGState()
    }

    func dot(_ c: CGContext, _ x: Double, _ y: Double, _ radius: Double, _ tint: Int, _ alpha: Double = 1) {
        c.setFillColor(color(tint, alpha).cgColor)
        c.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
    }

    func line(_ c: CGContext, x: Double, y: Double, dx: Double = 0, dy: Double = 0,
              weight: Double, tint: Int, alpha: Double = 1) {
        c.setStrokeColor(color(tint, alpha).cgColor)
        c.setLineWidth(weight)
        c.move(to: CGPoint(x: x, y: y))
        c.addLine(to: CGPoint(x: x + dx, y: y + dy))
        c.strokePath()
    }

    func picture(_ sea: CGImage, beat: Double, studio: Studio) throws -> CGContext {
        let c = try XCTUnwrap(CGContext(
            data: nil, width: 1920, height: 1080, bitsPerComponent: 8, bytesPerRow: 1920 * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        c.interpolationQuality = .high
        c.setLineCap(.round)
        let shades = [0x0a222e, 0x07111c, 0x12232e].map { color($0).cgColor }
        let wash = try XCTUnwrap(CGGradient(colorsSpace: space, colors: shades as CFArray, locations: nil))
        c.drawLinearGradient(wash, start: .zero, end: CGPoint(x: 1920, y: 1080), options: [])
        c.saveGState()
        c.translateBy(x: 100, y: 1000)
        c.rotate(by: -.pi / 10)
        for (i, h) in [19.0, 35, 52, 35, 19].enumerated() {
            line(c, x: Double(i - 2) * 10, y: -h / 2, dy: h, weight: 4, tint: lead)
        }
        c.restoreGState()
        text(c, "InstruPad", 146, 1000, 40, pearl, weight: .semibold, tracking: -1.4)
        text(c, "Second Tide", 960, 1000, 48, 0xffe4c8, anchor: 0.5, serif: true)
        text(c, "D MAJOR PENTATONIC     /     96 BPM", 1848, 1000, 22, muted, anchor: 1, tracking: 2.1)

        let notes = studio.surfaceNotes
        let lanes = LaneSignal.read(studio.keymap, notes)
        c.saveGState()
        c.addPath(CGPath(roundedRect: pad, cornerWidth: 31, cornerHeight: 31, transform: nil))
        c.clip()
        c.draw(sea, in: pad)
        for (i, lane) in lanes.enumerated() {
            let x = pad.minX + pad.width * studio.keymap.center(i)
            let touch = notes.contains { $0.playbackInput == .pad && studio.keymap.index($0.x) == i }
            let tint = touch ? lead : keys
            text(c, noteName(lane.labelPitch), x, pad.maxY - 47, 26, lane.on ? tint : pearl, anchor: 0.5)
            dot(c, x, pad.minY + 44, 22, lane.on ? tint : muted, lane.on ? 1 : 0.16)
            text(c, Keymap.keys[i], x, pad.minY + 44, 21, lane.on ? 0x07111c : pearl, anchor: 0.5)
        }
        c.restoreGState()
        c.addPath(PadPerimeter(cornerRadius: 31).path(in: pad).cgPath)
        c.setStrokeColor(color(0xc1dfed, 0.58).cgColor)
        c.setLineWidth(1.4)
        c.strokePath()
        plot(c, beat: beat)
        let index = Int(beat / 8)
        let held = notes.contains { $0.playbackInput == .chords }
        chordRow(c, number: held ? SecondTide.chords[index] : 0)
        let u = index == 0 ? 1 : unit((beat - 8 * Double(index)) / 0.28)
        let mix = u * u * (3 - 2 * u)
        func caption(_ n: Int, alpha: Double, offset: Double) {
            c.saveGState()
            c.setAlpha(alpha)
            text(c, "0\(n + 1)    /    DUET     •     MIRROR", 72, 226 + offset, 21, lead, tracking: 2.6)
            text(c, captions[n].0, 72, 153 + offset, 55, pearl, weight: .semibold, tracking: -1, width: 1034)
            text(c, captions[n].1, 72, 79 + offset, 32, 0xbed0df, weight: .regular, width: 1034)
            c.restoreGState()
        }
        if mix < 1 { caption(index - 1, alpha: 1 - mix, offset: 9 * mix) }
        caption(index, alpha: mix, offset: -9 * (1 - mix))
        return c
    }

    /// Each row is two bars. Future finger attacks are a quiet guide, but
    /// the answer only appears once the synth actually plays it.
    func plot(_ c: CGContext, beat: Double) {
        for part in [false, true] {
            let x = part ? 1570.0 : 1180.0
            let tint = part ? reply : lead
            let sounding = marks.last { $0.partner == part && beat >= $0.start && beat < $0.end }
            dot(c, x, 894, 7, tint)
            if sounding != nil { dot(c, x, 894, 16, tint, 0.19) }
            text(c, part ? "Orbit" : "Sunbreak", x + 23, 894, 31, tint, weight: .semibold)
            let label = sounding.map { noteName($0.pitch) } ?? "–"
            text(c, label, part ? 1848 : 1452, 894, 29, sounding != nil ? pearl : 0x506878, anchor: 1)
        }
        let origin = 1284.0
        let step = 69.0
        let index = Int(beat / 8)
        let low = min(54, marks.map(\.pitch).min() ?? 54)
        let top = max(76, marks.map(\.pitch).max() ?? 76)
        func y(_ note: Mark, _ mid: Double) -> Double {
            mid + 88 * (Double(note.pitch - low) / Double(top - low) - 0.5)
        }
        for row in 0..<4 {
            let now = row == index
            let mid = 789.0 - Double(row) * 139.0
            let first = Double(8 * row)
            c.saveGState()
            c.setAlpha(now ? 1 : (row < index ? 0.64 : 0.48))
            text(c, "0\(row + 1)", 1168, mid + 18, 30, now ? pearl : muted, tracking: 1.4)
            text(c, SecondTide.names[row], 1168, mid - 17, 22, row == 0 ? lead : keys)
            for tick in 0...8 {
                let x = origin + Double(tick) * step
                let measure = tick.isMultiple(of: 4)
                line(c, x: x, y: mid - 52, dy: 104, weight: 1.3,
                     tint: muted, alpha: measure ? 0.26 : 0.10)
            }
            let cursor = origin + (beat - first) * step
            if now {
                line(c, x: cursor, y: mid - 54, dy: 108, weight: 2, tint: pearl, alpha: 0.55)
                dot(c, cursor, mid - 54, 3.8, pearl)
            }
            var previous: Mark?
            for mark in marks where mark.start >= first && mark.start < first + 8 {
                let x = origin + (mark.start - first) * step
                let h = y(mark, mid)
                let tint = mark.partner ? reply : lead
                if mark.start > beat {
                    if !mark.partner { dot(c, x, h, 5, tint, 0.38) }
                    continue
                }
                if let last = previous, last.partner == mark.partner {
                    let px = origin + (last.start - first) * step
                    let py = y(last, mid)
                    line(c, x: px, y: py, dx: x - px, dy: h - py, weight: 1.8, tint: tint, alpha: 0.58)
                }
                previous = mark
                let tail = min(first + 8, min(beat, mark.end))
                let length = max(0, (tail - mark.start) * step - 4)
                line(c, x: x, y: h, dx: length, weight: 5, tint: tint, alpha: 0.80)
                dot(c, x, h, 6.8, tint)
                let decay = unit(1 - (beat - mark.start) * 2.5)
                if decay > 0 { dot(c, x, h, 8 + 16 * (1 - decay), tint, 0.38 * decay) }
                if beat < mark.end {
                    dot(c, x + length, h, 15, tint, 0.22)
                    dot(c, x + length, h, 5, pearl)
                }
            }
            c.restoreGState()
        }
    }

    func chordRow(_ c: CGContext, number: Int) {
        text(c, "CHORD KEYS", 1168, 226, 21, keys, tracking: 2.6)
        for n in 1...7 {
            let x = 1204.0 + 101.0 * Double(n - 1)
            let down = n == number
            let rect = CGRect(x: x - 36, y: 88, width: 72, height: 78)
            c.setFillColor(color(down ? keys : muted, down ? 1 : 0.11).cgColor)
            c.addPath(CGPath(roundedRect: rect, cornerWidth: 18, cornerHeight: 18, transform: nil))
            c.fillPath()
            text(c, "\(n)", x, rect.midY, 31, down ? 0x091527 : pearl, anchor: 0.5, weight: .semibold)
        }
    }
}
