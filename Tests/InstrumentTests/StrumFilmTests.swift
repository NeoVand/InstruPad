import AppKit
import CoreText
import XCTest

@testable import Instrument

/// PAD_STRUM_FILM=stills for contact sheets, 1 for the full scored film.
/// No display, user session, microphone, MIDI endpoint or audio device.
@MainActor final class StrumFilmTests: XCTestCase {
    func testFilm() throws {
        let mode = ProcessInfo.processInfo.environment["PAD_STRUM_FILM"]
        guard mode == "1" || mode == "stills" else { return }
        let shows: [StrumStudy] = [.foamLines, .skipStone]
        let films = shows.map { GlassHarp($0) }
        let stills = mode == "stills"
        let pipe = Pipe()
        var encoder: Process?
        if !stills {
            for film in films { try film.bounce() }
            encoder = try self.encoder(pipe, films)
        }
        defer {
            pipe.fileHandleForWriting.closeFile()
            encoder?.waitUntilExit()
            if let encoder { XCTAssertEqual(encoder.terminationStatus, 0) }
        }
        let context = try XCTUnwrap(GlassHarp.surface())
        let background = try GlassHarp.background()
        let bytes = try XCTUnwrap(context.data)
        for (chapter, film) in films.enumerated() {
            let count = Int((film.duration * 30).rounded())
            let preview = chapter == 0 ? [12, 41, 115, 210, 279] : [14, 66, 151, 202]
            for frame in 0..<count where !stills || preview.contains(frame) {
                try autoreleasepool {
                    context.draw(background, in: GlassHarp.canvas)
                    film.draw(context, time: Double(frame) / 30)
                    if stills {
                        let image = try XCTUnwrap(context.makeImage())
                        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                        try png.write(to: URL(fileURLWithPath: ".build/strum-\(chapter)-\(frame).png"))
                    } else {
                        let data = Data(bytesNoCopy: bytes, count: 1920 * 1080 * 4, deallocator: .none)
                        try pipe.fileHandleForWriting.write(contentsOf: data)
                    }
                }
            }
        }
    }

