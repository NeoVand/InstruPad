import XCTest

@testable import Instrument

final class ShortcutTests: XCTestCase {
    func testEveryKeyPlaysThePitchOrChordAdvertisedByTheMap() throws {
        let s = Studio()
        s.loop.onSave = {}
        s.showingKeys = true
        XCTAssertEqual(PlayingKeys.notes.count, Keymap.keys.count)
        XCTAssertEqual(PlayingKeys.chords.count, 7)
        XCTAssertEqual(Set(PlayingKeys.notes + PlayingKeys.chords).count, 18)
        for scale in Scale.allCases {
            s.keymap.scale = scale
            for (index, code) in PlayingKeys.notes.enumerated() {
                XCTAssertTrue(s.playKey(code, down: true))
                XCTAssertEqual(s.hits[.key(code, 0)]?.pitch, Double(s.keymap.pitch(index)))
                XCTAssertTrue(s.playingKeys.contains(code))
                s.playKey(code, down: false)
            }
            for (index, code) in PlayingKeys.chords.enumerated() {
                s.playKey(code, down: true)
                let expected = Set(s.keymap.chord(index).map { $0 % 12 })
                let actual = Set(s.hits.values.map { Int($0.pitch) % 12 })
                XCTAssertEqual(actual, expected)
                XCTAssertTrue(LaneSignal.read(s.keymap, Array(s.hits.values)).allSatisfy { $0.bend == 0 })
                s.playKey(code, down: false)
            }
            XCTAssertTrue(s.hits.isEmpty)
            XCTAssertTrue(s.playingKeys.isEmpty)
        }
        XCTAssertFalse(s.playKey(44, down: true))
    }

    func testPointerCannotReleasePhysicalKeyAndPanicClearsBoth() throws {
        let s = Studio()
        let code = try XCTUnwrap(PlayingKeys.notes.first)
        s.playKey(code, down: true)
        let original = try XCTUnwrap(s.hits[.key(code, 0)])
        s.playKey(code, down: true, pointer: true)
        XCTAssertEqual(s.hits.count, 2)
        s.playKey(code, down: false, pointer: true)
        XCTAssertEqual(s.hits[.key(code, 0)]?.id, original.id)
        s.playKey(code, down: true, pointer: true)
        s.panic()
        XCTAssertTrue(s.hits.isEmpty)
        XCTAssertTrue(s.playingKeys.isEmpty)
        s.playKey(code, down: true)
        XCTAssertNotNil(s.hits[.key(code, 0)])
        s.release()
    }

    func testKeyboardMapCanStayOpenWhilePerformingAndLooping() {
        let s = Studio()
        s.loop.onSave = {}
        s.loop.load([Bounce.demo], persist: false)
        s.loop.play()
        defer { s.loop.stop() }
        s.capturing = true
        s.showingKeys = true
        s.playKey(PlayingKeys.notes[3], down: true)
        s.showingKeys = false
        XCTAssertEqual(s.hits.count, 1)
        s.playKey(PlayingKeys.notes[3], down: false)
        s.showingKeys = true
        s.adjustPressure(5)
        XCTAssertTrue(s.showingPressure)
        XCTAssertFalse(s.showingKeys)
        s.showingKeys = true
        XCTAssertFalse(s.showingPressure)
        XCTAssertTrue(s.loop.playing)
        XCTAssertTrue(s.capturing)
    }

    @MainActor func testPassingHoverIsQuietAndDragKeepsPriority() async throws {
        let f = ParameterFeedback()
        let echo = ParameterFeedback.Reading(id: UUID(), name: "Echo", value: 0.51, text: "51%")
        let pan = ParameterFeedback.Reading(id: UUID(), name: "Layer B Pan", value: 0.5, text: "Center")
        f.update(echo, hovered: true, dragging: false)
        XCTAssertNil(f.current)
        f.update(echo, hovered: false, dragging: false)
        try await Task.sleep(for: .milliseconds(235))
        XCTAssertNil(f.current)
        f.update(echo, hovered: false, dragging: true)
        XCTAssertEqual(f.current, echo)
        f.update(pan, hovered: true, dragging: false)
        try await Task.sleep(for: .milliseconds(235))
        XCTAssertEqual(f.current, echo)
        f.update(echo, hovered: false, dragging: false)
        XCTAssertEqual(f.current, pan)
        f.update(pan, hovered: false, dragging: false)
        try await Task.sleep(for: .milliseconds(180))
        XCTAssertNil(f.current)
    }

    func testReadoutNeverOverlapsPlayingArea() {
        for canvas in [
            CGSize(width: 990, height: 620), CGSize(width: 1440, height: 900),
            CGSize(width: 1710, height: 1074), CGSize(width: 1920, height: 720),
        ] {
            let layout = PadLayout(canvas: canvas, sensor: CGSize(width: 747, height: 446))
            XCTAssertEqual(layout.readout.maxY, layout.pad.minY, accuracy: 0.001)
            XCTAssertGreaterThan(layout.readout.minY, layout.layers.maxY)
            XCTAssertGreaterThan(layout.readout.height, 29)
            XCTAssertEqual(layout.readout.midX, layout.pad.midX, accuracy: 0.001)
        }
    }
}
