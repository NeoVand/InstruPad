#if !APP_STORE
import AppKit
import XCTest

@testable import Instrument

final class GestureLockTests: XCTestCase {
    // These events stay in memory. Never post a swipe or open a session tap.
    private func dock(_ phase: Int64, axis: Int64 = 1, hid: Int64 = 23) throws -> CGEvent {
        let event = try XCTUnwrap(CGEvent(source: nil))
        event.type = try XCTUnwrap(CGEventType(rawValue: 30))
        event.setIntegerValueField(try XCTUnwrap(CGEventField(rawValue: 110)), value: hid)
        event.setIntegerValueField(try XCTUnwrap(CGEventField(rawValue: 123)), value: axis)
        event.setIntegerValueField(try XCTUnwrap(CGEventField(rawValue: 132)), value: phase)
        return event
    }

    func testSpacesMissionControlAndDesktopPinches() throws {
        var filter = PerformanceGestures()
        for axis: Int64 in [1, 2, 3] {
            for finish: Int64 in [4, 8] {
                for phase: Int64 in [1, 2, 2, finish] {
                    XCTAssertTrue(filter.consumes(try dock(phase, axis: axis)))
                }
                XCTAssertFalse(filter.consumes(try dock(2, axis: axis)))
            }
        }
    }

    func testSwipeAlreadyUnderwayWhenCaptureStartsCanFinish() throws {
        var filter = PerformanceGestures()
        XCTAssertFalse(filter.consumes(try dock(2)))
        XCTAssertFalse(filter.consumes(try dock(4)))
        XCTAssertFalse(filter.consumes(try dock(1, hid: 99)))
        XCTAssertFalse(filter.consumes(try dock(2)))
        XCTAssertTrue(filter.consumes(try dock(1)))
        XCTAssertFalse(filter.consumes(try dock(4, hid: 99)))
        XCTAssertTrue(filter.consumes(try dock(4)))
    }

    func testTouchesPressureButtonsAndKeysPassThroughMidSwipe() throws {
        var filter = PerformanceGestures()
        XCTAssertTrue(filter.consumes(try dock(1)))
        let touch = try XCTUnwrap(CGEventType(rawValue: 29))
        let pressure = try XCTUnwrap(CGEventType(rawValue: 34))
        for type in [touch, pressure, .leftMouseDown, .leftMouseUp, .keyDown, .keyUp, .flagsChanged] {
            XCTAssertEqual(PerformanceGestures.mask & (1 << type.rawValue), 0)
            let event = try XCTUnwrap(CGEvent(source: nil))
            event.type = type
            XCTAssertFalse(filter.consumes(event))
        }
        XCTAssertTrue(filter.consumes(try dock(4)))
    }

    func testTrackpadScrollAndMomentumAreBlockedWhileWheelTicksPass() throws {
        var filter = PerformanceGestures()
        XCTAssertNotEqual(PerformanceGestures.mask & (1 << 30), 0)
        XCTAssertNotEqual(PerformanceGestures.mask & (1 << CGEventType.scrollWheel.rawValue), 0)
        let scroll = try XCTUnwrap(CGEvent(source: nil))
        scroll.type = .scrollWheel
        scroll.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 1)
        XCTAssertFalse(filter.consumes(scroll))
        scroll.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2)
        XCTAssertTrue(filter.consumes(scroll))
        scroll.setIntegerValueField(.scrollWheelEventScrollPhase, value: 0)
        scroll.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 1)
        XCTAssertTrue(filter.consumes(scroll))
    }

    @MainActor func testSetupIsDismissibleAndDoesNotRequireAccessToPlay() {
        _ = NSApplication.shared
        let offer = GestureLock.setupAlert(trusted: false, beforePlaying: true)
        XCTAssertEqual(offer.buttons.map(\.title), ["Set Up Gesture Lock…", "Play Without Lock", "Cancel"])
        XCTAssertEqual(offer.buttons.last?.keyEquivalent, "\u{1b}")
        XCTAssertTrue(offer.informativeText.contains("Accessibility"))
        let settings = GestureLock.setupAlert(trusted: false, beforePlaying: false)
        XCTAssertEqual(settings.buttons.map(\.title), ["Set Up Gesture Lock…", "Cancel"])
        let granted = GestureLock.setupAlert(trusted: true, beforePlaying: false)
        XCTAssertEqual(granted.buttons.map(\.title), ["Done"])
        for name in ["checkmark.shield.fill", "exclamationmark.shield"] {
            XCTAssertNotNil(NSImage(systemSymbolName: name, accessibilityDescription: nil))
        }
    }

    @MainActor func testWithoutAccessWindowStillLocksAndRestoresItsOriginalState() {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: .titled, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let lock = GestureLock()
        for movable in [true, false] {
            window.isMovable = movable
            var changes: [GestureLockStatus] = []
            lock.onChange = { changes.append($0) }
            lock.begin(in: window, trusted: false)
            lock.begin(in: window, trusted: false)
            XCTAssertFalse(window.isMovable)
            XCTAssertEqual(lock.status, .needsAccess)
            lock.end()
            lock.end()
            XCTAssertEqual(window.isMovable, movable)
            XCTAssertEqual(lock.status, .idle)
            XCTAssertEqual(changes, [.needsAccess, .idle])
        }
    }
}
#endif