    private func encoder(_ pipe: Pipe, _ films: [GlassHarp]) throws -> Process {
        let encoder = Process()
        let path = try XCTUnwrap(["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        })
        encoder.executableURL = URL(fileURLWithPath: path)
        encoder.standardInput = pipe
        let edit = films.enumerated().map { i, film in
            "[\(i + 1):a]afade=t=in:d=0.008,afade=t=out:st=\(film.duration - 0.16):d=0.16[s\(i)]"
        }.joined(separator: ";")
        encoder.arguments = [
            "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "1920x1080",
            "-framerate", "30", "-i", "pipe:0", "-i", films[0].wav.path, "-i", films[1].wav.path,
            "-filter_complex", edit + ";[s0][s1]concat=n=2:v=0:a=1,volume=5dB[out]", "-map", "0:v", "-map", "[out]",
            "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p",
            "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
            "-c:v", "libx264", "-threads", "4", "-preset", "fast", "-crf", "16",
            "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", ".build/Strum.mp4"
        ]
        try encoder.run()
        return encoder
    }
}

@MainActor private final class GlassHarp {
    static let canvas = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private let pearl = 0xf4f7fa, mist = 0xaabecd, gold = 0xffc78c, mint = 0x72eed6, lilac = 0xb9a2ff
    private let ground = 300.0, height = 564.0
    private let study: StrumStudy
    private let events: [BeatEvent]
    private struct Strike {
        let time: Double
        let note: Int
        let y: Double
        let strength: Double
        let direction: Double
        var release = Double.infinity
        var ring = 0.42
    }
    private var strikes = [Strike]()
    private var clicks = [(time: Double, finger: PadFinger)]()
    var duration: Double { Double(study.beats * 60) / Double(study.bpm) }
    var wav: URL { URL(fileURLWithPath: ".build/Strum-\(study.fileName).wav") }

    init(_ study: StrumStudy) {
        self.study = study
        events = study.score()
        for event in events where event.hit.playbackInput == .pad && event.hit.flowPart == nil {
            let hit = event.hit
            let pitch = Int(hit.pitch.rounded())
            guard event.kind != .move || hit.strikes != nil || event.repeatAttack else { continue }
            let time = event.beat * 60 / Double(study.bpm)
            if let i = strikes.indices.last, strikes[i].release.isInfinite {
                strikes[i].release = time
                // The new hit carries the previous string's damper.
                if let ring = hit.ring { strikes[i].ring = Double(ring) }
            }
            if event.kind == .off { continue }
            let finger = study.contact(at: event.beat).first
            let direction = pitch < (strikes.last?.note ?? pitch) ? -1.0 : 1.0
            strikes.append(Strike(time: time, note: pitch, y: finger?.y ?? hit.slide,
                                  strength: sqrt(unit(hit.velocity)) * Double(hit.stringGain ?? 1),
                                  direction: direction))
        }
        var stage = 0
        for i in 0..<Int(duration * 120) {
            let time = Double(i) / 120
            let finger = study.contact(at: time * Double(study.bpm) / 60).first
            if let finger, finger.pressureStage > stage { clicks.append((time, finger)) }
            stage = finger?.pressureStage ?? 0
        }
    }

    func bounce() throws {
        var mix = study.scene.parameters(bpm: study.bpm, volume: study.volume)
        mix.chords = Float(study.chordMix)
        try Bounce.write(events, beats: study.beats, bpm: study.bpm, parameters: mix, to: wav)
    }

    static func surface() -> CGContext? {
        CGContext(data: nil, width: 1920, height: 1080, bitsPerComponent: 8, bytesPerRow: 7680,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// A translucent blue-green soundboard. Light from two sides follows
    /// the folds in the surface, with the middle left clear for the strings.
    static func background() throws -> CGImage {
        let c = try XCTUnwrap(surface())
        let pixels = try XCTUnwrap(c.data).assumingMemoryBound(to: UInt8.self)
        for row in 0..<1080 {
            let y = (Double(row) - 500) / 460
            for col in 0..<1920 {
                let x = (Double(col) - 960) / 950
                let a = 5 * x + 1.9 * sin(y * 4 + 0.9 * x)
                let b = 6 * y + 1.8 * cos(x * 6 - 1.3 * y)
                let d = sin(a) + 0.68 * cos(b + 1.4 * sin(a * 1.8)) + 0.27 * cos(3 * a + 2 * b)
                let silk = 1 / (1 + 140 * d * d) + 0.18 * cos(21 * d)
                let sea = exp(-2.8 * pow(x + 0.86, 2) - 3 * pow(y + 0.33, 2))
                let sky = exp(-3 * pow(x - 0.88, 2) - 5 * pow(y - 0.08, 2))
                let light = 0.56 + 0.44 * cos(2.7 * y) + 0.35 * silk
                let grain = Double((col &* 49297 ^ row &* 70919) % 5) - 2
                let offset = (1920 * row + col) * 4
                pixels[offset] = UInt8(6 + (5 + 24 * sky) * light + grain)
                pixels[offset+1] = UInt8(15 + (10 + 39 * sea + 5 * sky) * light + grain)
                pixels[offset+2] = UInt8(27 + (11 + 35 * sea + 40 * sky) * light + grain)
                pixels[offset+3] = 255
            }
        }
        return try XCTUnwrap(c.makeImage())
    }

    private func color(_ rgb: Int, _ alpha: Double = 1) -> NSColor {
        NSColor(srgbRed: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                blue: Double(rgb & 255) / 255, alpha: unit(alpha))
    }

    private func label(_ c: CGContext, _ title: String, x: Double, y: Double, size: Double, tint: Int,
                       anchor: Double = 0, weight: NSFont.Weight = .medium, tracking: Double = 0,
                       serif: Bool = false, width: Double = 1920) {
        var font = NSFont.systemFont(ofSize: size, weight: weight)
        if serif, let design = font.fontDescriptor.withDesign(.serif) {
            font = NSFont(descriptor: design, size: size) ?? font
        }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: title, attributes: [
            .font: font, .foregroundColor: color(tint), .kern: tracking
        ]))
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let scale = min(1, width / max(1, bounds.width))
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.scaleBy(x: scale, y: scale)
        c.textPosition = CGPoint(x: -bounds.minX - anchor * bounds.width, y: -font.capHeight / 2)
        CTLineDraw(line, c)
        c.restoreGState()
    }

    private func glow(_ c: CGContext, _ p: CGPoint, width: Double, height: Double, tint: Int, alpha: Double) {
        guard alpha > 0.001 else { return }
        let stops = [1.0, 0.55, 0.12, 0.0].map { color(tint, alpha * $0).cgColor }
        guard let gradient = CGGradient(colorsSpace: Self.space, colors: stops as CFArray, locations: nil) else { return }
        c.saveGState()
        c.setBlendMode(.plusLighter)
        c.translateBy(x: p.x, y: p.y)
        c.scaleBy(x: width, y: height)
        c.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
        c.restoreGState()
    }

    private func stroke(_ c: CGContext, _ path: CGPath, width: Double, tint: Int, alpha: Double = 1) {
        c.setStrokeColor(color(tint, alpha).cgColor)
        c.setLineWidth(width)
        c.addPath(path)
        c.strokePath()
    }

    private func dot(_ c: CGContext, _ p: CGPoint, _ r: Double, _ tint: Int, _ opacity: Double = 1) {
        c.setFillColor(color(tint, opacity).cgColor)
        c.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
    }

    private func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: 80 + 1760 * x, y: ground + height * y)
    }

