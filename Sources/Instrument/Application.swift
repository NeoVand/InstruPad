import AppKit
import SwiftUI

@main struct InstruPad {
    static func main() throws {
        #if !APP_STORE
        // This short-lived helper has no window, audio device or session.
        // Wait for the old process to finish saving before opening the app.
        let args = CommandLine.arguments
        if args.count == 3, args[1] == "--relaunch-after", let parent = Int32(args[2]) {
            let deadline = ProcessInfo.processInfo.systemUptime + 15
            while getppid() == parent {
                guard ProcessInfo.processInfo.systemUptime < deadline else { return }
                Thread.sleep(forTimeInterval: 0.05)
            }
            try Process.run(URL(fileURLWithPath: "/usr/bin/open"), arguments: [Bundle.main.bundlePath])
            return
        }
        if CommandLine.arguments.contains("--measure") {
            try TimingProbe.run()
            return
        }
        if let index = args.firstIndex(of: "--render-band"), index + 1 < args.count {
            func value(_ key: String) -> String? {
                guard let i = args.firstIndex(of: key), i + 1 < args.count else { return nil }
                return args[i + 1]
            }
            let voice = FlowVoice(rawValue: value("--voice") ?? "") ?? .drums
            let style = FlowStyle(rawValue: value("--style") ?? "") ?? .ripple
            let mix = unit(Double(value("--mix") ?? "") ?? 0.60)
            let score = EnsembleStudy.score(voice: voice, style: style, mix: mix, chords: args.contains("--chords"))
            var controls = Scene.silk.parameters(bpm: EnsembleStudy.bpm, volume: 0.82)
            controls.duet = Float(mix)
            if let level = value("--chord-mix").flatMap(Double.init) { controls.chords = Float(unit(level)) }
            if args.contains("--notes") {
                for e in score where e.kind == .on {
                    print(String(format: "%.2f", e.beat), e.hit.flowPart?.rawValue ?? "human",
                          e.hit.layers.first?.name ?? "", noteName(Int(e.hit.pitch)))
                }
            }
            let events = args.contains("--solo") ? score.filter { $0.hit.flowPart != nil } : score
            try Bounce.write(events, beats: EnsembleStudy.beats, bpm: EnsembleStudy.bpm, parameters: controls,
                             to: URL(fileURLWithPath: args[index + 1]))
            return
        }
        if let index = args.firstIndex(of: "--render-depth"), index + 1 < args.count {
            let scene = args.contains("--piano") ? Scene.stillwater : args.contains("--undertow") ? .undertow : .silk
            try DepthStudy.render(scene: scene, steps: args.contains("--steps"),
                                  to: URL(fileURLWithPath: args[index + 1]))
            return
        }
        if let index = args.firstIndex(of: "--render-duet"), index + 1 < args.count {
            let piano = args.contains("--piano")
            let score = Bounce.duetStudy(
                bypass: args.contains("--bypass"), piano: piano, follow: args.contains("--follow"))
            let scene = piano ? Scene.stillwater : (Scene.library.first { $0.name == "Rosin & Air" } ?? .undertow)
            if args.contains("--notes") {
                for event in score where event.kind == .on {
                    let hit = event.hit
                    let label = hit.flowPart?.rawValue ?? "lead"
                    print(String(format: "%.2f", event.beat), label, noteName(Int(hit.pitch)), hit.layers[0].gain)
                }
            }
            try Bounce.write(score, beats: 32, bpm: 92, parameters: scene.parameters(bpm: 92, volume: 0.80),
                             to: URL(fileURLWithPath: args[index + 1]))
            return
        }
        if let index = args.firstIndex(of: "--render-sea-glass"), index + 1 < args.count {
            try Bounce.write(
                Bounce.seaGlassStudy(), beats: 16, bpm: 96,
                parameters: Scene.seaGlass.parameters(bpm: 96, volume: 0.72),
                to: URL(fileURLWithPath: args[index + 1]))
            return
        }
        if let index = args.firstIndex(of: "--render-phrasing"), index + 1 < args.count {
            let score = Bounce.phrasingStudy(legacy: args.contains("--bypass"))
            var controls = Scene.undertow.parameters(bpm: 96, volume: 0.72)
            controls.delay = 0.10
            controls.reverb = 0.29
            try Bounce.write(score, beats: 24, bpm: 96, parameters: controls, to: URL(fileURLWithPath: args[index + 1]))
            return
        }
        if let index = args.firstIndex(of: "--render-aftertouch"), index + 1 < args.count {
            try Bounce.write(
                Bounce.aftertouchStudy(depth: args.contains("--bypass") ? 0 : 1), beats: 16, bpm: 80,
                parameters: Scene.undertow.parameters(bpm: 80, volume: 0.66),
                to: URL(fileURLWithPath: args[index + 1]))
            return
        }
        if let index = CommandLine.arguments.firstIndex(of: "--render-expression"),
            index + 1 < CommandLine.arguments.count
        {
            try Bounce.write(
                Bounce.expressionStudy(), beats: 16, bpm: 84,
                parameters: Scene.undertow.parameters(bpm: 84, volume: 0.74),
                to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
            return
        }
        if let index = CommandLine.arguments.firstIndex(of: "--render-neural"),
            index + 1 < CommandLine.arguments.count
        {
            let depth = CommandLine.arguments.contains("--bypass") ? 0.0 : 0.90
            try Bounce.write(
                Bounce.undertow(depth: depth), beats: 16, bpm: 96,
                parameters: Scene.undertow.parameters(bpm: 96, volume: 0.74),
                to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
            return
        }
        if let index = CommandLine.arguments.firstIndex(of: "--render-demo"),
            index + 1 < CommandLine.arguments.count
        {
            try Bounce.write(
                Bounce.demo, beats: 16, bpm: 96,
                parameters: Scene.library[0].parameters(bpm: 96, volume: 0.74),
                to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
            return
        }
        #endif
        let app = NSApplication.shared
        let delegate = Application()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

/// AppKit can ask again during a modal alert or while closing the last window.
/// Only an approved exit consumes the request. A cancelled exit can be retried.
final class QuitRequest {
    enum Choice { case retry, cancel, discard }
    private(set) var checking = false
    private(set) var approved = false

    func approve(filesBusy: Bool, save: () -> String?, ask: (String) -> Choice,
                 relaunch: (() throws -> Void)? = nil) throws -> Bool {
        if approved { return true }
        guard !checking, !filesBusy else { return false }
        checking = true
        defer { checking = false }
        saving: while let issue = save() {
            switch ask(issue) {
            case .retry: continue
            case .cancel: return false
            case .discard: break saving
            }
        }
        try relaunch?()
        approved = true
        return true
    }
}

final class Application: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    let studio = Studio()
    private var window: NSWindow!
    private var monitor: Any?
    private let pad = TrackpadView()
    private let quit = QuitRequest()
    private var relaunch: (() throws -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        let width = max(990, min(1680, screen.width - 44))
        let height = max(620, min(screen.height - 32, width * 0.65))
        let rect = NSRect(x: 0, y: 0, width: width, height: height)
        let style: NSWindow.StyleMask = [.titled, .resizable, .miniaturizable, .closable, .fullSizeContentView]
        window = NSWindow(contentRect: rect, styleMask: style, backing: .buffered, defer: false)
        window.title = "InstruPad"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.fullScreenPrimary]
        window.delegate = self
        window.appearance = NSAppearance(named: .darkAqua)
        let content = NSView(frame: rect)
        window.contentView = content
        studio.window = window
        studio.pad = pad
        studio.load()
        #if !APP_STORE
        if CommandLine.arguments.contains("--octave-split") { studio.splitOctaves = true }
        if CommandLine.arguments.contains("--silk") {
            studio.select(.silk)
            studio.flow.enabled = false
            studio.showingDuet = false
        }
        if CommandLine.arguments.contains("--stillwater") {
            studio.select(.stillwater)
        }
        if CommandLine.arguments.contains("--duet") {
            if let i = CommandLine.arguments.firstIndex(of: "--voice"), i + 1 < CommandLine.arguments.count,
                let voice = FlowVoice(rawValue: CommandLine.arguments[i + 1]) { studio.flow.voice = voice }
            studio.flow.enabled = true
            studio.showingDuet = true
        }
        #endif
        let deck = NSHostingView(rootView: Deck(s: studio))
        deck.sizingOptions = []
        for view in [deck, pad] as [NSView] {
            view.frame = content.bounds
            view.autoresizingMask = [.width, .height]
            content.addSubview(view)
        }
        pad.onSuspend = { [weak self] in self?.studio.release() }
        pad.onSensorFrame = { [weak player = studio.player] in player?.submit($0) }
        #if !APP_STORE
        pad.onRawInputChanged = { [weak self] in self?.studio.rawActive = $0 }
        pad.gestureLock.onChange = { [weak self] in self?.studio.gestureStatus = $0 }
        #endif
        window.minSize = NSSize(width: 990, height: 620)
        window.center()
        refreshGeometry()
        configureMenu()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] e in
            self?.handle(e) == true ? nil : e
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        studio.audio.start()
        studio.prepareTimbres()
    }

    private func configureMenu() {
        let bar = NSMenu()
        func submenu(_ name: String) -> NSMenu {
            let item = NSMenuItem()
            let menu = NSMenu(title: name)
            bar.addItem(item)
            item.submenu = menu
            return menu
        }
        let app = submenu("InstruPad")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        app.addItem(
            withTitle: "About InstruPad \(version)",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: "")
        #if APP_STORE
        app.addItem(withTitle: "Privacy Policy…", action: #selector(privacyPolicy), keyEquivalent: "").target = self
        #endif
        app.addItem(.separator())
        app.addItem(withTitle: "Hide InstruPad", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        #if !APP_STORE
        app.addItem(withTitle: "Restart InstruPad", action: #selector(restart), keyEquivalent: "r").target = self
        #endif
        app.addItem(withTitle: "Quit InstruPad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = submenu("File")
        file.addItem(withTitle: "Open Performance…", action: #selector(openPerformance), keyEquivalent: "o").target = self
        file.addItem(withTitle: "Save Performance As…", action: #selector(savePerformance), keyEquivalent: "s").target = self
        file.addItem(withTitle: "Swap with Previous Performance", action: #selector(swapPerformance), keyEquivalent: "").target = self
        file.addItem(withTitle: "Open Safety Copy…", action: #selector(openSafetyCopy), keyEquivalent: "").target = self
        file.addItem(.separator())
        file.addItem(withTitle: "Mix Recorded Takes", action: #selector(takeMixer), keyEquivalent: "t").target = self
        file.addItem(withTitle: "Export loop as WAV…", action: #selector(export), keyEquivalent: "e").target = self
        let midi = file.addItem(withTitle: "Export MIDI…", action: #selector(exportMIDI), keyEquivalent: "e")
        midi.keyEquivalentModifierMask = [.command, .shift]
        midi.target = self
        file.addItem(.separator())
        file.addItem(withTitle: "Undo last take", action: #selector(undo), keyEquivalent: "z").target = self
        let redo = file.addItem(withTitle: "Redo take", action: #selector(redo), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        redo.target = self
        file.addItem(.separator())
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let view = submenu("View")
        view.addItem(
            withTitle: "Toggle Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f"
        ).keyEquivalentModifierMask = [.command, .control]
        let help = submenu("Help")
        help.addItem(withTitle: "Keyboard map", action: #selector(keys), keyEquivalent: "/")
            .keyEquivalentModifierMask = []
        help.items.last?.target = self
        help.addItem(withTitle: "How to play", action: #selector(guide), keyEquivalent: "/").target = self
        NSApp.mainMenu = bar
    }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let available = window?.attachedSheet == nil && !(NSApp.keyWindow?.firstResponder is NSTextView)
        switch item.action {
        case #selector(undo): return available && studio.loop.canUndo
        case #selector(redo): return available && studio.loop.canRedo
        case #selector(openPerformance), #selector(savePerformance): return available && studio.canTransfer
        case #selector(swapPerformance): return available && studio.canTransfer && studio.previousPerformance != nil
        case #selector(openSafetyCopy): return available && studio.canTransfer && studio.hasSafetyCopy
        case #selector(takeMixer): return available && studio.loop.count > 0
        case #selector(export), #selector(exportMIDI): return available && studio.loop.count > 0 && studio.canTransfer
        default: return true
        }
    }
    @MainActor @objc private func openPerformance() { studio.openPerformance() }
    @MainActor @objc private func savePerformance() { studio.savePerformance() }
    @MainActor @objc private func swapPerformance() { studio.swapPerformance() }
    @MainActor @objc private func openSafetyCopy() { studio.openSafetyCopy() }
    @objc private func undo() { studio.loop.undo() }
    @objc private func redo() { studio.loop.redo() }
    @objc private func takeMixer() { studio.toggleTakeMixer() }
    @objc private func export() { studio.export() }
    @MainActor @objc private func exportMIDI() { studio.exportMIDI() }
    @objc private func keys() { studio.showingKeys.toggle() }
    @objc private func guide() { studio.showGuide() }

    #if APP_STORE
    @MainActor @objc private func privacyPolicy() {
        guard window.attachedSheet == nil else { return }
        studio.capturing = false
        studio.release()
        let alert = NSAlert()
        alert.messageText = "InstruPad Privacy Policy"
        alert.informativeText = Bundle.main.url(forResource: "Privacy", withExtension: "txt")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            ?? "The bundled privacy policy could not be opened."
        alert.beginSheetModal(for: window)
    }
    #else
    @MainActor @objc private func restart() {
        guard relaunch == nil, !quit.checking, window.attachedSheet == nil else { return }
        guard let executable = Bundle.main.executableURL, Bundle.main.bundleURL.pathExtension == "app" else {
            studio.notice = "Launch InstruPad.app to use Restart."
            return
        }
        relaunch = {
            try Process.run(executable, arguments: ["--relaunch-after", String(getpid())])
        }
        // If termination returns, a later ordinary Quit must not restart.
        defer { relaunch = nil }
        NSApp.terminate(nil)
    }

    #endif

    @MainActor private func handle(_ event: NSEvent) -> Bool {
        guard NSApp.keyWindow === window, window.attachedSheet == nil, !(event.window?.firstResponder is NSTextView)
        else { return false }
        let code = event.keyCode
        let down = event.type == .keyDown
        studio.bendFree = event.modifierFlags.contains(.shift)
        if event.type == .flagsChanged { return false }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        if down, modifiers == .option, let i = PlayingKeys.chords.prefix(3).firstIndex(of: code) {
            if !event.isARepeat { studio.focusSynth(i) }
            return true
        }
        if down, modifiers == .option, code == 8 {
            if !event.isARepeat { studio.pressureFitCommand() }
            return true
        }
        if down, modifiers.isEmpty, studio.pressureFit?.phase == .comparing, [123, 124, 125].contains(code) {
            if !event.isARepeat {
                if code == 125 { studio.retryPressureFit() }
                else { studio.comparePressureFit(code == 124) }
            }
            return true
        }
        if down, modifiers == .option, code == 5 {
            if !event.isARepeat { studio.loop.togglePadGuide() }
            return true
        }
        if down, modifiers == .option, code == 1 {
            if !event.isARepeat { studio.toggleStrum() }
            return true
        }
        if down, modifiers == .option, code == 0 {
            if !event.isARepeat { studio.arp.enabled.toggle() }
            return true
        }
        if down, modifiers == .option, code == 124 {
            if !event.isARepeat { studio.createDiscovery() }
            return true
        }
        if down, modifiers.isEmpty, studio.capturing,
            studio.handleLiveKey(code, repeating: event.isARepeat) { return true }
        if down, modifiers == .option, code == 125 || code == 126 {
            studio.chordMix = unit((studio.chordMix * 100 + (code == 126 ? 5 : -5)).rounded() / 100)
            return true
        }
        if down && !event.modifierFlags.intersection([.command, .control, .option]).isEmpty { return false }
        if event.isARepeat { return true }
        // Physical US home-row positions remain playable on other input layouts.
        if studio.playKey(code, down: down) { return true }
        if code == 11 {
            studio.pitchHeld = down
            return true
        }
        if code == 49 {
            studio.sustain = down
            return true
        }
        guard down else { return false }
        switch code {
        case 36, 76: studio.performMode()
        case 34: studio.toggleDiscovery()  // I
        case 9 where studio.discovering: studio.audition()  // V
        case 24 where studio.discovering, 27 where studio.discovering: studio.rateSound(code == 24)
        case 9: studio.neural.lfoSource = studio.neural.lfoSource.next  // V outside Discover
        case 50: studio.toggleLatch()
        case 28: studio.toggleDuet()  // 8
        case 25: studio.cycleDuet()  // 9
        case 24 where studio.flow.enabled, 27 where studio.flow.enabled:
            studio.flow.fill = unit((studio.flow.fill * 100 + (code == 24 ? 10 : -10)).rounded() / 100)
            studio.showingDuet = true
        case 8: studio.togglePressure()  // C
        #if !APP_STORE
        case 16: studio.neural.pressureRepeats.enabled.toggle()  // Y
        #endif
        case 31: studio.scene.layerMode = studio.scene.layerMode.next  // O
        case 43: studio.neural.tremoloBypassed.toggle()  // comma
        case 47: studio.echoBypassed.toggle()  // period
        case 33, 30: studio.adjustPressure(code == 33 ? -5 : 5)  // [ and ]
        case 12, 13: studio.pressureShortcut(light: code == 12)  // Q and W
        case 29 where studio.showingPressure:
            studio.pressureCurve = .gentle
            studio.editingAftertouch = false
            studio.calibrationHint = nil
        case 29:
            let voices = FlowVoice.allCases
            studio.flow.voice = voices[((voices.firstIndex(of: studio.flow.voice) ?? 0) + 1) % voices.count]
            studio.flow.enabled = true
            studio.showingDuet = true
        case 53:
            let performing = studio.capturing
            studio.showingPressure = false
            studio.capturing = false
            studio.panic()
            if studio.fullscreen && !performing { window.toggleFullScreen(nil) }
        case 42: studio.splitOctaves.toggle()  // Backslash
        case 6: studio.octave(-1)
        case 7: studio.octave(1)
        case 123: studio.change(-1)
        case 124: studio.change(1)
        case 15: studio.loop.toggleRecord()
        case 35: studio.playStop()
        case 32: studio.undertow()
        case 17: studio.nextProfile()
        case 14:  // E cycles the modulation destination while the hand keeps playing.
            studio.neural.lfoRoute = studio.neural.lfoRoute.next
        case 45: studio.neural.enabled.toggle()
        case 46: studio.loop.metronome.toggle()
        case 44:
            if event.modifierFlags.contains(.shift) { studio.showGuide() } else { studio.showingKeys.toggle() }
        case 126: studio.volume = unit(studio.volume + 0.04)
        case 125: studio.volume = unit(studio.volume - 0.04)
        default: return false
        }
        return true
    }
    // Keep the physical sensor under the same screen columns, even when
    // a window is moved off centre. Never query HID on the drag path.
    private func alignPad() {
        guard let window, let screen = window.screen else { return }
        let offset = screen.frame.midX - window.frame.midX
        if studio.padCenterOffset != offset { studio.padCenterOffset = offset }
    }
    @MainActor private func refreshGeometry() {
        studio.padGeometry = PadGeometry.read(screen: window?.screen)
        alignPad()
    }
    func windowDidMove(_ notification: Notification) { alignPad() }
    func windowDidResize(_ notification: Notification) { alignPad() }
    func windowDidChangeScreen(_ notification: Notification) { refreshGeometry() }
    func windowDidChangeBackingProperties(_ notification: Notification) { refreshGeometry() }
    func applicationDidChangeScreenParameters(_ notification: Notification) { refreshGeometry() }
    func windowDidEnterFullScreen(_ notification: Notification) {
        refreshGeometry()
        studio.fullscreen = true
        if !studio.capturing { studio.performMode() }
    }
    func windowWillExitFullScreen(_ notification: Notification) {
        studio.capturing = false
        studio.release()
    }
    func windowDidExitFullScreen(_ notification: Notification) { studio.fullscreen = false }
    func windowDidResignKey(_ notification: Notification) {
        if !quit.checking && !quit.approved { studio.release() }
    }
    func applicationWillResignActive(_ notification: Notification) {
        guard !quit.checking, !quit.approved else { return }
        studio.release()
        studio.save()
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === window, !quit.approved else { return true }
        // Keep the window intact until Quit succeeds, including ⌘W and the red button.
        NSApp.terminate(sender)
        return false
    }

    @MainActor private func saveFailed(_ issue: String) -> QuitRequest.Choice {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "InstruPad couldn’t save your session."
        alert.informativeText = issue + "\n\nCancel to keep working and use File → Save Performance As… (⌘S). "
            + "Leaving without saving may lose your latest changes."
        alert.addButton(withTitle: "Retry")
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        let discard = relaunch == nil ? "Quit Without Saving" : "Restart Without Saving"
        alert.addButton(withTitle: discard).hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .retry
        case .alertThirdButtonReturn: return .discard
        default: return .cancel
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let busy = studio.exporting || studio.transferring
        do {
            if try quit.approve(filesBusy: busy, save: studio.close, ask: saveFailed, relaunch: relaunch) {
                return .terminateNow
            }
            if busy && window?.attachedSheet == nil {
                studio.notice = "Wait for the file operation to finish, then try again."
            }
        } catch {
            studio.notice = "Couldn’t restart InstruPad. \(error.localizedDescription)"
        }
        if !quit.checking, let window {
            if sender.isHidden { sender.unhide(nil) }
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        }
        return .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }
}
