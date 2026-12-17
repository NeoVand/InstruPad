import XCTest

@testable import Instrument

final class DeckLayoutTests: XCTestCase {
    let sensor = CGSize(width: 747.05, height: 445.55)

    func testFullScreenMatchesPhysicalSensorExactly() {
        let layout = PadLayout(canvas: CGSize(width: 1710, height: 1074), sensor: sensor)
        XCTAssertEqual(layout.pad.midX, 855, accuracy: 0.001)
        XCTAssertEqual(layout.pad.size, sensor)
        XCTAssertEqual(layout.fit, 1)
        XCTAssertEqual(layout.left.width, layout.right.width, accuracy: 0.001)
        XCTAssertTrue(layout.centered)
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