    func draw(_ c: CGContext, time: Double) {
        let beat = time * Double(study.bpm) / 60
        let finger = study.contact(at: beat).first
        var chord = [Int: Int](), voice: Hit?
        for event in events where event.beat <= beat && event.hit.flowPart == nil {
            if event.hit.playbackInput == .chords {
                chord[event.hit.id] = event.kind == .off ? nil : Int(event.hit.pitch.rounded()) % 12
            } else if event.hit.playbackInput == .pad { voice = event.kind == .off ? nil : event.hit }
        }
        let tones = Set(chord.values)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        let active = voice.map { Int($0.pitch.rounded()) }
        // A deep pull crosses in front of neighboring strings.
        let order = (0..<study.map.count).sorted { study.map.pitch($0) != active && study.map.pitch($1) == active }
        for i in order {
            let note = study.map.pitch(i)
            let strike = strikes.last { $0.note == note && $0.time <= time }
            string(c, i, strike: strike, time: time, held: tones.contains(note % 12),
                   open: tones.isEmpty, finger: note == active ? finger : nil)
        }
        brush(c, time: time, finger: finger, voice: voice)
        titles(c, beat: beat, chord: !tones.isEmpty, finger: finger)
    }
}

private extension GlassHarp {
    /// Slow the four lowest modes of each plucked string to visible rates.
    /// Both ends remain fixed. Pluck height controls the harmonic weights.
    private func string(_ c: CGContext, _ lane: Int, strike: Strike?, time: Double,
                held: Bool, open: Bool, finger: PadFinger?) {
        let note = study.map.pitch(lane)
        let x = point(study.map.center(lane), 0).x
        let color = held ? gold : mint
        let age = time - (strike?.time ?? -10)
        let tail = max(0, time - (strike?.release ?? time))
        let damp = exp(-tail / (0.042 + 0.73 * (strike?.ring ?? 0)))
        let strength = (strike?.strength ?? 0) * exp(-1.2 * age) * damp
        let light = unit(strength + 0.83 * (finger?.pressure ?? 0))
        let y = min(0.9, max(0.1, finger?.y ?? strike?.y ?? 0.5))
        let pull = finger.map { point($0.x, 0).x - x } ?? 0
        let phase = age * 2 * Double.pi * (2.3 + Double(lane) * 0.19)
        let amplitude = 56 * strength * (strike?.direction ?? 1)
        let intensity = (held ? 0.66 : (open ? 0.50 : 0.29)) + 0.51 * light

        let center = CGPoint(x: x + pull, y: ground + y * height)
        glow(c, center, width: 125, height: 399, tint: color, alpha: 0.24 * light)
        let passes = strength > 0.025 ? 9 : 1
        for pass in 0..<passes {
            let p = phase - 0.14 * Double(pass)
            var modes = SIMD4<Double>.zero
            for n in 1...4 {
                let f = Double(n)
                let harmonic = 2 * sin(f * .pi * y) / (Double.pi * Double.pi * y * (1 - y) * f * f)
                modes[n-1] = amplitude * harmonic * cos(p * f) * exp(-0.8 * (f - 1) * age)
            }
            let path = CGMutablePath()
            path.move(to: CGPoint(x: x, y: ground))
            for step in 1...80 {
                let u = Double(step) / 80
                let heldShape = min(u / y, (1 - u) / (1 - y))
                let w = u * .pi
                let basis = SIMD4(sin(w), sin(2*w), sin(3*w), sin(4*w))
                let dx = (modes * basis).sum() + heldShape * pull
                path.addLine(to: CGPoint(x: x + dx, y: ground + u * height))
            }
            if pass == 0 {
                stroke(c, path, width: 14, tint: color, alpha: 0.065 * intensity)
                stroke(c, path, width: 6, tint: color, alpha: 0.18 * intensity)
                stroke(c, path, width: 2.5, tint: color, alpha: intensity)
                stroke(c, path, width: 1, tint: pearl, alpha: 0.7 * intensity)
            } else {
                stroke(c, path, width: 1.2, tint: color, alpha: strength * (0.9 - 0.10 * Double(pass)))
            }
        }
        for end in [ground, ground + height] {
            let p = CGPoint(x: x, y: end)
            glow(c, p, width: 36, height: 36, tint: color, alpha: intensity * 0.30)
            dot(c, p, 7.5, color, intensity * 0.27)
            dot(c, p, 4.1, color, intensity)
            dot(c, p, 1.9, pearl, intensity)
        }
        if light > 0.05 {
            glow(c, CGPoint(x: x, y: ground - 55), width: 83, height: 55, tint: color, alpha: light * 0.30)
        }
        label(c, noteName(note), x: x, y: ground - 55, size: 32,
              tint: light > 0.28 ? pearl : (held ? gold : mist), anchor: 0.5, weight: held ? .semibold : .medium)
    }

