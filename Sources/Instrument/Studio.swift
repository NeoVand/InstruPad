import AppKit
import Observation
import Resonator
import UniformTypeIdentifiers

enum InputID: Hashable {
    case finger(Int)
    case key(UInt16, Int)
    case mouse
    case audition
}
@Observable final class Studio {
    let audio: Output
    let player: HandPipeline
    var neural = NeuralSettings() {
        didSet {
            if oldValue.tremoloBypassed != neural.tremoloBypassed {
                loop.tremoloBypassed = neural.tremoloBypassed
                auditionHand.config.settings.tremoloBypassed = neural.tremoloBypassed
            }
            configure()
        }
    }
    var echoBypassed = false { didSet { apply() } }
    var pressureCurve = PressureCurve.gentle { didSet { configure() } }
    var showingKeys = false { didSet { if showingKeys { showingPressure = false } } }
    private(set) var playingKeys = Set<UInt16>()
    @ObservationIgnored private var chord: [Int] = []
    var showingPressure = false {
        didSet {
            if showingPressure {
                showingKeys = false
                if discovering { toggleDiscovery() }
            }
        }
    }
    var editingAftertouch = false
    var discovering = false
    var discovery = Discovery()
    private(set) var timbreBank = [VoicePalette]()
    private(set) var metalTimbres = false
    private var surveying = false
    var auditioning = false
    private var comparison = [Scene]()
    private var ahead = [Scene]()
    private var auditionTimer: Timer?
    private var auditionHand = HandEngine()
    private let discoveryDefaults: UserDefaults
    private static let trainingKey = "discovery.v1"
    var canGoBack: Bool { !comparison.isEmpty }
    var vote: Bool? { discovery.rating(scene) }
    var mayAudition: Bool { !loop.armed && !loop.recording }

    var calibrationHint: String?
    var touchInputs: [Double] { hits.values.compactMap { $0.touch?.input } }
    let midi = MPE()
    let loop: Looper
    var keymap = Keymap() {
        didSet {
            if oldValue.root != keymap.root || oldValue.scale != keymap.scale || oldValue.mode != keymap.mode {
                release()
                loop.revoice(keymap)
            } else {
                configure()
            }
        }
    }
    @ObservationIgnored private var selectedSlots: Set<Int> = []
    var scene = Scene.library[0] { didSet { updateSound(oldValue) } }
    var volume = 0.74 { didSet { apply() } }
    var padGeometry = PadGeometry()
    var padCenterOffset: CGFloat = 0
    var sustain = false {
        didSet {
            if !sustain { liftPedal() }
            configure()
        }
    }
    #if APP_STORE
    private let raw = false
    #else
    var raw = true { didSet { pad?.useRawInput = raw } }
    #endif
    var rawActive = false
    var gestureStatus: GestureLockStatus = .idle
    var mpeRoute = MPERoute.aftertouch {
        didSet {
            guard midi.active, mpeRoute != oldValue else { return }
            for hit in hits.values where hit.touch != nil {
                let expression = hit.mpeExpression(route: mpeRoute)
                midi.move(hit.id, pitch: hit.soundingPitch, pressure: expression.pressure, slide: expression.timbre)
            }
        }
    }
    var mpe = false {
        didSet {
            midi.enable(mpe)
            if let error = midi.error {
                notice = error
                mpe = false
            }
        }
    }
    var capturing = false {
        didSet {
            if capturing != oldValue { calibrationHint = nil }
            pad?.isPlaying = capturing
        }
    }
    var fullscreen = false
    var notice: String?
    var audioError: String?
    var favorites: [Scene] = []
    var exporting = false
    var pitchHeld = false { didSet { if pitchHeld != oldValue { configure() } } }
    var bendFree = false { didSet { if bendFree != oldValue { configure() } } }
    @ObservationIgnored var showGuide: () -> Void = {}
    @ObservationIgnored weak var pad: TrackpadView?
    @ObservationIgnored weak var window: NSWindow?
    @ObservationIgnored let clicks = ClickFeedback()
    @ObservationIgnored let lights = ConsoleLights()
    @ObservationIgnored var hits: [InputID: Hit] = [:]
    @ObservationIgnored private var pedaled: [Hit] = []
    @ObservationIgnored private var serial = 1000
    private var ptr: OpaquePointer { audio.synth.ptr }
    var parameters: RSControls {
        var result = scene.parameters(bpm: loop.bpm, volume: volume)
        if echoBypassed { result.delay = 0 }
        return result
    }
    var preset: Int { Scene.library.firstIndex(where: { $0.name == scene.name }) ?? 0 }
    var starred: Bool { favorites.contains(scene) }
    var peak: Double { Double(rsPeak(ptr)) }

