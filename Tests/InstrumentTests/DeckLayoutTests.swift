import AppKit
import XCTest

@testable import Instrument

final class DeckLayoutTests: XCTestCase {
    let sensor = CGSize(width: 747.05, height: 445.55)

    @MainActor func testSectionSymbolsResolveAndAreDistinct() {
        let symbols = ConsoleSection.allCases.map(\.symbol)
        XCTAssertEqual(Set(symbols).count, symbols.count)
        for symbol in symbols {
            XCTAssertNotNil(NSImage(systemSymbolName: symbol, accessibilityDescription: nil), symbol)
        }
    }

    func testFullScreenMatchesPhysicalSensorExactly() {
        let layout = PadLayout(canvas: CGSize(width: 1710, height: 1074), sensor: sensor)
        XCTAssertEqual(layout.pad.midX, 855, accuracy: 0.001)
        XCTAssertEqual(layout.pad.size, sensor)
        XCTAssertEqual(layout.fit, 1)
        XCTAssertEqual(layout.left.width, layout.right.width, accuracy: 0.001)
        XCTAssertTrue(layout.centered)
    }

    func testBorderFollowsEveryPhysicalCornerWhenFittedAndCalibrated() {
        let pad = PadGeometry(screenPoints: CGSize(width: 1710, height: 1074),
                              displayMM: CGSize(width: 326.6, height: 205),
                              sensorMM: CGSize(width: 142.67, height: 85.09), isBuiltin: true)
        for canvas in [CGSize(width: 990, height: 620), CGSize(width: 1440, height: 900),
                       CGSize(width: 1710, height: 1074)] {
            for mm: CGFloat in [0, 3.25, 6] {
                let layout = PadLayout(canvas: canvas, sensor: pad.size(displayWidthMM: 330))
                let radius = pad.cornerRadius(mm: mm, displayWidthMM: 330) * layout.fit
                XCTAssertEqual(radius / layout.pad.width, (mm == 0 ? PadGeometry.defaultCornerMM : mm) / 142.67,
                               accuracy: 0.0001)
                let rect = layout.pad
                let path = PadPerimeter(cornerRadius: radius).path(in: rect)
                let half = PadPerimeter.weight / 2
                let centerline = rect.insetBy(dx: half, dy: half)
                let bounds = path.cgPath.boundingBoxOfPath
                XCTAssertEqual(bounds.minX, centerline.minX, accuracy: 0.001)
                XCTAssertEqual(bounds.maxX, centerline.maxX, accuracy: 0.001)
                XCTAssertEqual(bounds.minY, centerline.minY, accuracy: 0.001)
                XCTAssertEqual(bounds.maxY, centerline.maxY, accuracy: 0.001)
                var corners = [0, 0, 0, 0]
                path.forEach { element in
                    guard case let .move(to: p) = element else { return }
                    let dx = abs(p.x - rect.midX) - (rect.width / 2 - radius)
                    let dy = abs(p.y - rect.midY) - (rect.height / 2 - radius)
                    guard dx > 0, dy > 0 else { return }
                    XCTAssertEqual(hypot(dx, dy), radius - half, accuracy: 0.001)
                    corners[(p.x > rect.midX ? 2 : 0) + (p.y > rect.midY ? 1 : 0)] += 1
                }
                XCTAssertGreaterThanOrEqual(corners[0], 2)
                XCTAssertEqual(Set(corners).count, 1)
            }
        }
    }

    func testWindowMotionAndOffsetDoNotResizePad() {
        let window = CGSize(width: 1600, height: 1000)
        let offset = (1710 - window.width) / 2 - 82.0
        let layout = PadLayout(canvas: window, sensor: sensor, offset: offset)
        XCTAssertEqual(layout.pad.midX + 82, 855, accuracy: 0.001)
        XCTAssertEqual(layout.pad.size, sensor)
        XCTAssertTrue(layout.centered)
        XCTAssertFalse(PadLayout(canvas: window, sensor: sensor, offset: -720).centered)
    }

    func testWiderControlBanksYieldToPhysicalCalibration() {
        let canvas = CGSize(width: 1710, height: 1074)
        let middle = PadLayout(canvas: canvas, sensor: sensor)
        XCTAssertGreaterThan(middle.layers.width, middle.pad.width)
        for shift in stride(from: -70.0, through: 70, by: 5) {
            let l = PadLayout(canvas: canvas, sensor: sensor, offset: shift)
            XCTAssertEqual(l.pad.size, sensor)
            XCTAssertEqual(l.pad.midX, 855 + shift, accuracy: 0.001)
            XCTAssertGreaterThanOrEqual(l.expression.width, l.pad.width)
            for panel in [l.expression, l.layers, l.readout] {
                XCTAssertEqual(panel.midX, l.pad.midX, accuracy: 0.001)
                XCTAssertGreaterThan(panel.minX, l.left.maxX)
                XCTAssertLessThan(panel.maxX, l.right.minX)
            }
        }
    }

    func testCompactModePreservesAspectAndKeepsAllBanksOutsideGlass() {
        for canvas in [
            CGSize(width: 990, height: 620), CGSize(width: 1440, height: 900),
            CGSize(width: 1920, height: 720), CGSize(width: 1200, height: 1040),
        ] {
            for input in [sensor, CGSize(width: 400, height: 200), CGSize(width: 1920, height: 900)] {
                for offset in [CGFloat(-130), 0, 230] {
                    let l = PadLayout(canvas: canvas, sensor: input, offset: offset)
                    XCTAssertEqual(l.pad.width / l.pad.height, input.width / input.height, accuracy: 0.001)
                    XCTAssertLessThanOrEqual(l.fit, 1)
                    if canvas.width == 990 && input == sensor { XCTAssertLessThan(l.fit, 1) }
                    XCTAssertTrue(CGRect(origin: .zero, size: canvas).contains(l.water))
                    XCTAssertTrue(l.water.contains(l.pad))
                    XCTAssertEqual(l.pad.midX, l.water.midX, accuracy: 0.001)
                    XCTAssertLessThan(l.padFraction, 1)
                    let components = [l.pad, l.expression, l.layers, l.left, l.right]
                    for (i, rect) in components.enumerated() {
                        XCTAssertTrue(CGRect(origin: .zero, size: canvas).contains(rect))
                        XCTAssertGreaterThan(rect.minY, l.header)
                        XCTAssertFalse(components.prefix(i).contains { $0.intersects(rect) })
                    }
                }
            }
        }
    }
}
