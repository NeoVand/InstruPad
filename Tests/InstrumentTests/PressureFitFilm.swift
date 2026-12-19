import SwiftUI
import XCTest

@testable import Instrument

/// PAD_FIT_FILM=1 swift test --filter PressureFitAudioTests
/// The real calibration view sits between a caption and the performance
/// score. Each pass uses the same contact stream at the same output gain.
@MainActor enum PressureFitFilm {
    static func render(original: [BeatEvent], fitted: [BeatEvent], curve: PressureCurve, stills: Bool) throws {
        let s = Studio(preferences: try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString)))
        s.loop.onSave = {}
        s.capturing = true
        s.pressureCurve = .gentle
        defer { s.hits.removeAll(); s.capturing = false }
        let pipe = Pipe()
        let film = stills ? nil : try start(pipe)
        defer {
            pipe.fileHandleForWriting.closeFile()
            film?.waitUntilExit()
            if let film { XCTAssertEqual(film.terminationStatus, 0) }
        }
        let buffer = try XCTUnwrap(CGContext(data: nil, width: 1600, height: 900, bitsPerComponent: 8,
            bytesPerRow: 6400, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let bytes = try XCTUnwrap(buffer.data)
        for (pass, score) in [original, fitted].enumerated() {
            var measurement = PressureMeasurement()
            var gesture = PressureFit(shared: false)
            let audition = PressureFit(phase: .comparing, message: "Play a few notes and compare.",
                                       proposed: curve, hearingFit: pass == 1, shared: false)
            let notes = ribbons(score)
            var index = 0
            s.hits.removeAll()
            for frame in 0..<300 {
                if stills && ![24, 181].contains(frame) { continue }
                let beat = 16 * Double(frame) / 300
                while index < score.count && score[index].beat <= beat {
                    let event = score[index]
                    index += 1
                    // The first note is exactly the gesture that fitted the
                    // second pass. Show it going through the live estimator.
                    if pass == 0 && gesture.phase != .comparing, let touch = event.hit.touch {
                        let reading: PressureReading = event.kind == .off ? .lift : .one(event.hit.id, touch.input)
                        measurement.consume(.init(at: Double(index - 1) / 120, reading: reading), fit: &gesture)
                        if gesture.phase == .comparing { XCTAssertEqual(gesture.proposed, curve) }
                    }
                    s.hits[.finger(event.hit.id)] = event.kind == .off ? nil : event.hit
                }
                s.pressureFit = pass == 0 && gesture.phase != .comparing ? gesture : audition
                s.lights.sample(s, at: Double(pass * 300 + frame) / 30)
                try autoreleasepool {
                    let panel = Chapter(s: s, notes: notes, beat: beat, pass: pass)
                        .environment(\.colorScheme, .dark).consoleBank(.neural)
                    let renderer = ImageRenderer(content: panel)
                    renderer.scale = 2
                    let image = try XCTUnwrap(renderer.cgImage)
                    guard image.width == 1600, image.height == 900 else {
                        throw CocoaError(.fileWriteUnknown)
                    }
                    if stills {
                        let data = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                        try data.write(to: URL(fileURLWithPath: ".build/panel-swell-\(pass)-\(frame).png"))
                    } else {
                        buffer.draw(image, in: CGRect(x: 0, y: 0, width: 1600, height: 900))
                        try pipe.fileHandleForWriting.write(contentsOf:
                            Data(bytesNoCopy: bytes, count: 6400 * 900, deallocator: .none))
                    }
                }
            }
            if pass == 0 { XCTAssertEqual(gesture.proposed, curve) }
        }
    }

    private static func start(_ pipe: Pipe) throws -> Process {
        let encoder = Process()
        let path = try XCTUnwrap(["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        })
        encoder.executableURL = URL(fileURLWithPath: path)
        encoder.standardInput = pipe
        encoder.arguments = [
            "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "1600x900",
            "-framerate", "30", "-i", "pipe:0", "-i", ".build/Fit-Original.wav", "-i", ".build/Fit-Personal.wav",
            "-filter_complex", "[1:a]afade=t=in:d=0.012,afade=t=out:st=9.88:d=0.12[a];" +
                "[2:a]afade=t=in:d=0.012,afade=t=out:st=9.88:d=0.12[b];[a][b]concat=n=2:v=0:a=1[out]",
            "-map", "0:v", "-map", "[out]", "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p",
            "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
            "-c:v", "libx264", "-preset", "fast", "-crf", "17", "-c:a", "aac", "-b:a", "224k",
            "-movflags", "+faststart", ".build/SilkPressure.mp4",
        ]
        try encoder.run()
        return encoder
    }

    private struct Ribbon {
        var pitch: Double
        var points = [CGPoint]()
    }

    private static func ribbons(_ events: [BeatEvent]) -> [Ribbon] {
        var notes = [Ribbon](), voices = [Int: Int]()
        for event in events {
            let id = event.hit.id
            if event.kind == .on {
                voices[id] = notes.count
                notes.append(Ribbon(pitch: event.hit.pitch))
            }
            if let i = voices[id] {
                let gain = event.kind == .off ? 0 : (event.hit.touch?.level ?? 0)
                notes[i].points.append(CGPoint(x: event.beat, y: 0.6 + 4.3 * sqrt(gain)))
            }
        }
        return notes
    }

    private struct Chapter: View {
        let s: Studio
        let notes: [Ribbon]
        let beat: Double
        let pass: Int
        private var tint: Color { pass == 0 ? .apricot : .moss }
        private var cue: (String, String) {
            switch (pass, beat < 8) {
            case (0, true): return ("Fit your touch with ⌥C", "Start lightly. Press slowly to a comfortable peak, hold briefly, then lift.")
            case (0, false): return ("Listen to the original curve", "Press ← for Original. Listen for the quiet notes under the melody.")
            case (_, true): return ("Play the same phrase on Fitted", "Press → for Fitted. The same fingers now bring out more of the lower part.")
            case (_, false): return ("Choose the response you like", "Fine-tune with [ and ]. Press ⌥C to keep the fit or C to stay with Original.")
            }
        }

        var body: some View {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "waveform").foregroundStyle(Color.moss)
                    Text("InstruPad").fontWeight(.semibold)
                    Text(" /  Silk     D major").foregroundStyle(Color.muted)
                    Spacer()
                    Etch(pass == 0 ? "01    Original" : "02    Fitted", 12, 1.2).foregroundStyle(tint)
                }.font(.system(size: 15, design: .rounded)).padding(.top, 20)
                VStack(alignment: .leading, spacing: 5) {
                    Text(cue.0).font(.system(size: 27, weight: .semibold, design: .rounded))
                    Text(cue.1).font(.system(size: 16)).foregroundStyle(Color.muted)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 20)
                Spacer()
                PressureFitView(s: s).frame(width: 740, height: 179)
                    .background(Color.black.opacity(0.20), in: RoundedRectangle(cornerRadius: 20))
                Spacer()
                score.frame(height: 90).padding(.bottom, 20)
            }
            .padding(.horizontal, 30).frame(width: 800, height: 450)
            .foregroundStyle(Color.pearl)
            .background(LinearGradient(colors: [Color(hex: 0x142734), Color.coast, .ink],
                                        startPoint: .topLeading, endPoint: .bottomTrailing))
        }

        private var score: some View {
            Canvas { ctx, size in
                let scale = size.width / 16
                for i in 0..<16 {
                    let line = CGRect(x: Double(i) * scale, y: 0, width: 0.8, height: size.height)
                    ctx.fill(Path(line), with: .color(.white.opacity(i % 4 == 0 ? 0.19 : 0.05)))
                }
                let low = notes.map(\.pitch).min() ?? 48
                let span = max(1, (notes.map(\.pitch).max() ?? 72) - low)
                for note in notes {
                    let y = 6 + (size.height - 12) * (1 - (note.pitch - low) / span)
                    var line = Path()
                    line.move(to: CGPoint(x: (note.points.first?.x ?? 0) * scale, y: y))
                    for point in note.points { line.addLine(to: CGPoint(x: point.x * scale, y: y - point.y)) }
                    for point in note.points.reversed() { line.addLine(to: CGPoint(x: point.x * scale, y: y + point.y)) }
                    line.closeSubpath()
                    let active = (note.points.first?.x ?? 0) <= beat && (note.points.last?.x ?? 0) > beat
                    ctx.fill(line, with: .color(tint.opacity(active ? 1 : 0.38)))
                }
                ctx.fill(Path(CGRect(x: beat * scale, y: 0, width: 1.2, height: size.height)), with: .color(.white))
            }
        }
    }
}
