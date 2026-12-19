import SwiftUI
import XCTest

@testable import Instrument

/// PAD_PAD_FILM=still for frames, 1 for a silent picture master. Mux with
/// the Backshore Mix and Backing WAVs in that order, exactly 512000 samples
/// per pass at 48 kHz. The guide, score and glass use the same saved gestures.
@MainActor final class PadGuideFilm: XCTestCase {
    func testLesson() throws {
        let mode = ProcessInfo.processInfo.environment["PAD_PAD_FILM"]
        guard mode == "still" || mode == "1" else { return }
        _ = NSApplication.shared
        let song = Song.backshore
        let original = try song.read(in: URL(fileURLWithPath: ".build"))
        let backing = try original.forPractice(volume: original.master, curve: original.pressure, muteLead: song.lead)
        let melody = try XCTUnwrap(backing.instruments.firstIndex { $0.mix.muted })
        let line = PracticeLine(events: backing.takes[melody], beats: 16)
        XCTAssertFalse(line.isEmpty)
        XCTAssertEqual(original.bpm, 90)
        XCTAssertEqual(original.bars, 4)
        let replies = original.takes.joined().filter { $0.hit.flowPart == .reply && $0.kind == .on }
        let glass = try sea()
        let pipe = Pipe()
        let encoder = mode == "1" ? try encode(pipe) : nil
        defer {
            pipe.fileHandleForWriting.closeFile()
            encoder?.waitUntilExit()
            if let encoder { XCTAssertEqual(encoder.terminationStatus, 0) }
        }
        let surface = try XCTUnwrap(buffer(1920, 1080))
        let bytes = try XCTUnwrap(surface.data)
        let examples = [5, 52, 164, 309, 325, 487, 603]
        for frame in 0..<640 where encoder != nil || examples.contains(frame) {
            try autoreleasepool {
                let beat = Double(frame % 320) / 20
                let cues = line.cues(at: beat, map: original.map, split: false)
                let finger = backing.takes[melody].last { $0.beat <= beat }
                let answer = replies.last { $0.beat <= beat }
                let view = Page(song: frame < 320 ? original : backing, frame: frame, beat: beat, cues: cues,
                                touch: frame < 320 && finger?.kind != .off ? finger?.hit : nil,
                                answer: answer, glass: glass)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                let image = try XCTUnwrap(renderer.cgImage)
                guard image.width == 1920, image.height == 1080 else { throw CocoaError(.fileWriteUnknown) }
                if encoder == nil {
                    let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                    try png.write(to: URL(fileURLWithPath: ".build/pad-guide-\(frame).png"))
                } else {
                    surface.draw(image, in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
                    try pipe.fileHandleForWriting.write(contentsOf:
                        Data(bytesNoCopy: bytes, count: 7680 * 1080, deallocator: .none))
                }
            }
        }
    }

    private struct Page: View {
        let song: PerformanceFile
        let frame: Int
        let beat: Double
        let cues: [PracticeCue]
        let touch: Hit?
        let answer: BeatEvent?
        let glass: CGImage

        private var lesson: (String, String) {
            switch frame {
            case 0..<160: ("Watch the mint drops", "Tap as each drop meets its line. The glowing note shows where the finger lands.")
            case 160..<240: ("Listen for the reply", "Three notes in the first two beats. Lift and let Tines play the next two.")
            case 240..<320: ("Get ready on K", "The melody drops out next. Start on K, then play L and the semicolon key.")
            case 320..<480: ("Your turn", "Follow the drops on the pad or play the lit Mac keys. Leave space for the reply.")
            case 480..<560: ("Reach for the last key", "Play L, semicolon and apostrophe. Hold the high D until its light fades.")
            default: ("Try it in InstruPad", "Press ? and choose Songs → Backshore → Backing. Open a copy, then press Return and P.")
            }
        }

        var body: some View {
            VStack(spacing: 0) {
                ZStack {
                    HStack(spacing: 9) {
                        Image(systemName: "waveform").foregroundStyle(Color.moss)
                        Text("InstruPad").fontWeight(.semibold)
                        Text("/   Pad guide").foregroundStyle(Color.muted)
                        Spacer()
                        Text("A major    /    90 BPM").foregroundStyle(Color.muted)
                    }.font(.system(size: 17, design: .rounded))
                    Text("Backshore").font(.system(size: 31, weight: .medium, design: .serif))
                }.frame(width: 880, height: 40)
                Spacer().frame(height: 16)
                pad.frame(width: 880, height: 286)
                Spacer().frame(height: 18)
                HStack(spacing: 30) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Etch(frame < 320 ? "01    Listen" : "02    Play along", 12, 1.7)
                                .foregroundStyle(Color.moss)
                            Spacer()
                            ForEach(0..<4) { i in
                                Circle().fill(Int(beat) % 4 == i ? Color.apricot : Color.muted.opacity(0.32))
                                    .frame(width: 6, height: 6)
                            }
                        }
                        Text(lesson.0).font(.system(size: 27, weight: .semibold, design: .rounded))
                        Text(lesson.1).font(.system(size: 16, design: .rounded)).lineSpacing(3)
                            .foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }.frame(width: 420)
                    VStack(spacing: 5) {
                        HStack(spacing: 0) {
                            ForEach(0..<4) { bar in
                                Text(["Dmaj7", "C♯m7", "Bm7", "Amaj7"][bar])
                                    .foregroundStyle(Int(beat / 4) == bar ? Color.apricot : Color.muted)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }.font(.system(size: 13, weight: .semibold, design: .rounded)).padding(.horizontal, 10)
                        SongRoll(performance: song, progress: beat / 16)
                            .frame(height: 137).frame(height: 106, alignment: .top).clipped()
                    }.frame(width: 430)
                }.frame(height: 126)
            }.frame(width: 960, height: 540)
                .foregroundStyle(Color.pearl)
                .background(LinearGradient(colors: [Color(hex: 0x163140), .coast, Color(hex: 0x08131f)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing))
        }

        private var pad: some View {
            ZStack {
                Image(decorative: glass, scale: 2)
                ripples
                HStack(spacing: 0) {
                    ForEach(Keymap.keys.indices, id: \.self) { lane in
                        let on = cues.contains { $0.lane == lane && $0.until == 0 }
                        VStack(spacing: 0) {
                            Text(song.map.noteName(song.map.pitch(lane)))
                                .font(.system(size: 17, weight: .medium, design: .rounded))
                                .foregroundStyle(on ? Color.moss : Color.pearl)
                            Spacer()
                            KeyMark(Keymap.keys[lane], active: on, size: 15, note: true)
                        }.frame(maxWidth: .infinity).padding(.vertical, 15)
                    }
                }
                PracticeLights(cues: cues, split: false, count: song.map.count)
                if let touch {
                    let side = 36 + 19 * touch.pressure
                    Text(song.map.noteName(Int(touch.pitch.rounded())))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .frame(width: side, height: side)
                        .background(LinearGradient(colors: [Color(hex: 0x36636b), .ink, Color(hex: 0x1d575c)],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                        .overlay(Circle().stroke(Color.moss, lineWidth: 1.4))
                        .shadow(color: .moss.opacity(0.72), radius: 14)
                        .position(x: touch.x * 880, y: 286 * (1 - touch.slide))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 19))
            .overlay(PadPerimeter(cornerRadius: 19).stroke(Color.skyBlue.opacity(0.44),
                                                            style: StrokeStyle(lineWidth: 1, lineCap: .round)))
        }

        private var ripples: some View {
            Canvas { ctx, size in
                let columns = Double(song.map.count)
                for i in 1..<song.map.count {
                    let x = size.width * Double(i) / columns
                    ctx.fill(Path(CGRect(x: x, y: 0, width: 0.8, height: size.height)),
                             with: .color(.skyBlue.opacity(0.18)))
                }
                // The partner plays above the pad's register. Let its attacks
                // excite the water instead of lighting a false lane.
                let energy = answer.map { exp(-3.6 * (beat - $0.beat)) } ?? 0
                let t = Double(frame) / 30
                for i in 0..<14 {
                    let a = Double(i) / 13
                    var path = Path()
                    for step in 0...160 {
                        let u = Double(step) / 160
                        let phase = 12 * u + 1.8 * a - t
                        let swell = (13 + 16 * energy) * sin(phase + 1.1 * cos(phase * 0.6 + t * 0.3))
                        let spread = (7 + 22 * a) * cos(8 * u - 0.7 * t + a)
                        let p = CGPoint(x: u * size.width, y: 151 + swell + spread)
                        if step == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                    ctx.stroke(path, with: .color((i < 7 ? Color.iris : Color.moss).opacity(0.08 + 0.20 * energy)),
                               lineWidth: 0.8)
                }
            }
        }
    }

    private func buffer(_ w: Int, _ h: Int) -> CGContext? {
        CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private func sea() throws -> CGImage {
        let ctx = try XCTUnwrap(buffer(1760, 572))
        let bytes = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
        for row in 0..<572 {
            let y = Double(row) / 572
            for col in 0..<1760 {
                let x = Double(col) / 1760
                let a = 21 * x + 1.6 * sin(6 * y + 5 * x)
                let b = 8 * y + 1.8 * cos(18 * x - 1.7 * y)
                let d = sin(a) + 0.79 * cos(b + 1.1 * sin(1.7 * a)) + 0.27 * cos(3 * a + 2 * b)
                let light = pow(sin(.pi * y), 2) * (0.42 + 1 / (1 + 160 * d * d) + 0.16 * cos(15 * d))
                let offset = (row * 1760 + col) * 4
                bytes[offset] = UInt8(5 + (19 - 15 * x) * light)
                bytes[offset+1] = UInt8(15 + (19 + 26 * x) * light)
                bytes[offset+2] = UInt8(28 + 42 * light)
                bytes[offset+3] = 255
            }
        }
        return try XCTUnwrap(ctx.makeImage())
    }

    private func encode(_ pipe: Pipe) throws -> Process {
        let encoder = Process()
        let ffmpeg = try XCTUnwrap(["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        })
        encoder.executableURL = URL(fileURLWithPath: ffmpeg)
        encoder.standardInput = pipe
        encoder.arguments = [
            "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "1920x1080",
            "-framerate", "30", "-i", "pipe:0", "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p",
            "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
            "-c:v", "libx264", "-threads", "4", "-preset", "fast", "-crf", "16",
            "-movflags", "+faststart", ".build/PadGuide-Picture.mp4"
        ]
        try encoder.run()
        return encoder
    }
}