    init(discoveryDefaults: UserDefaults = .standard) {
        self.discoveryDefaults = discoveryDefaults
        let output = Output()
        audio = output
        player = HandPipeline(output)
        loop = Looper(ptr: output.synth.ptr)
        if let data = discoveryDefaults.data(forKey: Self.trainingKey),
            let saved = try? JSONDecoder().decode(Discovery.self, from: data)
        {
            discovery = saved
        }
        player.onFrame = { [weak self] in self?.mirror($0, $1) }
        output.onChange = { [weak self] in self?.audioError = self?.audio.error }
        loop.onSave = { [weak self] in
            self?.saveLoop()
            self?.save()
        }
    }

    func load() {
        let prefs = UserDefaults.standard
        var instruments: [PlaybackSound]?
        if let data = prefs.data(forKey: "sounds"),
            let stored = try? JSONDecoder().decode([Scene].self, from: data)
        {
            favorites = stored
        }
        if let data = prefs.data(forKey: "session"),
            let saved = try? JSONDecoder().decode(Settings.self, from: data)
        {
            neural = saved.neural ?? NeuralSettings()
            echoBypassed = saved.echoBypassed ?? false
            pressureCurve = saved.pressureCurve ?? .gentle
            scene = saved.scene
            keymap = saved.map
            volume = saved.volume
            #if !APP_STORE
            raw = saved.raw
            #endif
            instruments = saved.instruments
            loop.bpm = saved.tempo
            loop.bars = saved.bars
            mpe = saved.mpe
            mpeRoute = saved.mpeRoute ?? (saved.neuralMPE == true ? .neural : .aftertouch)
            audio.restoreBuffer(saved.frames)
        } else {
            #if APP_STORE
            // AppKit has a fixed pre-click level. Give a first-time player
            // some headroom above silence even on a pad without Force Touch.
            pressureCurve = .balanced
            #endif
            scene = .undertow
        }
        if let data = try? Data(contentsOf: loopFile),
            let saved = try? PropertyListDecoder().decode(Recording.self, from: data)
        {
            loop.bars = saved.bars
            loop.revoice(keymap)
            loop.load(saved.takes, persist: false, instruments: instruments)
            serial = max(serial, (saved.takes.flatMap { $0 }.map { abs($0.hit.id) }.max() ?? 0) + 2) & ~1
        }
        configure(seed: serial + 1)
        apply()
    }
    private struct Settings: Codable {
        var scene: Scene, map: Keymap, volume: Double, raw: Bool, tempo: Int, bars: Int, mpe: Bool,
            neural: NeuralSettings?, neuralMPE: Bool?, frames: Int?, pressureCurve: PressureCurve?
        var instruments: [PlaybackSound]?
        var mpeRoute: MPERoute?
        var echoBypassed: Bool?
    }
    private struct Recording: Codable {
        var bars: Int, takes: [[BeatEvent]]
    }
    private var loopFile: URL {
        #if APP_STORE
        // The store has a private container, separate from the direct build.
        let name = "InstruPad-Store"
        #else
        let name = Bundle.main.bundleIdentifier == "music.instrupad.InstruPad" ? "InstruPad" : "InstruPad-Development"
        #endif
        return URL.applicationSupportDirectory.appending(path: name + "/current.loop")
    }
    func save() {
        let settings = Settings(
            scene: scene, map: keymap, volume: volume, raw: raw, tempo: loop.bpm, bars: loop.bars, mpe: mpe,
            neural: neural, neuralMPE: mpeRoute == .neural, frames: audio.preferredFrames,
            pressureCurve: pressureCurve,
            instruments: loop.instruments, mpeRoute: mpeRoute, echoBypassed: echoBypassed)
        UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: "session")
    }
    private let disk = DispatchQueue(label: "music.instrupad.save", qos: .utility)
    func saveLoop() {
        let recording = Recording(bars: loop.bars, takes: loop.snapshot())
        let file = loopFile
        disk.async {
            do {
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try PropertyListEncoder().encode(recording).write(to: file, options: .atomic)
            } catch {
                DispatchQueue.main.async { self.notice = error.localizedDescription }
            }
        }
    }
    func close() {
        capturing = false
        panic()
        save()
        disk.sync {}
    }
    func favorite() {
        if starred { favorites.removeAll { $0 == scene } } else { favorites.append(scene) }
        UserDefaults.standard.set(try? JSONEncoder().encode(favorites), forKey: "sounds")
    }
    func apply() { rsSet(ptr, parameters) }
    func select(_ sound: Scene) {
        // Re-selecting a visible instrument is meaningful if the takes were
        // recorded with a different sound.
        selectedSlots = Set(sound.layers.indices)
        defer { selectedSlots = [] }
        scene = sound
    }
    func selectPatch(_ patch: Int, at index: Int) {
        var layer = scene.layers[index]
        layer.patch = patch
        layer.enabled = true
        selectedSlots = [index]
        defer { selectedSlots = [] }
        scene.layers[index] = layer
    }
    private func updateSound(_ old: Scene) {
        apply()
        let preset = old.name != scene.name || old.palette != scene.palette
        loop.changeSound(from: old, to: scene, replacing: preset ? Set(scene.layers.indices) : selectedSlots)
        if old.layers != scene.layers || old.palette != scene.palette || old.layerMode != scene.layerMode {
            if auditioning {
                auditionHand.changePreview(to: scene, on: ptr)
                hits[.audition] = auditionHand.active.values.first
            }
            configure()
        }
        guard old.layers != scene.layers else { return }
        for (key, var hit) in hits {
            guard case .key = key else { continue }
            let edit = hit.remix(scene.layers)
            hits[key] = hit
            perform(edit, on: ptr)
            loop.record(edit)
        }
    }
    func undertow() {
        select(.undertow)
        neural.enabled = true
    }
    func nextProfile() {
        let profiles = TouchProfile.allCases
        let index = profiles.firstIndex(of: neural.profile) ?? 0
        neural.profile = profiles[(index + 1) % profiles.count]
    }
    func change(_ delta: Int) {
        if discovering {
            browse(forward: delta > 0)
            return
        }
        let count = Scene.library.count
        select(Scene.library[(preset + delta + count) % count])
    }
    func octave(_ delta: Int) { keymap.octave = min(2, max(-2, keymap.octave + delta)) }
    func tempo(_ value: Int) {
        loop.bpm = min(200, max(40, value))
        apply()
    }
    func togglePressure() {
        calibrationHint = nil
        showingPressure.toggle()
    }

    func pressureShortcut(light: Bool) {
        editingAftertouch = false
        showingPressure = true
        guard capturing else {
            calibrationHint =
                light
                ? "Press Return to enter Perform. Rest one finger lightly on the trackpad, then tap Q."
                : "Press Return to enter Perform. Press firmly with one finger, then tap W."
            return
        }
        calibratePressure(light: light)
    }

    func calibratePressure(light: Bool) {
        let values = touchInputs
        guard values.count == 1, let value = values.first else {
            calibrationHint = "Hold one finger on the trackpad."
            return
        }
        if light {
            guard value <= pressureCurve.fullPoint - PressureCurve.span else {
                calibrationHint = "Try a lighter touch or raise Full first."
                return
            }
            pressureCurve.setLight(value)
            calibrationHint = "Light saved. Press firmly and tap W."
        } else {
            guard value >= pressureCurve.softPoint + PressureCurve.span else {
                calibrationHint = "Press more firmly or lower Light first."
                return
            }
            pressureCurve.setFull(value)
            calibrationHint = "Full saved. Play to feel the new range."
        }
    }

    func adjustPressure(_ step: Int) {
        editingAftertouch = false
        pressureCurve.sensitivity = unit((pressureCurve.sensitivity * 100 + Double(step)).rounded() / 100)
        showingPressure = true
        calibrationHint = nil
    }
    @MainActor func performMode() {
        if !fullscreen {
            window?.toggleFullScreen(nil)
        } else if capturing {
            capturing = false
        } else {
            #if !APP_STORE
            if !UserDefaults.standard.bool(forKey: "gestureLockExplained") && !AXIsProcessTrusted() {
                showGestureSetup(beforePlaying: true)
                return
            }
            #endif
            capturing = true
        }
    }

    #if !APP_STORE
    @MainActor func showGestureSetup(beforePlaying: Bool = false) {
        guard let window, window.attachedSheet == nil else { return }
        let trusted = AXIsProcessTrusted()
        let alert = GestureLock.setupAlert(trusted: trusted, beforePlaying: beforePlaying)
        alert.beginSheetModal(for: window) { [weak self] reply in
            guard !trusted, let self else { return }
            if reply == .alertFirstButtonReturn {
                UserDefaults.standard.set(true, forKey: "gestureLockExplained")
                let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
            } else if beforePlaying && reply == .alertSecondButtonReturn {
                UserDefaults.standard.set(true, forKey: "gestureLockExplained")
                if self.fullscreen { self.capturing = true }
            }
        }
    }
    #endif
    func panic() {
        loop.stop()
        release()
        midi.panic()
        rsPanic(ptr)
    }
    func release() {
        stopAudition()
        sustain = false
        configure(stop: true)
        for id in hits.keys { end(id, immediate: true) }
        bendFree = false
        pitchHeld = false
        playingKeys.removeAll()
    }

    /// Pointer and physical keys have separate voice IDs so a pointer lift
    /// cannot steal a note that is still being held on the Mac keyboard.
    @discardableResult
    func playKey(_ position: UInt16, down: Bool, pointer: Bool = false) -> Bool {
        guard PlayingKeys.notes.contains(position) || PlayingKeys.chords.contains(position) else { return false }
        let code = pointer ? position + 256 : position
        if down {
            guard playingKeys.insert(code).inserted else { return true }
        } else {
            playingKeys.remove(code)
        }
        if let i = PlayingKeys.notes.firstIndex(of: position) {
            if down {
                begin(
                    .key(code, 0), pitch: Double(keymap.pitch(i)), x: keymap.center(i),
                    y: bendFree ? 0.82 : 0.53, pressure: bendFree ? 0.9 : 0.58, input: .keys)
            } else {
                end(.key(code, 0))
            }
            return true
        }
        if let i = PlayingKeys.chords.firstIndex(of: position) {
            if down {
                chord = keymap.chord(i, after: chord)
                for (n, midi) in chord.enumerated() {
                    let lane =
                        (0..<keymap.count).min { a, b in
                            abs(keymap.pitch(a) - (midi + 12)) < abs(keymap.pitch(b) - (midi + 12))
                        } ?? i
                    begin(
                        .key(code, n), pitch: Double(midi), x: keymap.center(lane),
                        y: 0.36 + Double(n) * 0.06, pressure: 0.43, input: .chords)
                }
            } else {
                for n in 0..<4 { end(.key(code, n)) }
            }
            return true
        }
        return false
    }
    func begin(_ key: InputID, pitch: Double, x: Double, y: Double, pressure: Double, input: Routing) {
        guard hits[key] == nil else { return }
        stopAudition()
        serial += 2
        let velocity = unit(0.35 + pressure * 0.53 + y * 0.15)
        var layers = scene.layers
        for i in layers.indices where !layers[i].route.allows(input) { layers[i].enabled = false }
        let hit = Hit(
            id: serial, pitch: pitch, velocity: velocity, pressure: pressure, slide: y, x: x, layers: layers,
            source: keymap, input: input)
        hits[key] = hit
        sound(hit, .on)
        midi.begin(hit.id, pitch: pitch, velocity: velocity, pressure: pressure, slide: y)
    }
    private func sound(_ hit: Hit, _ kind: BeatEvent.Kind) {
        let event = BeatEvent(beat: 0, kind: kind, hit: hit)
        perform(event, on: ptr)
        loop.record(event)
    }
    private func configure(seed: Int? = nil, stop: Bool = false) {
        player.configure(
            HandConfig(
                map: keymap, layers: scene.layers, settings: neural, free: bendFree, pedal: sustain,
                pitchHeld: pitchHeld, pressureCurve: pressureCurve, palette: scene.palette, blend: scene.blend),
            seed: seed, stop: stop)
    }
    private func mirror(_ changes: [HandPipeline.Change], _ active: [Int: Hit]) {
        clicks.consume(changes, active: active)
        for batch in changes {
            for event in batch.events {
                let hit = event.hit
                let (pressure, slide) = hit.mpeExpression(route: mpeRoute)
                if event.kind == .off {
                    midi.end(hit.id)
                } else if event.kind == .on || event.repeatAttack
                    || (hit.strikes != nil && hit.source?.mode == .snap)
                {
                    midi.begin(
                        hit.id, pitch: hit.soundingPitch, velocity: hit.velocity, pressure: pressure, slide: slide)
                } else {
                    midi.move(hit.id, pitch: hit.soundingPitch, pressure: pressure, slide: slide)
                }
                loop.record(event, at: batch.time)
            }
        }
        if !active.isEmpty { stopAudition() }
        hits = hits.filter {
            if case .audition = $0.key { return true }
            if case .key = $0.key { return true }
            return false
        }
        for (id, hit) in active { hits[id == HandPipeline.mouse ? .mouse : .finger(id)] = hit }
    }
    func contact(_ key: InputID, x: Double, y: Double, pressure: Double) {
        guard key == .mouse else { return }
        player.sync([PadFinger(id: HandPipeline.mouse, x: x, y: y, pressure: pressure)])
    }
    func touches(_ fingers: [PadFinger]) { player.sync(fingers) }

    func end(_ key: InputID, immediate: Bool = false) {
        if key == .mouse {
            player.sync([])
            return
        }
        guard let hit = hits.removeValue(forKey: key) else { return }
        if sustain && !immediate {
            if pedaled.count >= 32 { finish(pedaled.removeFirst()) }
            pedaled.append(hit)
        } else {
            finish(hit)
        }
    }
    private func finish(_ hit: Hit) {
        sound(hit, .off)
        midi.end(hit.id)
    }
    private func liftPedal() {
        pedaled.forEach(finish)
        pedaled.removeAll()
    }
    func expressionStudy() {
        guard loop.count == 0, !loop.playing, !loop.armed else { return }
        undertow()
        tempo(84)
        loop.bars = 4
        loop.load([Bounce.expressionStudy()])
        loop.play()
    }
    func demo() {
        guard loop.count == 0 else { return }
        loop.bars = 4
        loop.load([scene.name == Scene.undertow.name ? Bounce.undertow() : Bounce.demo])
        loop.play()
    }
    func playStop() {
        if loop.playing { loop.stop() } else if loop.count == 0 && !loop.armed { demo() } else { loop.play() }
    }
    func export() {
        guard loop.count > 0, !exporting else { return }
        loop.stop()
        capturing = false
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.wav]
        panel.nameFieldStringValue = scene.name + ".wav"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        exporting = true
        let score = loop.score
        let beats = loop.beats
        let bpm = loop.bpm
        let settings = parameters
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try Bounce.write(score, beats: beats, bpm: bpm, parameters: settings, to: url)
                DispatchQueue.main.async { self.exporting = false }
            } catch {
                DispatchQueue.main.async {
                    self.exporting = false
                    self.notice = error.localizedDescription
                }
            }
        }
    }
}