    func titles(_ c: CGContext, beat: Double, chord: Bool, finger: PadFinger?) {
        c.setLineCap(.round)
        for (i, h) in [9.0, 17, 25, 17, 9].enumerated() {
            let x = 95 + Double(i) * 11
            let path = CGMutablePath()
            path.move(to: CGPoint(x: x - h/3, y: 982 - h))
            path.addLine(to: CGPoint(x: x + h/3, y: 982 + h))
            stroke(c, path, width: 5, tint: mint)
        }
        label(c, "InstruPad", x: 160, y: 982, size: 40, tint: pearl, weight: .semibold, tracking: -1.4)
        label(c, "STRUM", x: 378, y: 982, size: 23, tint: mint, tracking: 3)
        label(c, study.title, x: 960, y: 1001, size: 53, tint: pearl, anchor: 0.5, serif: true)
        label(c, study.scene.name.uppercased(), x: 960, y: 940, size: 20, tint: gold, anchor: 0.5, tracking: 3)
        label(c, "D MAJOR PENTATONIC    /    \(study.bpm) BPM", x: 1834, y: 982, size: 22,
              tint: mist, anchor: 1, tracking: 1.6)

        let bar = min(3, Int(beat/4))
        let key = study.progression[bar]
        let name = ["D", "E7sus4", "F♯m7", "Asus2", "Bm7", "Dadd9", "E7sus2"][key-1]
        let tips = [
            ("Brush the strings", "Choose Strum in Sound. Hold 1 and sweep to the right."),
            ("Listen for the gold notes", "Hold 5. Chord tones ring longer as your finger passes."),
            ("Bend a single string", "Wait for the second click, then pull right from A to B."),
            ("Let the last note bloom", "Ease back across the strings. Rest on one note."),
            ("Sharpen the attack", "Sweep faster. Leave a little space between strokes."),
            ("Reverse the stroke", "Change direction and listen for the new chord tones.")
        ]
        let tip = tips[study == .foamLines ? bar : 4 + bar/2]
        label(c, tip.0, x: 85, y: 137, size: 47, tint: pearl, weight: .semibold, tracking: -1, width: 1050)
        label(c, tip.1, x: 85, y: 73, size: 30, tint: mist, weight: .regular, width: 1050)
        label(c, "CHORD KEY", x: 1195, y: 143, size: 21, tint: mist, tracking: 2.5)
        c.setFillColor(color(gold, chord ? 1 : 0.28).cgColor)
        c.addPath(CGPath(roundedRect: CGRect(x: 1195, y: 41, width: 66, height: 66),
                         cornerWidth: 14, cornerHeight: 14, transform: nil))
        c.fillPath()
        label(c, String(key), x: 1228, y: 74, size: 34, tint: 0x081929, anchor: 0.5, weight: .semibold)
        label(c, name, x: 1285, y: 74, size: 40, tint: pearl)
        let stage = finger?.pressureStage ?? 0
        let tint = stage == 0 ? mint : (stage == 1 ? gold : lilac)
        let pressure = finger?.pressure ?? 0
        label(c, "PRESSURE", x: 1525, y: 143, size: 21, tint: mist, tracking: 2.5)
        label(c, stage == 0 ? "\(Int((pressure*100).rounded()))%" : (stage == 1 ? "BODY" : "AIR"),
              x: 1834, y: 143, size: 22, tint: tint, anchor: 1, tracking: 1)
        for i in 0..<31 {
            let x = 1529 + Double(i) * 10
            let h = 6 + Double(i) * 0.65
            let path = CGMutablePath()
            path.move(to: CGPoint(x: x, y: 74 - h))
            path.addLine(to: CGPoint(x: x, y: 74 + h))
            stroke(c, path, width: 6, tint: tint, alpha: Double(i) < pressure * 31 ? 1 : 0.15)
        }
    }

