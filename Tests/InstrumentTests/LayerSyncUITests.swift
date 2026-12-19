import XCTest
@testable import Instrument

final class LayerSyncUITests: XCTestCase {
    @MainActor func testPerformSyncSwitchOnEachLayerAndBackWithoutChangingHeldNotes() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        s.scene = .silk
        let prism = try XCTUnwrap(SynthEngine.prism.recipes.first)
        s.selectPatch(SynthEngine.prism.rawValue, at: 1, design: prism)
        s.capturing = true
        s.playKey(PlayingKeys.chords[0], down: true)
        let held = Set(s.hits.values.map(\.id))
        XCTAssertFalse(held.isEmpty)
        for index in 0..<3 {
            s.focusSynth(index)
            let initial = s.scene.layers.map(\.settings)
            let title = index == 1 ? "Macro 1" : "Filter"
            XCTAssertEqual(s.live.parameter.name, title)
            // Left from the first dial skips unavailable macros on classic voices.
            XCTAssertTrue(s.handleLiveKey(123, repeating: false))
            XCTAssertEqual(s.visibleSynthSlot, index)
            XCTAssertEqual(s.live.focusedName, "LFO sync")
            XCTAssertEqual(s.live.parameter.read(s).0, "Note")
            XCTAssertTrue(s.handleLiveKey(126, repeating: false))
            XCTAssertTrue(s.handleLiveKey(126, repeating: true))
            XCTAssertEqual(s.live.parameter.read(s).0, "Grid")
            var expected = initial
            expected[index].syncMode = .grid
            XCTAssertEqual(s.scene.layers.map(\.settings), expected)
            XCTAssertTrue(s.handleLiveKey(125, repeating: false))
            XCTAssertEqual(s.scene.layers.map(\.settings), initial)
            XCTAssertTrue(s.handleLiveKey(124, repeating: false))
            XCTAssertEqual(s.live.parameter.name, title)
        }
        XCTAssertEqual(Set(s.hits.values.map(\.id)), held)
        s.playKey(PlayingKeys.chords[0], down: false)
    }

    func testGridMarkerKeepsPhaseAcrossDottedAndTripletWraps() {
        for rate in ModRate.allCases {
            for wave in ModWave.allCases {
                let cycles = rate.traceCycles(wave)
                for i in 0...100 {
                    let beat = Double(i) * 0.167
                    let x = rate.tracePosition(at: beat, wave: wave)
                    XCTAssertTrue((0..<1).contains(x))
                    let difference = x * cycles - beat / rate.beats
                    XCTAssertEqual(difference, difference.rounded(), accuracy: 1e-10)
                }
            }
        }
    }
}
