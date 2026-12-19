import AppKit
import os

/// The sensor's fitted ellipse, before normalizing the area. The angle is
/// in radians in pad coordinates. A half turn describes the same ellipse.
struct ContactFootprint: Sendable, Codable, Equatable {
    let major, minor, angle: Double
}

/// Positions are absolute on the physical surface. Origin is the lower left.
struct PadFinger: Equatable, Sendable {
    let id: Int
    let x, y: Double
    var pressure: Double
    /// Normalized contact footprint, zero when unavailable. A wide contact
    /// can be a thumb or a flattened finger, so this isn't a palm classifier.
    var area = 0.0
    /// Signed pad widths and heights per second. Positive Y points up.
    var velocityX = 0.0, velocityY = 0.0
    /// Shared AppKit pressure after the first click. A deep click latches 1.
    var deepPress = 0.0
    var timestamp = 0.0  // Seconds on the system uptime clock.
    var pressureStage = 0
    /// Deferred until the hand has identified which contact made the click.
    var clickBoost = 0.0
    /// Keep the original load only when timbre and pulse detection have
    /// expanded the pressure. Unmodified contact samples stay identical.
    var unexpandedLoad: Double?
    var load: Double { unexpandedLoad ?? pressure }
    /// Only available with a valid ellipse from the enhanced input stream.
    var footprint: ContactFootprint? = nil

    func routingClick(to owner: Int?) -> Self {
        var finger = self
        finger.clickBoost = 0
        if id != owner {
            finger.pressureStage = 0
            finger.deepPress = 0
        } else if clickBoost > 0 {
            finger.pressure += (1 - pressure) * clickBoost
            if let unexpandedLoad {
                finger.unexpandedLoad = unexpandedLoad + (1 - unexpandedLoad) * clickBoost
            }
        }
        return finger
    }
}

/// Install above the content, covering the window. Only the key, full-screen
/// performance window can play contacts. Keyboard handling stays with the app.
final class TrackpadView: NSView {
    var onFrame: (([PadFinger]) -> Void)?
    var onSuspend: (() -> Void)?
    /// Set before capture. Called serially on the producing thread. Enqueue
    /// the frame and return without touching AppKit or reentering this view.
    @MainActor var onSensorFrame: SensorRelay.Sink?
    var isPlaying = false {
        didSet { if isPlaying != oldValue { updateCapture() } }
    }

    #if APP_STORE
    // Hit-test only our own window. The pointer and desktop gestures stay
    // under system control, and AppKit is the only source of contacts.
    private var isCapturing = false
    #else
    private var cursor: CapturedCursor?
    private var isCapturing: Bool { cursor != nil }
    private var raw: RawTrackpad?
    private var fallback: DispatchWorkItem?
    var onRawInputChanged: (Bool) -> Void = { _ in }
    let gestureLock = GestureLock()
    var useRawInput = true {
        didSet {
            if oldValue != useRawInput, isCapturing {
                clear()
                selectSource()
            }
        }
    }
    private(set) var usingRawInput = false {
        didSet { if usingRawInput != oldValue { onRawInputChanged(usingRawInput) } }
    }
    #endif