    /// A short trail is sampled from the actual finger path. Lifting
    /// breaks the ribbon, even on jumps that fall between video frames.
    func brush(_ c: CGContext, time: Double, finger: PadFinger?, voice: Hit?) {
        var points = [CGPoint]()
        for i in 0...88 {
            let t = time - Double(i) / 240
            guard let f = study.contact(at: t * Double(study.bpm) / 60).first else { break }
            points.append(point(f.x, f.y))
        }
        let stage = finger?.pressureStage ?? 0
        let tint = stage == 2 ? lilac : (stage == 1 ? gold : mint)
        if let last = points.last, let first = points.first {
            let spread = unit(abs(first.x - last.x) / 240)
            for i in -10...10 where spread > 0.04 {
                let s = Double(i) * 0.1
                let path = CGMutablePath()
                path.move(to: first)
                for (j, p) in points.enumerated() {
                    let f = Double(j) / Double(points.count)
                    let size = spread * sin(.pi * f)
                    let offset = size * (29 * s + 16 * sin(7 * f + 3 * s))
                    path.addLine(to: CGPoint(x: p.x, y: p.y + offset))
                }
                stroke(c, path, width: 2.3 - abs(s), tint: i < -3 ? lilac : (i > 4 ? gold : tint),
                       alpha: (0.72 - 0.43 * abs(s)) * spread)
            }
        }
        for click in clicks where (0..<0.70).contains(time - click.time) {
            let t = (time - click.time) / 0.70
            let p = point(click.finger.x, click.finger.y)
            let r = 33 + 149 * (1 - pow(1 - t, 2))
            let ring = CGPath(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2*r, height: 2*r), transform: nil)
            stroke(c, ring, width: 4 - 3*t, tint: click.finger.pressureStage == 1 ? gold : lilac,
                   alpha: pow(1 - t, 2))
        }
        guard let finger else { return }
        let p = point(finger.x, finger.y)
        let r = 21 + 22 * finger.pressure + 5 * Double(stage)
        glow(c, p, width: 287, height: 205, tint: tint, alpha: 0.35)
        glow(c, p, width: 90, height: 90, tint: tint, alpha: 0.81)
        dot(c, p, r + 2.4, tint)
        dot(c, p, r, 0x071829, 0.95)
        glow(c, CGPoint(x: p.x - 8, y: p.y - r * 0.72), width: r, height: r * 0.46, tint: tint, alpha: 0.44)
        glow(c, CGPoint(x: p.x - 12, y: p.y + r * 0.69), width: 23, height: 10, tint: pearl, alpha: 0.42)
        if let voice {
            label(c, noteName(Int(voice.soundingPitch.rounded())), x: p.x, y: p.y, size: 25,
                  tint: pearl, anchor: 0.5, weight: .semibold)
        }
    }
}
