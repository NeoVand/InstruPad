import XCTest
@testable import Instrument

/// Exercise the actual shortcut and arrow handler without hardware capture.
@MainActor final class TakeLiveTests: XCTestCase {
    private func session() -> Studio {
        let s = Studio()
        s.loop.onSave = {}
        let score = EnsembleStudy.score(voice: .drums, style: .sway, mix: 0.8, chords: true)
        s.loop.bars = 8
        s.loop.load([score.filter { $0.hit.flowPart != nil },
                     score.filter { $0.hit.flowPart == nil && $0.hit.input == .chords },
                     score.filter { $0.hit.flowPart == nil && $0.hit.input == .pad }], persist: false)
        return s
    }

    func testMixerInPerformKeepsHandsAndTransportLive() throws {
        let s = session()
        defer { s.panic() }
        s.select(.silk)
        s.loop.play()
        s.capturing = true
        s.touches([PadFinger(id: 2, x: 0.22, y: 0.52, pressure: 0.44)])
        let id = try XCTUnwrap(s.hits[.finger(2)]?.id)
        let transport = s.loop.transport
        s.toggleTakeMixer()
        XCTAssertTrue(s.live.active)
        XCTAssertFalse(s.showingTakeMixer)
        XCTAssertEqual(s.live.section, .loop)
        XCTAssertEqual(s.liveTakeTitle, "Take 3")
        @MainActor func key(_ code: UInt16, repeatKey: Bool = false) {
            XCTAssertTrue(s.handleLiveKey(code, repeating: repeatKey))
        }
        key(125)
        XCTAssertEqual(s.liveTakeIndex, 1)
        key(124)
        key(125)
        key(125, repeatKey: true)
        XCTAssertEqual(s.loop.instruments.map(\.mix.level), [1, 0.9, 1])
        key(124)
        key(126)
        key(125, repeatKey: true)
        XCTAssertTrue(s.loop.instruments[1].mix.muted)
        key(124)
        key(126)
        XCTAssertFalse(s.loop.instruments[1].mix.muted)
        XCTAssertTrue(s.loop.instruments[1].mix.solo)
        XCTAssertEqual(s.loop.instruments.indices.filter(s.loop.isTakeAudible), [1])
        key(124)
        key(126)
        s.select(.seaGlass)
        XCTAssertTrue(s.loop.instruments[1].isOriginal)
        key(124)
        key(126)
        XCTAssertEqual(s.loop.instruments[1].assignedName, Scene.seaGlass.name)
        key(125)
        XCTAssertFalse(s.loop.instruments[1].mix.pinned)
        XCTAssertTrue(s.loop.instruments[1].isOriginal)
        XCTAssertEqual(s.loop.transport, transport)
        XCTAssertEqual(s.hits[.finger(2)]?.id, id)
        s.toggleTakeMixer()
        XCTAssertFalse(s.live.active)
        XCTAssertTrue(s.capturing)
    }

    func testDuetKeepsItsOwnVoicesAndEmptyTakesRemainSafe() {
        let s = session()
        defer { s.panic() }
        s.toggleTakeMixer()
        XCTAssertTrue(s.showingTakeMixer)
        s.capturing = true
        XCTAssertFalse(s.showingTakeMixer)
        s.toggleTakeMixer()
        _ = s.handleLiveKey(126, repeating: false)
        XCTAssertEqual(s.liveTakeIndex, 0)
        _ = s.handleLiveKey(123, repeating: false)
        XCTAssertEqual(s.live.parameter.read(s).0, "Duet")
        _ = s.handleLiveKey(126, repeating: false)
        XCTAssertTrue(s.loop.instruments[0].isOriginal)
        XCTAssertEqual(s.loop.playerTakes, [1, 2])
        for i in s.loop.instruments.indices { s.loop.setTakeMix(TakeMix(muted: true), at: i) }
        XCTAssertTrue(s.loop.score.isEmpty)
        s.export()
        XCTAssertTrue(s.notice?.contains("⌘T") == true)
        XCTAssertTrue(s.capturing)
        s.loop.undo()
        s.loop.undo()
        s.loop.undo()
        XCTAssertNil(s.liveTakeIndex)
        for _ in 0..<6 {
            XCTAssertEqual(s.live.parameter.read(s).0, "No takes")
            _ = s.handleLiveKey(126, repeating: false)
            _ = s.handleLiveKey(124, repeating: false)
        }
        XCTAssertTrue(s.loop.instruments.isEmpty)
    }
}