extension Studio {
    func prepareTimbres() {
        guard !surveying && timbreBank.isEmpty else { return }
        surveying = true
        Task { @MainActor [weak self] in
            let bank = await Task.detached(priority: .utility) { TimbreBank.analyze() }.value
            self?.timbreBank = bank.palettes
            self?.metalTimbres = bank.usedMetal
            self?.surveying = false
        }
    }

    func toggleDiscovery() {
        stopAudition()
        discovering.toggle()
        if discovering {
            showingPressure = false
            prepareTimbres()
        }
        comparison.removeAll()
        ahead.removeAll()
    }

    private func saveDiscovery() {
        if let data = try? JSONEncoder().encode(discovery) {
            discoveryDefaults.set(data, forKey: Self.trainingKey)
        }
    }

    func rateSound(_ liked: Bool) {
        if vote == liked { discovery.unrate(scene) } else { discovery.rate(scene, liked: liked) }
        // A correction should influence the very next draw.
        ahead.removeAll()
        saveDiscovery()
    }

    func browse(forward: Bool) {
        if forward {
            guard !timbreBank.isEmpty else {
                prepareTimbres()
                return
            }
            comparison.append(scene)
            if comparison.count > 64 { comparison.removeFirst() }
            if let cached = ahead.popLast() {
                select(cached)
            } else {
                select(discovery.next(bank: timbreBank))
                saveDiscovery()
            }
        } else if let back = comparison.popLast() {
            ahead.append(scene)
            select(back)
        } else {
            return
        }
    }

