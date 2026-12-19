import SwiftUI
import XCTest

@testable import Instrument

/// Run PAD_BAND_AUDIO=1 swift test -c release --filter DuetTakeAudioTests
/// before PAD_BAND_FILM=1 swift test -c release --filter BackshoreFilm.
/// The pictures come from the actual mixer. The moving score and soundtrack
/// come from the same four saved takes, including their mix faders.
@MainActor final class BackshoreFilm: XCTestCase {
    func testMakeLesson() async throws {
        guard let mode = ProcessInfo.processInfo.environment["PAD_BAND_FILM"] else { return }
        _ = NSApplication.shared
        let name = "Backshore." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defer {
            prefs.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: folder)
        }
        let s = Studio(preferences: prefs, loopFile: folder.appendingPathComponent("current.loop"))
        s.loop.onSave = {}
        defer { s.panic() }
        let file = try PerformanceFile.read(from: URL(fileURLWithPath: ".build/Backshore.instrupad"))
        try s.restorePerformance(file)
        let tracks = s.loop.snapshot(), instruments = s.loop.instruments
        XCTAssertEqual(tracks.count, 4)
        XCTAssertEqual(s.loop.bpm, 90)
        let rolls = tracks.map { DuetRoll($0, map: s.keymap) }
        let pipe = Pipe(), stills = mode == "stills"
        let encoder = stills ? nil : try encode(pipe)
        defer {
            pipe.fileHandleForWriting.closeFile()
            encoder?.waitUntilExit()
            if let encoder { XCTAssertEqual(encoder.terminationStatus, 0) }
        }
        let buffer = try XCTUnwrap(CGContext(data: nil, width: 1920, height: 1080, bitsPerComponent: 8,
            bytesPerRow: 7680, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let bytes = try XCTUnwrap(buffer.data)

        s.loop.load([tracks[0]], persist: false)
        for chapter in 0..<5 {
            var draft: DuetDraft?
            if chapter == 4 {
                s.loop.load(tracks, persist: false, instruments: instruments)
            } else if chapter > 0 {
                let d = DuetDraft(s)
                d.settings.voice = try XCTUnwrap(tracks[chapter].first?.partner)
                d.settings.bass = chapter == 1
                d.settings.style = [.ripple, .ripple, .sway, .answer][chapter]
                await d.prepare()
                let part = try XCTUnwrap(d.plan?.output)
                XCTAssertEqual(part.notes.map(\.pitch), rolls[chapter].notes.map(\.pitch))
                XCTAssertEqual(part.notes.map(\.beat), rolls[chapter].notes.map(\.beat))
                draft = d
            }
            let image = try capture(s, draft: draft)
            draft?.close()
            let count = chapter == 4 ? 320 : 160
            for i in 0..<count where !stills || i == 64 || i == 224 {
                try autoreleasepool {
                    let panel = Page(chapter: chapter, frame: i, rolls: rolls, image: image)
                    let renderer = ImageRenderer(content: panel)
                    renderer.scale = 2
                    let frame = try XCTUnwrap(renderer.cgImage)
                    guard frame.width == 1920, frame.height == 1080 else { throw CocoaError(.fileWriteUnknown) }
                    if stills {
                        let data = try XCTUnwrap(NSBitmapImageRep(cgImage: frame).representation(using: .png, properties: [:]))
                        try data.write(to: URL(fileURLWithPath: ".build/panel-backshore-\(chapter)-\(i).png"))
                    } else {
                        buffer.draw(frame, in: CGRect(x: 0, y: 0, width: 1920, height: 1080))
                        try pipe.fileHandleForWriting.write(contentsOf:
                            Data(bytesNoCopy: bytes, count: 7680 * 1080, deallocator: .none))
                    }
                }
            }
        }
    }

    private func capture(_ s: Studio, draft: DuetDraft?) throws -> CGImage {
        let root = TakeMixer(s: s, draft: draft).environment(s.lights).environment(ParameterFeedback())
        let view = NSHostingView(rootView: root)
        let rect = CGRect(origin: .zero, size: view.fittingSize).integral
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        view.sizingOptions = []
        window.contentView = view
        view.frame = rect
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.18))
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
        view.cacheDisplay(in: rect, to: bitmap)
        return try XCTUnwrap(bitmap.cgImage)
    }

    private struct Page: View {
        let chapter: Int, frame: Int
        let rolls: [DuetRoll]
        let image: CGImage
        private var beat: Double { (chapter % 2 == 1 ? 8 : 0) + Double(frame) / 20 }
        private let colors: [Color] = [.moss, .apricot, .iris, .skyBlue, .moss]
        private let names = ["Silk", "Percussion", "Ambient", "Tines"]
        private var cue: (String, String) {
            switch chapter {
            case 0: return ("Start with Silk", "Play three notes per chord and leave a gap. In Controls, press ⌘T and choose Add Duet.")
            case 1: return ("Find the pulse", "Try Percussion with Ripple. Switch Preview off and on to hear where the hand drum lands.")
            case 2: return ("Let chords linger", "Try Ambient with Sway. Listen for a quiet swell behind the second chord.")
            case 3: return ("Trade phrases", "Choose Tines with Answer and Echo. Each time you lift, three notes answer in the gap.")
            default: return frame < 160
                ? ("Keep the parts", "Use Add take for each partner. Here Percussion sits at 65% and Ambient at 54%.")
                : ("Play the lead", "Mute the first take. Try a new melody over the three partners, then press R to record it.")
            }
        }
        var body: some View {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "waveform").foregroundStyle(Color.moss)
                    Text("InstruPad").fontWeight(.semibold)
                    Text(" /  Backshore    A major    90 BPM").foregroundStyle(Color.muted)
                    Spacer()
                    Etch("Add Duet     0\(chapter + 1) / 05", 13, 1.5).foregroundStyle(colors[chapter])
                }.font(.system(size: 17, design: .rounded))
                Spacer()
                HStack(spacing: 36) {
                    VStack(alignment: .leading, spacing: 13) {
                        Text(cue.0).font(.system(size: 32, weight: .semibold, design: .rounded))
                        Text(cue.1).font(.system(size: 18, design: .rounded)).lineSpacing(3)
                            .foregroundStyle(Color.muted).frame(height: 92, alignment: .topLeading)
                        HStack(spacing: 0) {
                            ForEach(0..<4) { bar in
                                let on = Int(beat / 4) == bar
                                Text(["Dmaj7", "C♯m7", "Bm7", "Amaj7"][bar])
                                    .foregroundStyle(on ? colors[chapter] : Color.muted.opacity(0.68))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }.font(.system(size: 16, weight: .semibold, design: .rounded))
                        score.frame(height: 135)
                        HStack(spacing: 12) {
                            ForEach(0..<4) { row in
                                let on = active(row)
                                Text(names[row]).foregroundStyle(on ? colors[row] : Color.muted.opacity(0.55))
                            }
                        }.font(.system(size: 13, weight: .medium, design: .rounded))
                    }.frame(width: 364)
                    Image(decorative: image, scale: 2).resizable().aspectRatio(contentMode: .fit)
                        .frame(width: 490).clipShape(RoundedRectangle(cornerRadius: 19))
                        .shadow(color: .black.opacity(0.28), radius: 21, y: 15)
                }.frame(height: 404)
                Spacer()
                HStack(spacing: 6) {
                    ForEach(0..<5) { i in
                        Capsule().fill(Color.white.opacity(0.08)).frame(width: i == 4 ? 290 : 144, height: 3)
                            .overlay(alignment: .leading) {
                                let progress = i < chapter ? 1 : i == chapter ? Double(frame + 1) / (i == 4 ? 320 : 160) : 0
                                Capsule().fill(colors[i]).scaleEffect(x: progress, anchor: .leading)
                            }
                    }
                }
            }.padding(.vertical, 28).padding(.horizontal, 35).frame(width: 960, height: 540)
                .foregroundStyle(Color.pearl)
                .background(LinearGradient(colors: [Color(hex: 0x132b37), .coast, .ink],
                                           startPoint: .topLeading, endPoint: .bottomTrailing))
        }

        private func active(_ row: Int) -> Bool { row == 0 || row == chapter || chapter == 4 }
        private var score: some View {
            Canvas { ctx, size in
                let step = size.width / 16
                for i in 0..<16 {
                    let line = CGRect(x: Double(i) * step, y: 0, width: 1, height: size.height)
                    ctx.fill(Path(line), with: .color(.white.opacity(i % 4 == 0 ? 0.19 : 0.055)))
                }
                for (row, roll) in rolls.enumerated() where active(row) {
                    for note in roll.notes {
                        let y = Double(row) * 34 + 15 + 23 * ((roll.high + roll.low) / 2 - note.pitch) / max(8, roll.high - roll.low)
                        let width = max(3.2, step * (note.end - note.beat) - 1)
                        let sounding = note.beat <= beat && note.end > beat
                        let rect = CGRect(x: note.beat * step, y: y - 1.5, width: width, height: sounding ? 4 : 3)
                        let path = Path(roundedRect: rect, cornerRadius: 1.5)
                        ctx.fill(path, with: .color(colors[row].opacity(sounding ? 1 : 0.31 + 0.22 * note.strength)))
                    }
                }
                let head = CGRect(x: step * beat, y: 0, width: 1.4, height: size.height)
                ctx.fill(Path(head), with: .color(.white.opacity(0.86)))
            }
        }
    }

    private func encode(_ pipe: Pipe) throws -> Process {
        let encoder = Process()
        let path = try XCTUnwrap(["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        })
        encoder.executableURL = URL(fileURLWithPath: path)
        encoder.standardInput = pipe
        let inputs = ["Lead", "Percussion", "Ambient", "Tines", "All"].flatMap { ["-i", ".build/Band-\($0).wav"] }
        let edit = (1...4).map { i in
            let trim = i % 2 == 1 ? "end_sample=256000" : "start_sample=256000"
            let fade = i == 1 ? 600 : 180
            return "[\(i):a]atrim=\(trim),asetpts=PTS-STARTPTS,afade=t=in:ns=\(fade),afade=t=out:ss=255820:ns=180[a\(i)]"
        }.joined(separator: ";")
        encoder.arguments = [
            "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "1920x1080",
            "-framerate", "30", "-i", "pipe:0",
        ] + inputs + [
            "-filter_complex", edit + ";[5:a]afade=t=in:ns=180,afade=t=out:ss=491520:ns=20480[a5];" +
                "[a1][a2][a3][a4][a5]concat=n=5:v=0:a=1,volume=5dB[out]",
            "-map", "0:v", "-map", "[out]", "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p",
            "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
            "-c:v", "libx264", "-threads", "4", "-preset", "fast", "-crf", "17", "-c:a", "aac", "-b:a", "224k",
            "-movflags", "+faststart", ".build/Backshore.mp4",
        ]
        try encoder.run()
        return encoder
    }
}
