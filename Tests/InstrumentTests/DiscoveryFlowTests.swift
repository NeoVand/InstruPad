import Foundation
import XCTest

@testable import Instrument

final class DiscoveryFlowTests: XCTestCase {
    @MainActor func testSessionRatingsAreLocalAndAuditionLeavesLoopAndMidiAlone() throws {
        let suite = "music.instrupad.test." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let studio = Studio(discoveryDefaults: defaults)
        studio.audio.start(silent: true)
        let original = studio.scene
        studio.showingPressure = true
        studio.toggleDiscovery()
        XCTAssertFalse(studio.showingPressure)
        let deadline = Date(timeIntervalSinceNow: 4)
        while studio.timbreBank.isEmpty && Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
        }
        XCTAssertEqual(studio.timbreBank.count, 256)
        studio.rateSound(true)
        studio.rateSound(true)
        XCTAssertNil(studio.vote)
        studio.rateSound(false)
        studio.browse(forward: true)
        let selection = studio.scene
        XCTAssertNotNil(selection.palette)
        XCTAssertNil(studio.vote)
        studio.rateSound(true)
        studio.audition()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.06))
        XCTAssertTrue(studio.auditioning)
        XCTAssertNotNil(studio.hits[.audition])
        studio.browse(forward: false)
        XCTAssertEqual(studio.scene, original)
        XCTAssertEqual(studio.vote, false)
        studio.browse(forward: true)
        XCTAssertEqual(studio.scene, selection)
        XCTAssertTrue(studio.auditioning)
        studio.togglePressure()
        XCTAssertFalse(studio.discovering)
        XCTAssertFalse(studio.auditioning)
        XCTAssertTrue(studio.hits.isEmpty)
        XCTAssertFalse(studio.midi.active)
        XCTAssertEqual(studio.loop.count, 0)
        let restored = Studio(discoveryDefaults: defaults)
        XCTAssertEqual(restored.discovery.count, 2)
        XCTAssertEqual(restored.discovery.rating(selection), true)
        XCTAssertEqual(restored.discovery.rating(original), false)
        XCTAssertEqual(restored.discovery.recent.first, selection)
    }
}