    private var leavingFullScreen = false
    private var screenAsleep = false
    private var sessionSuspended = false
    private var identities: [Int: NSObjectProtocol] = [:]
    private var nextID = 0
    private var positions: [PadFinger] = []
    private var appKit = PadExpression(enhanced: false)
    private var lastFrame: [PadFinger] = []

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        center.removeObserver(self)
        workspace.removeObserver(self)
        releaseCapture()
        guard let window else { return }
        #if !APP_STORE
        gestureLock.canFilter = { [weak self] in self?.captureEligible == true }
        #endif
        allowedTouchTypes = [.indirect]
        wantsRestingTouches = true
        pressureConfiguration = NSPressureConfiguration(pressureBehavior: .primaryDeepDrag)
        leavingFullScreen = false
        for name in [
            NSWindow.didBecomeKeyNotification, NSWindow.didEnterFullScreenNotification,
            NSWindow.didChangeOcclusionStateNotification, NSWindow.didEndSheetNotification,
        ] {
            center.addObserver(self, selector: #selector(resume(_:)), name: name, object: window)
        }
        for name in [
            NSWindow.willExitFullScreenNotification, NSWindow.didResignKeyNotification,
            NSWindow.willCloseNotification,
        ] {
            center.addObserver(self, selector: #selector(suspend(_:)), name: name, object: window)
        }
        center.addObserver(
            self, selector: #selector(resume(_:)), name: NSApplication.didBecomeActiveNotification, object: NSApp)
        for name in [NSApplication.willResignActiveNotification, NSApplication.willTerminateNotification] {
            center.addObserver(self, selector: #selector(suspend(_:)), name: name, object: NSApp)
        }
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(self, selector: #selector(suspend(_:)), name: name, object: nil)
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(resume(_:)), name: name, object: nil)
        }
        updateCapture()
    }

    @objc private func resume(_ notification: Notification) {
        if notification.name == NSWindow.didEnterFullScreenNotification {
            leavingFullScreen = false
        }
        if notification.name == NSWorkspace.screensDidWakeNotification { screenAsleep = false }
        if notification.name == NSWorkspace.sessionDidBecomeActiveNotification { sessionSuspended = false }
        updateCapture()
    }

    @objc private func suspend(_ notification: Notification) {
        if notification.name == NSWindow.willExitFullScreenNotification { leavingFullScreen = true }
        if notification.name == NSWorkspace.screensDidSleepNotification { screenAsleep = true }
        if notification.name == NSWorkspace.sessionDidResignActiveNotification { sessionSuspended = true }
        releaseCapture()
        // Latch deliberately ignores an ordinary empty contact frame.
        if screenAsleep || sessionSuspended { onSuspend?() }
    }

    private var captureEligible: Bool {
        guard let window else { return false }
        return isPlaying && !leavingFullScreen && !screenAsleep && !sessionSuspended
            && window.isKeyWindow && NSApp.isActive && window.attachedSheet == nil
            && window.styleMask.contains(.fullScreen) && window.occlusionState.contains(.visible)
    }

    private func updateCapture() {
        guard captureEligible else { return releaseCapture() }
        #if APP_STORE
        isCapturing = true
        #else
        guard !isCapturing, let window else { return }
        gestureLock.begin(in: window)
        cursor = CapturedCursor(window)
        selectSource()
        #endif
    }

    #if !APP_STORE
    private func selectSource() {
        raw?.disconnect()
        raw = nil
        if useRawInput {
            raw = RawTrackpad(sensor: onSensorFrame, observeFrames: onFrame != nil) { [weak self] frame in
                guard let self, usingRawInput else { return }
                guard let frame else { return useAppKit() }
                publish(frame)
            }
        }
        usingRawInput = raw != nil
    }
    #endif

    private func releaseCapture() {
        #if APP_STORE
        isCapturing = false
        #else
        gestureLock.end()
        raw?.disconnect()
        raw = nil
        cursor = nil
        usingRawInput = false
        #endif
        clear()
    }

    private func clear() {
        #if !APP_STORE
        cancelFallback()
        #endif
        identities.removeAll()
        positions.removeAll()
        if appKit.hasContacts { onSensorFrame?([]) }
        appKit = PadExpression(enhanced: false)
        publish([])
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        isCapturing ? super.hitTest(point) : nil
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { setForce(stage: 0, value: 0, time: event.timestamp) }

    #if !APP_STORE
    // Only a captured view participates in hit testing. End the gesture
    // responder chain here even when the optional session tap is unavailable.
    override func beginGesture(with event: NSEvent) {}
    override func endGesture(with event: NSEvent) {}
    override func swipe(with event: NSEvent) {}
    override func magnify(with event: NSEvent) {}
    override func rotate(with event: NSEvent) {}
    override func smartMagnify(with event: NSEvent) {}
    override func quickLook(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func rightMouseUp(with event: NSEvent) {}
    override func otherMouseDown(with event: NSEvent) {}
    override func otherMouseUp(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}
    #endif

    override func touchesBegan(with event: NSEvent) { readTouches(event) }
    override func touchesMoved(with event: NSEvent) { readTouches(event) }
    override func touchesEnded(with event: NSEvent) { readTouches(event) }
    override func touchesCancelled(with event: NSEvent) {
        identities.removeAll()
        positions.removeAll()
        // AppKit can cancel its touch gesture mid-drag. Pressure is a
        // separate stream, ending on stage 0, mouse-up or the last lift.
        checkSource()
    }

    private func readTouches(_ event: NSEvent) {
        guard isCapturing else { return }
        let touches = event.touches(matching: .touching, in: self)
        var current: [Int: NSObjectProtocol] = [:]
        positions = touches.compactMap { touch in
            let point = touch.normalizedPosition
            guard point.x.isFinite, point.y.isFinite else { return nil }
            // NSTouch objects change every frame. Their identities compare by value.
            let id: Int
            if let match = identities.first(where: { $0.value.isEqual(touch.identity) }) {
                id = match.key
            } else {
                nextID += 1
                id = nextID
            }
            current[id] = touch.identity
            // NSTouch has no per-finger pressure. Leave room above a light
            // starting touch for the separate, shared Force Touch stream.
            return PadFinger(id: id, x: unit(point.x), y: unit(point.y), pressure: 0.3, timestamp: event.timestamp)
        }
        identities = current
        checkSource()
    }

    private func checkSource() {
        #if APP_STORE
        publishAppKit()
        #else
        guard let raw else { return publishAppKit() }
        // A registered device may be silent, e.g. if using an external pad,
        // or disappear before reporting the last lift. Give the sensor
        // callback a few frames to catch up, then switch to the public API.
        let status = raw.status
        let appKitHasContacts = !positions.isEmpty
        if appKitHasContacts == status.hasContacts {
            cancelFallback()
        } else if fallback == nil {
            let work = DispatchWorkItem { [weak self] in
                guard let self, let raw = self.raw else { return }
                fallback = nil
                let latest = raw.status
                // Some systems cancel the AppKit gesture while sensor frames
                // continue. Don't interrupt the live chord in that case.
                let stillDisagrees = !positions.isEmpty != latest.hasContacts
                if stillDisagrees,
                    !latest.hasContacts || latest.sequence == status.sequence
                {
                    useAppKit()
                }
            }
            fallback = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.045, execute: work)
        }
        #endif
    }

    #if !APP_STORE
    private func cancelFallback() {
        fallback?.cancel()
        fallback = nil
    }

    private func useAppKit() {
        cancelFallback()
        raw?.disconnect()
        raw = nil
        usingRawInput = false
        publish([])
        publishAppKit()
    }
    #endif

    override func pressureChange(with event: NSEvent) {
        setForce(stage: event.stage, value: Double(event.pressure), time: event.timestamp)
    }

    private func setForce(stage: Int, value: Double, time: Double) {
        guard isCapturing, value.isFinite else { return }
        // Keep the current stage through a handoff from a silent raw device.
        let frame = appKit.pressure(stage: stage, value: value, time: time)
        #if !APP_STORE
        if let raw {
            raw.pressure(stage: stage, value: value, time: time)
            return
        }
        #endif
        if let frame { publishAppKitFrame(frame) }
    }

    private func publishAppKit() {
        if let frame = appKit.update(positions) { publishAppKitFrame(frame) }
    }

    private func publishAppKitFrame(_ frame: [PadFinger]) {
        guard frame != lastFrame else { return }
        onSensorFrame?(frame)
        publish(frame)
    }

    private func publish(_ frame: [PadFinger]) {
        guard frame != lastFrame else { return }
        lastFrame = frame
        onFrame?(frame)
    }
}

/// Retain unmodified samples separately from shared pressure. This prevents
/// repeated clicks from compounding the intensity or resetting motion history.
struct PadExpression: Sendable {
    private let enhanced: Bool
    private var samples: [PadFinger] = []
    private var attacks: [Int: Double] = [:]
    private var time = 0.0
    private var stage = 0
    private var deep = 0.0
    var hasContacts: Bool { !samples.isEmpty }

    init(enhanced: Bool) { self.enhanced = enhanced }

    mutating func update(_ frame: [PadFinger]) -> [PadFinger]? {
        guard let first = frame.first else {
            let ended = hasContacts
            self = PadExpression(enhanced: enhanced)
            return ended ? [] : nil
        }
        var ordered = frame.sorted { $0.id < $1.id }
        if enhanced, !ordered.elementsEqual(samples, by: { $0.id == $1.id }) {
            attacks = ordered.reduce(into: [:]) { next, finger in
                next[finger.id] = attacks[finger.id] ?? finger.pressure
            }
        }
        for i in ordered.indices {
            let current = ordered[i]
            guard let old = samples.first(where: { $0.id == current.id }) else { continue }
            let dt = current.timestamp - old.timestamp
            guard (0.0005...0.20).contains(dt) else { continue }
            // A device's velocity can lag its position around a reversal.
            // Use exactly one interval of position data once we have two
            // samples. Interleaved click events never shorten this interval.
            ordered[i].velocityX = min(24, max(-24, (current.x - old.x) / dt))
            ordered[i].velocityY = min(24, max(-24, (current.y - old.y) / dt))
        }
        samples = ordered
        return express(at: first.timestamp)
    }

    mutating func pressure(stage newStage: Int, value: Double, time: Double) -> [PadFinger]? {
        guard value.isFinite else { return nil }
        // Pressure resets at the stage boundary. Preserve the stage-1 curve
        // and treat stage 2 as a held accent, including during a drag.
        let next = newStage >= 2 ? 1 : (newStage == 1 ? unit(value) : 0)
        guard newStage != stage || deep != next else { return nil }
        deep = next
        stage = newStage
        return hasContacts ? express(at: time) : nil
    }

    private mutating func express(at timestamp: Double) -> [PadFinger] {
        time = max(time, timestamp)
        var output = samples
        // Shared pressure is the primary controller for NSTouch. With raw
        // input, keep most of each finger's own range even during a click.
        let boost = enhanced ? 0.24 * deep : deep * (1.25 - 0.25 * deep)
        for i in output.indices {
            let base = samples[i]
            var z = base.pressure
            if let attack = attacks[base.id] {
                // Expand subtle changes around this finger's initial load.
                // Fixed reference, no following envelope or time averaging:
                // a held level stays put and the release follows immediately.
                let delta = z - attack
                z += 0.44 * z * (1 - z) * delta / (0.09 + abs(delta))
            }
            output[i].pressure = z
            if z != base.pressure { output[i].unexpandedLoad = base.pressure }
            output[i].clickBoost = boost
            output[i].deepPress = deep
            output[i].pressureStage = stage
            output[i].timestamp = time
            if time - base.timestamp > 0.010 {
                output[i].velocityX = 0
                output[i].velocityY = 0
            }
        }
        return output
    }
}

/// A single, short producer-side critical section orders the hardware and
/// AppKit pressure streams with teardown. No audio callback acquires this lock.
final class SensorRelay: Sendable {
    typealias Sink = @Sendable ([PadFinger]) -> Void
    typealias Observer = @Sendable ([PadFinger]?) -> Void

    private struct Session: Sendable {
        var token = 0
        var sensor: Sink?
        var observer: Observer?
        var expression = PadExpression(enhanced: true)
        var sequence = 0

        func deliver(_ frame: [PadFinger]) {
            sensor?(frame)
            observer?(frame)
        }

        mutating func close() {
            if expression.hasContacts { deliver([]) }
            self = Session()
        }
    }
    private let gate = OSAllocatedUnfairLock(initialState: Session())

    func begin(token: Int, sensor: Sink?, observer: Observer?) {
        gate.withLock { session in
            session.close()
            session = Session(token: token, sensor: sensor, observer: observer)
        }
    }

    func end(token: Int) {
        gate.withLock { session in
            guard session.token == token else { return }
            session.close()
        }
    }

    func receive(_ frame: [PadFinger]?, token: Int) {
        gate.withLock { session in
            guard session.token == token, token != 0 else { return }
            guard let frame else {
                let observer = session.observer
                session.close()
                observer?(nil)
                return
            }
            session.sequence &+= 1
            if let output = session.expression.update(frame) { session.deliver(output) }
        }
    }

    func pressure(token: Int, stage: Int, value: Double, time: Double) {
        gate.withLock { session in
            guard session.token == token else { return }
            if let output = session.expression.pressure(stage: stage, value: value, time: time) {
                session.deliver(output)
            }
        }
    }

    var status: (hasContacts: Bool, sequence: Int) {
        gate.withLock { ($0.expression.hasContacts, $0.sequence) }
    }
}

#if !APP_STORE
/// Pointer capture works independently of permission to filter Dock swipes.
private final class CapturedCursor {
    private let detached: Bool
    private let hidden: Bool
    private var restore: CGPoint?

    @MainActor init(_ window: NSWindow) {
        let point = NSEvent.mouseLocation
        detached = CGAssociateMouseAndMouseCursorPosition(0) == .success
        hidden = detached && CGDisplayHideCursor(kCGNullDirectDisplay) == .success
        // The first AppKit contact is routed to the view under the cursor.
        // Avoid menu bar, hot corners, title bar and neighboring displays.
        if detached, let top = NSScreen.screens.first?.frame.maxY,
            !window.frame.insetBy(dx: 64, dy: 64).contains(point)
        {
            restore = CGPoint(x: point.x, y: top - point.y)
            CGWarpMouseCursorPosition(CGPoint(x: window.frame.midX, y: top - window.frame.midY))
        }
    }

    deinit {
        if let restore { CGWarpMouseCursorPosition(restore) }
        if detached { CGAssociateMouseAndMouseCursorPosition(1) }
        if hidden { CGDisplayShowCursor(kCGNullDirectDisplay) }
    }
}

// Optional, undocumented macOS sensor path. Resolve lazily, never at launch.
// The app also works with this disabled or with no compatible device.
private typealias Device = UnsafeMutableRawPointer
private typealias FrameCallback =
    @convention(c) (Device?, UnsafeRawPointer?, Int32, Double, Int32, UnsafeRawPointer?) -> Int32

private final class RawTrackpad {
    static let relay = SensorRelay()
    @MainActor private static weak var receiver: RawTrackpad?
    @MainActor private static var generation = 0
    @MainActor private static let framework = dlopen(
        "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY | RTLD_LOCAL)
    private let device: Device
    private let token: Int
    private let callback: ([PadFinger]?) -> Void
    private let stop: @convention(c) (Device) -> Int32
    private let unregister: @convention(c) (Device, FrameCallback) -> Void
    private let release: @convention(c) (Device) -> Void

    @MainActor init?(
        sensor: SensorRelay.Sink?, observeFrames: Bool,
        _ callback: @escaping ([PadFinger]?) -> Void
    ) {
        guard Self.receiver == nil, let library = Self.framework,
            let create = dlsym(library, "MTDeviceCreateDefault"),
            let start = dlsym(library, "MTDeviceStart"),
            let stop = dlsym(library, "MTDeviceStop"),
            let add = dlsym(library, "MTRegisterContactFrameCallbackWithRefcon"),
            let remove = dlsym(library, "MTUnregisterContactFrameCallback"),
            let release = dlsym(library, "MTDeviceRelease"),
            let device = unsafeBitCast(create, to: (@convention(c) () -> Device?).self)()
        else { return nil }
        self.device = device
        self.callback = callback
        self.stop = unsafeBitCast(stop, to: (@convention(c) (Device) -> Int32).self)
        self.unregister = unsafeBitCast(remove, to: (@convention(c) (Device, FrameCallback) -> Void).self)
        self.release = unsafeBitCast(release, to: (@convention(c) (Device) -> Void).self)
        let register = unsafeBitCast(
            add, to: (@convention(c) (Device, FrameCallback, UnsafeRawPointer?) -> Void).self)
        let begin = unsafeBitCast(start, to: (@convention(c) (Device, Int32) -> Int32).self)
        // Only a generation number crosses threads. Queued callbacks never
        // dereference a released object or feed notes to a later performance.
        Self.generation += 1
        let key = Self.generation
        self.token = key
        Self.receiver = self
        Self.relay.begin(token: key, sensor: sensor) { frame in
            guard observeFrames || frame == nil else { return }
            DispatchQueue.main.async {
                if let receiver = RawTrackpad.receiver, receiver.token == key {
                    receiver.callback(frame)
                }
            }
        }
        register(device, readContacts, UnsafeRawPointer(bitPattern: key))
        guard begin(device, 0) == 0 else { return nil }
    }

    var status: (hasContacts: Bool, sequence: Int) { Self.relay.status }

    func pressure(stage: Int, value: Double, time: Double) {
        Self.relay.pressure(token: token, stage: stage, value: value, time: time)
    }

    func disconnect() {
        Self.relay.end(token: token)
    }

    deinit {
        disconnect()
        unregister(device, readContacts)
        _ = stop(device)
        release(device)
    }
}

private let readContacts: FrameCallback = { _, data, count, timestamp, _, context in
    let token = Int(bitPattern: context)
    let now = ProcessInfo.processInfo.systemUptime
    let time = abs(timestamp - now) < 0.25 ? timestamp : now
    let frame = decodeContacts(data, count: Int(count), timestamp: time)
    RawTrackpad.relay.receive(frame, token: token)
    return 0  // Observe, never claim the system gesture.
}

/// Copy only the fields needed for music, while the buffer is valid.
/// nil signals an unexpected layout to the main thread for AppKit fallback.
/// Layout reference: Kyome22/OpenMultitouchSupport, OpenMTInternal.h.
/// In the 96-byte record, +48 and +52 are Float capacitance and pressure.
/// +56, +60 and +64 hold the angle and lengths of the two ellipse axes.
/// +92 is capacitance density, not force. No physical force unit is assumed.
func decodeContacts(_ data: UnsafeRawPointer?, count: Int, timestamp: Double = 0) -> [PadFinger]? {
    if count == 0 { return [] }
    guard let data, (1...16).contains(count) else { return nil }
    var frame: [PadFinger] = []
    frame.reserveCapacity(count)
    for index in 0..<count {
        let row = data.advanced(by: 96 * index)
        func scalar(_ offset: Int) -> Double {
            Double(row.loadUnaligned(fromByteOffset: offset, as: Float.self))
        }
        let state = row.loadUnaligned(fromByteOffset: 20, as: Int32.self)
        guard (0...7).contains(state) else { return nil }
        guard state == 3 || state == 4 else { continue }  // make or touch, ignore hover and lift
        let id = Int(row.loadUnaligned(fromByteOffset: 16, as: Int32.self))
        let x = scalar(32)
        let y = scalar(36)
        let size = scalar(48)
        let force = scalar(52)
        let angle = scalar(56)
        let major = scalar(60)
        let minor = scalar(64)
        guard (-0.1...1.1).contains(x), (-0.1...1.1).contains(y),
            size.isFinite, force.isFinite, !frame.contains(where: { $0.id == id })
        else { return nil }
        // A distinct footprint estimate leaves room for deliberate broad
        // contacts even when the cap sensor is already saturated on a finger.
        let axesValid = (1...100).contains(major) && (1...100).contains(minor)
        let area = axesValid ? unit(major * minor / 195) : unit(size / 2.15)
        // An unsupported ellipse must not drop this note or its neighbours.
        // Keep a valid area even if orientation alone is unavailable.
        let ellipse =
            axesValid && major >= minor && abs(angle) <= Double(2 * Float.pi)
            ? ContactFootprint(major: major, minor: minor, angle: angle) : nil
        // Capacitance is useful on pads with no force signal. Its response
        // is strongest in the fingertip range and bounded even on a thumb,
        // so a wide contact alone can never pin the force controller at 1.
        let footprint = max(0, (size - 0.1) / 0.5)
        let contact = size > 0 ? 1 - 1 / (1 + footprint * footprint) : area
        let floor = 0.07 + 0.40 * contact
        // A soft knee at 48 raw units gives pre-click changes room while
        // keeping stronger presses distinct. There is no fixed force ceiling.
        let load = max(0, force)
        let strength = floor + (1 - floor) * (load / (48 + load))
        func velocity(_ offset: Int) -> Double {
            let v = scalar(offset)
            return abs(v) <= 24 ? v : 0
        }
        let rowTime = row.loadUnaligned(fromByteOffset: 8, as: Double.self)
        let time = timestamp > 0 && timestamp.isFinite ? timestamp : rowTime
        frame.append(
            PadFinger(
                id: id, x: unit(x), y: unit(y), pressure: strength, area: area,
                velocityX: velocity(40), velocityY: velocity(44),
                timestamp: time > 0 && time.isFinite ? time : ProcessInfo.processInfo.systemUptime,
                footprint: ellipse))
    }
    return frame
}
#endif
