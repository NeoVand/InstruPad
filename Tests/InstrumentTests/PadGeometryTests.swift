import AppKit
import XCTest

@testable import Instrument

final class PadGeometryTests: XCTestCase {
    private let sensor = CGSize(width: 142.67, height: 85.09)

    func testFullPanelPointsFollowScaledResolution() {
        let panel = CGSize(width: 326.5714236668178, height: 211.41202690009786)
        for factor: CGFloat in [0.75, 1, 1.25] {
            let frame = CGSize(width: 1710 * factor, height: 1107 * factor)
            let pad = PadGeometry(screenPoints: frame, displayMM: panel, sensorMM: sensor, isBuiltin: true)
            XCTAssertTrue(pad.autoDetected)
            XCTAssertEqual(pad.size().width, 747.051586 * factor, accuracy: 0.0001)
            XCTAssertEqual(pad.size().height, 445.550007 * factor, accuracy: 0.0001)
            let centered = (frame.width - pad.size().width) / 2
            XCTAssertEqual(centered / pad.scaleX, (panel.width - sensor.width) / 2, accuracy: 0.0001)
        }
    }

    func testCalibrationChangesOnlyRequestedDimensions() {
        let pad = PadGeometry(
            screenPoints: CGSize(width: 1500, height: 960), displayMM: CGSize(width: 300, height: 192),
            sensorMM: CGSize(width: 140, height: 85), isBuiltin: true)
        XCTAssertEqual(pad.size(widthMM: 145), CGSize(width: 725, height: 425))
        XCTAssertEqual(pad.size(heightMM: 89), CGSize(width: 700, height: 445))
        XCTAssertEqual(pad.size(displayWidthMM: 375), CGSize(width: 560, height: 340))
        XCTAssertEqual(pad.offset(pointsForMM: -5, displayWidthMM: 375), -20)
        XCTAssertEqual(pad.offset(pointsForMM: 6), 30)
        XCTAssertEqual(pad.size(widthMM: 0, heightMM: .nan, displayWidthMM: .infinity), pad.size())
    }

    func testMissingDimensionsAndFallbackEDIDAreNeverTreatedAsCalibrated() {
        let panel = CGSize(width: 300, height: 200)
        let frame = CGSize(width: 1500, height: 1000)
        let estimate = CGSize(width: 1500 * 25.4 / 72, height: 1000 * 25.4 / 72)
        for invalid in [CGSize.zero, CGSize(width: 100, height: 900), CGSize(width: CGFloat.nan, height: 4), estimate] {
            let pad = PadGeometry(screenPoints: frame, displayMM: invalid, sensorMM: sensor, isBuiltin: true)
            XCTAssertFalse(pad.autoDetected)
            XCTAssertTrue(pad.size().width.isFinite && pad.size().height.isFinite)
            XCTAssertEqual(pad.size(displayWidthMM: 300).width, 5 * sensor.width, accuracy: 1e-9)
        }
        let missing = PadGeometry(screenPoints: frame, displayMM: panel, isBuiltin: true)
        XCTAssertFalse(missing.autoDetected)
        XCTAssertEqual(missing.size(widthMM: 140, heightMM: 90), CGSize(width: 700, height: 450))
    }

    func testExternalPortraitScreenUsesLocalPhysicalScaleWithoutClaimingAlignment() {
        let pad = PadGeometry(
            screenPoints: CGSize(width: 1200, height: 1920), displayMM: CGSize(width: 480, height: 300),
            sensorMM: sensor, isBuiltin: false)
        XCTAssertFalse(pad.isBuiltin)
        XCTAssertFalse(pad.autoDetected)
        XCTAssertEqual(pad.displayWidthMM, 300)
        XCTAssertEqual(pad.size(), CGSize(width: 4 * sensor.width, height: 4 * sensor.height))
    }

    @MainActor func testPhysicalReaderProducesUsableDimensions() {
        let pad = PadGeometry.read(screen: NSScreen.main)
        let size = pad.size()
        XCTAssertGreaterThan(size.width, 0)
        XCTAssertGreaterThan(size.height, 0)
        XCTAssertTrue(size.width.isFinite && size.height.isFinite)
        print("Trackpad \(pad.widthMM) × \(pad.heightMM) mm, \(size) pt, auto-detected \(pad.autoDetected)")
    }
}
