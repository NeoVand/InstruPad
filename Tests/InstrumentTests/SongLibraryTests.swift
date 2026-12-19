import SwiftUI
import XCTest
@testable import Instrument

final class SongLibraryTests: XCTestCase {
    private var songs: URL!

    override func setUpWithError() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        songs = FileManager.default.temporaryDirectory.appendingPathComponent("Songs " + UUID().uuidString)
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: "/bin/bash")
        tool.arguments = [root.appendingPathComponent("Tools/Distribution/package-songs.sh").path, songs.path]
        try tool.run()
        tool.waitUntilExit()
        XCTAssertEqual(tool.terminationStatus, 0)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: songs)
    }

    func testTheFollowKeysRestBetweenPhrasesAndStayOnTheOriginalLaneThroughBends() throws {
        let source = try Song.backshore.read(in: songs)
        let takes = [MIDIScore.Take(index: 0, level: 1, events: source.takes[0])]
        let notes = MIDIScore(takes: takes, map: source.map, bpm: 90, beats: 16,
                              route: .aftertouch, chords: 1, duet: 1).notes()
        let melody = SongMelody(notes: notes.filter { $0.hit.playbackInput == .pad }, map: source.map, beats: 16)
        XCTAssertNil(melody.cue(at: 0))
        XCTAssertEqual(melody.cue(at: 0.14/16)?.name, "A4")
        XCTAssertEqual(melody.cue(at: 0.14/16)?.key, 7)
        XCTAssertEqual(melody.cue(at: 0.65/16)?.key, 8)
        XCTAssertEqual(melody.cue(at: 1.15/16)?.key, 9)
        XCTAssertNil(melody.cue(at: 3.3/16))
        XCTAssertNil(melody.cue(at: 1))

        let strum = try Song.foamLines.read(in: songs)
        let pull = MIDIScore(takes: [.init(index: 0, level: 1, events: strum.takes[0])],
                             map: strum.map, bpm: strum.bpm, beats: 16,
                             route: .aftertouch, chords: 1, duet: 1).notes()
        let strings = SongMelody(notes: pull.filter { $0.hit.playbackInput == .pad }, map: strum.map, beats: 16)
        let cue = try XCTUnwrap(strings.cue(at: 10.65/16))
        XCTAssertEqual(cue.key, 8)
        XCTAssertEqual(cue.name, "A4", "Stay on the A string as it bends up to B")
    }

    func testAllSixBackingPartsKeepTheAccompanimentAndRecoverTheOriginalLead() throws {
        let paths = try FileManager.default.contentsOfDirectory(atPath: songs.path)
        XCTAssertEqual(Set(paths), Set(Song.allCases.map { $0.rawValue + ".instrupad" }))
        for song in Song.allCases {
            let source = try song.read(in: songs)
            let full = try source.forPractice(volume: 0.43, curve: .balanced, muteLead: nil)
            let backing = try source.forPractice(volume: 0.43, curve: .balanced, muteLead: song.lead)
            XCTAssertEqual(full.instruments, source.instruments)
            XCTAssertEqual(backing.master, 0.43)
            XCTAssertEqual(backing.pressure, .balanced)
            XCTAssertFalse(backing.flow.enabled)
            XCTAssertFalse(full.instruments.contains { $0.mix.muted })
            let muted = backing.instruments.indices.filter { backing.instruments[$0].mix.muted }
            XCTAssertEqual(muted.count, 1)
            let lead = try XCTUnwrap(muted.first)
            let melody = backing.takes[lead]
            XCTAssertTrue(melody.allSatisfy { $0.hit.playbackInput == .pad })
            XCTAssertEqual(melody.count, source.takes[song.lead].filter { $0.hit.playbackInput == .pad }.count)
            let oldCount = source.takes.reduce(0) { $0 + $1.count }
            XCTAssertGreaterThan(oldCount, melody.count)
            XCTAssertEqual(backing.takes.reduce(0) { $0 + $1.count }, oldCount)
            let reopened = try PerformanceFile.session(from: backing.sessionData())
            XCTAssertEqual(reopened.instruments, backing.instruments)
            XCTAssertThrowsError(try source.forPractice(volume: 0.4, curve: .gentle, muteLead: -1))
        }
    }

    @MainActor func testPlayingAndArmedSessionsCannotBeReplacedAndSwapRestoresThePlayersSong() throws {
        let s = Studio()
        s.loop.onSave = {}
        s.volume = 0.21
        s.pressureCurve = .linear
        s.loop.load([Bounce.undertow()])
        let old = try PerformanceFile(s)
        let song = Song.backshore
        let source = try song.read(in: songs)
        s.loop.play()
        XCTAssertThrowsError(try s.openSong(source, muteLead: nil))
        XCTAssertTrue(s.loop.playing)
        s.loop.stop()
        s.loop.toggleRecord()
        XCTAssertThrowsError(try s.openSong(source, muteLead: nil))
        XCTAssertNil(s.previousPerformance)
        s.loop.stop()
        try s.openSong(source, muteLead: song.lead)
        XCTAssertEqual(s.loop.count, 5)
        XCTAssertEqual(s.loop.guidedTake, 4)
        XCTAssertTrue(try XCTUnwrap(s.loop.instruments.last).mix.muted)
        XCTAssertEqual(s.volume, 0.21)
        XCTAssertEqual(s.pressureCurve, .linear)
        XCTAssertFalse(s.loop.playing)
        s.swapPerformance()
        XCTAssertEqual(s.scene, old.scene)
        XCTAssertNil(s.loop.guidedTake)
        XCTAssertEqual(s.loop.instruments, old.instruments)
        XCTAssertEqual(s.loop.snapshot().first?.count, old.takes.first?.count)
        s.swapPerformance()
        XCTAssertEqual(s.loop.count, 5)
        XCTAssertEqual(s.loop.guidedTake, 4)
        XCTAssertTrue(try XCTUnwrap(s.loop.instruments.last).mix.muted)
    }

    @MainActor func testTwelveLocalPreviewMixes() async throws {
        guard ProcessInfo.processInfo.environment["PAD_SONG_AUDIO"] == "1" else { return }
        let renderer = SongAudio.Renderer(folder: songs)
        for song in Song.allCases {
            let source = try song.read(in: songs)
            for backing in [false, true] {
                let mix = try source.forPractice(volume: source.master, curve: .gentle,
                                                muteLead: backing ? song.lead : nil)
                let data = try await renderer.wave(mix)
                let suffix = backing ? "-Backing" : "-Mix"
                try data.write(to: URL(fileURLWithPath: ".build/\(song.rawValue)\(suffix).wav"), options: .atomic)
                let frames = (48_000 * 60.0 * Double(mix.bars * 4) / Double(mix.bpm)).rounded()
                XCTAssertEqual(Double(data.count), frames * 6, accuracy: 8192)
            }
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: songs.path).count, 6)
    }

    @MainActor func testSongsInTheLearnSheet() async throws {
        guard ProcessInfo.processInfo.environment["PAD_PANEL_PREVIEW"] == "1" else { return }
        _ = NSApplication.shared
        let s = Studio()
        s.loop.onSave = {}
        s.loop.load([Bounce.undertow()])
        let old = try PerformanceFile(s)
        var page = LearnGuide(s: s, show: .constant(true), initial: .touch)
        page.songDirectory = songs
        let view = NSHostingView(rootView: page.environment(s.lights).environment(ParameterFeedback()))
        let rect = CGRect(x: 0, y: 0, width: 680, height: 500)
        let win = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        defer { win.close() }
        view.sizingOptions = []
        win.contentView = view
        view.frame = rect
        win.alphaValue = 0.01
        win.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        win.orderBack(nil)
        try await Task.sleep(for: .milliseconds(115))
        func tap(_ x: CGFloat, _ top: CGFloat) async throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: rect.height - top),
                    modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: win.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                win.sendEvent(event)
                try await Task.sleep(for: .milliseconds(type == .leftMouseUp ? 245 : 25))
            }
            view.layoutSubtreeIfNeeded()
        }
        func save(_ name: String) throws -> Data {
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
            view.cacheDisplay(in: rect, to: bitmap)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: URL(fileURLWithPath: ".build/panel-song-\(name).png"), options: .atomic)
            return png
        }
        try await tap(367, 30)
        var shots = Set<Data>()
        shots.insert(try save("band"))
        try await tap(612, 315)
        shots.insert(try save("backing"))
        for i in 1..<Song.allCases.count {
            try await tap(105, 137 + 62 * CGFloat(i))
            shots.insert(try save(Song.allCases[i].rawValue))
        }
        XCTAssertEqual(shots.count, 7)
        XCTAssertNil(s.previousPerformance)
        XCTAssertFalse(s.loop.playing)
        XCTAssertEqual(s.loop.snapshot().first?.count, old.takes.first?.count)
        XCTAssertEqual(s.scene, old.scene)
    }
}