    // A reference phrase for comparing patches without changing the user's
    // loop, playing MIDI externally or asking for access to the trackpad.
    func audition() {
        if auditioning {
            stopAudition()
            return
        }
        guard discovering, mayAudition else { return }
        auditionHand = HandEngine()
        auditionHand.serial = 100_000_000
        auditionHand.config = HandConfig(
            map: keymap, layers: scene.layers, settings: neural, pressureCurve: pressureCurve, palette: scene.palette,
            blend: scene.blend)
        let start = ProcessInfo.processInfo.systemUptime
        auditioning = true
        let timer = Timer(timeInterval: 1 / 90, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            self.previewFrame(ProcessInfo.processInfo.systemUptime - start)
        }
        auditionTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func previewFrame(_ time: Double) {
        guard time < 2.1, mayAudition else {
            stopAudition()
            return
        }
        let i = time < 0.42 ? 0 : time < 0.83 ? 1 : 2
        let local = time - [0.0, 0.42, 0.83][i]
        let phase = unit(local / (i == 2 ? 1.27 : 0.42))
        let arc = sin(.pi * phase)
        let x = keymap.center([3, 5, 7][i]) + (i == 2 ? 0.012 * sin(32 * local) * arc : 0)
        let shape = ContactFootprint(major: 8 + 7 * arc, minor: 5 + 5 * arc, angle: 1.1 + 0.45 * arc)
        let finger = PadFinger(
            id: i, x: x, y: 0.40 + 0.26 * arc, pressure: 0.57 + 0.21 * arc,
            area: shape.major * shape.minor / 195, timestamp: time, footprint: shape)
        for e in auditionHand.frame([finger], at: time) { perform(e, on: ptr) }
        hits[.audition] = auditionHand.active[i]
    }

    private func stopAudition() {
        guard auditioning else { return }
        auditioning = false
        auditionTimer?.invalidate()
        auditionTimer = nil
        for e in auditionHand.reset() { perform(e, on: ptr) }
        hits[.audition] = nil
    }
}
