enum GestureLockStatus: Equatable {
    case idle, needsAccess, unavailable, active
}

#if !APP_STORE
import AppKit
import ApplicationServices

/// Quartz and AppKit use different event numbers. At the session tap 30 is
/// DockControl, while 29 also carries the NSTouch stream used for playing.
/// Keep the latter, force clicks, mouse buttons and all key events off this tap.
struct PerformanceGestures {
    static let dockControl: UInt32 = 30
    static let mask: CGEventMask =
        (1 << dockControl) | (1 << CGEventType.scrollWheel.rawValue)
    private static let hidType = CGEventField(rawValue: 110)!
    private static let phase = CGEventField(rawValue: 132)!
    private var swallowingSwipe = false

    mutating func consumes(_ event: CGEvent) -> Bool {
        if event.type == .scrollWheel {
            // Stop two-finger scrolls and their momentum. Leave wheel ticks alone.
            return event.getIntegerValueField(.scrollWheelEventScrollPhase) != 0
                || event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0
        }
        // Undocumented Dock swipe format. All axes, including pinch/spread,
        // use the same fluid gesture type. Pass unknown formats through.
        guard event.type.rawValue == Self.dockControl,
            event.getIntegerValueField(Self.hidType) == 23
        else { return false }
        let phase = event.getIntegerValueField(Self.phase)
        // Don't swallow the tail of a swipe that brought the player to this Space.
        if phase == 1 { swallowingSwipe = true }
        let consume = swallowingSwipe
        if phase == 4 || phase == 8 { swallowingSwipe = false }
        return consume
    }
}

/// A single foreground performance owns both the window lock and the tap.
/// The callback runs on the main loop alongside focus changes and teardown.
@MainActor final class GestureLock {
    private weak var window: NSWindow?
    private var wasMovable = false
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var gestures = PerformanceGestures()
    private(set) var status: GestureLockStatus = .idle {
        didSet { if status != oldValue { onChange(status) } }
    }
    var onChange: (GestureLockStatus) -> Void = { _ in }
    var canFilter: () -> Bool = { false }

    func begin(in window: NSWindow, trusted: Bool = AXIsProcessTrusted()) {
        if self.window === window { return }
        end()
        self.window = window
        wasMovable = window.isMovable
        window.isMovable = false
        guard trusted else {
            status = .needsAccess
            return
        }
        guard
            let port = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: PerformanceGestures.mask,
                callback: { _, type, event, context in
                    guard let context else { return Unmanaged.passUnretained(event) }
                    return MainActor.assumeIsolated {
                        let owner = Unmanaged<GestureLock>.fromOpaque(context).takeUnretainedValue()
                        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                            owner.disabled(timeout: type == .tapDisabledByTimeout)
                            return nil
                        }
                        if owner.status == .active, owner.canFilter(), owner.gestures.consumes(event) {
                            return nil
                        }
                        return Unmanaged.passUnretained(event)
                    }
                }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        else {
            status = .unavailable
            return
        }
        guard let runSource = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            CFMachPortInvalidate(port)
            status = .unavailable
            return
        }
        tap = port
        source = runSource
        CFRunLoopAddSource(CFRunLoopGetMain(), runSource, .commonModes)
        enable(port)
    }

    private func enable(_ port: CFMachPort) {
        CGEvent.tapEnable(tap: port, enable: true)
        if CGEvent.tapIsEnabled(tap: port) {
            status = .active
        } else {
            removeTap()
            status = .unavailable
        }
    }

    private func disabled(timeout: Bool) {
        gestures = PerformanceGestures()
        status = .unavailable
        guard timeout, let tap, canFilter(), AXIsProcessTrusted() else {
            removeTap()
            return
        }
        enable(tap)
    }

    private func removeTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        gestures = PerformanceGestures()
    }

    func end() {
        removeTap()
        window?.isMovable = wasMovable
        window = nil
        status = .idle
    }

    static func setupAlert(trusted: Bool, beforePlaying: Bool) -> NSAlert {
        let alert = NSAlert()
        if trusted {
            alert.messageText = "Gesture Lock has access"
            alert.informativeText = """
                Look for the checked shield in Perform. InstruPad filters desktop swipes and pinches while you play. \
                Press Return or Esc, or switch apps, to release the lock. \
                If you see a warning shield, re-enter Perform to retry.
                """
            alert.addButton(withTitle: "Done")
            return alert
        }
        alert.messageText = "Keep swipes from switching desktops"
        alert.informativeText = """
            Gesture Lock uses Accessibility access to block desktop swipes, Mission Control and Show Desktop \
            while you play. It releases when you leave Perform or switch apps.

            Turn on InstruPad in Accessibility, then come back and press Return. \
            You can also set this up later in … → Gesture Lock.
            """
        alert.addButton(withTitle: "Set Up Gesture Lock…")
        if beforePlaying { alert.addButton(withTitle: "Play Without Lock") }
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        return alert
    }

    deinit {
        if let tap { CFMachPortInvalidate(tap) }
    }
}
#endif
