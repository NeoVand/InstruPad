import XCTest

@testable import Instrument

final class DemoGuardTests: XCTestCase {
    @MainActor func testPlayKeyPreservesRedoAndPauseKeepsInstrumentEdits() {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.loop.stop(); s.release() }
        s.demo()
        s.playStop()
        XCTAssertTrue(s.loop.paused)
        s.select(.undertow)
        let edits = s.loop.instruments
        XCTAssertFalse(edits[0].isOriginal)
        s.playStop()
        XCTAssertTrue(s.loop.playing)
        s.loop.undo()
        XCTAssertTrue(s.loop.canRedo)
        s.playStop()
        XCTAssertEqual(s.loop.count, 0)
        XCTAssertFalse(s.loop.playing)
        XCTAssertTrue(s.loop.canRedo)
        XCTAssertNotNil(s.notice)
        s.loop.redo()
        XCTAssertEqual(s.loop.instruments, edits)
        s.loop.stop()
        XCTAssertFalse(s.loop.paused)
        XCTAssertEqual(s.loop.position, 0)
    }

    @MainActor func testDemosCannotReplaceAnArmedOrInProgressFirstTake() throws {
        let s = Studio()
        var saves = 0
        s.loop.onSave = { saves += 1 }
        defer { s.loop.stop(); s.release() }
        s.loop.bars = 2
        let scene = s.scene
        let tempo = s.loop.bpm

        s.loop.toggleRecord()
        s.demo()
        s.expressionStudy()
        XCTAssertTrue(s.loop.armed)
        XCTAssertFalse(s.loop.playing)

        let key = PlayingKeys.notes[0]
        s.playKey(key, down: true)
        XCTAssertTrue(s.loop.recording)
        XCTAssertEqual(s.loop.count, 0)
        s.demo()
        s.expressionStudy()
        XCTAssertTrue(s.loop.recording)
        XCTAssertEqual(s.loop.bars, 2)
        XCTAssertEqual(s.loop.bpm, tempo)
        XCTAssertEqual(s.scene, scene)
        XCTAssertEqual(saves, 0)

        s.playKey(key, down: false)
        s.playStop()
        s.demo()
        XCTAssertEqual(saves, 1)
        XCTAssertFalse(s.loop.playing)
        let track = try XCTUnwrap(s.loop.snapshot().first)
        XCTAssertEqual(track.map(\.kind), [.on, .off])
        XCTAssertEqual(track.first?.hit.pitch, Double(s.keymap.pitch(0)))
        XCTAssertEqual(track.first?.hit.id, track.last?.hit.id)
    }

    @MainActor func testPlayStillLoadsADemoOnlyWhenEmptyAndIdle() {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.loop.stop() }
        s.loop.toggleRecord()
        s.playStop()
        XCTAssertTrue(s.loop.recording)
        XCTAssertTrue(s.loop.snapshot().isEmpty)
        s.playStop()
        s.playStop()
        XCTAssertTrue(s.loop.playing)
        XCTAssertFalse(s.loop.recording)
        XCTAssertEqual(s.loop.count, 1)
        XCTAssertFalse(s.loop.score.isEmpty)
    }
}
