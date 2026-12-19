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
    var chordMix = Scene.chordTrim { didSet { apply() } }
    var arp = ArpSettings() {
        didSet {
            guard oldValue != arp else { return }
            // An input changes hands at the switch, even if its key is held.
            let keys = heldKeys
            for key in keys where !oldValue.captures(key) && arp.captures(key) { finish(key) }
            player.setArp(arp, keys: keys, transport: loop.transport)
            if oldValue.capturesPad != arp.capturesPad { configure() }
            for key in keys where oldValue.captures(key) && !arp.captures(key) { playDirect(key) }
            if !arp.enabled { arpStep = nil }
        }
    }
    @ObservationIgnored private(set) var arpVoice: Hit?
    @ObservationIgnored private(set) var arpStep: Int?
    @ObservationIgnored private(set) var arpScore = [Double]()
    var flow = FlowSettings() {
        didSet {
            guard oldValue != flow else { return }
            if oldValue.mix != flow.mix { apply() }
            player.setDuet(flow, keys: heldKeys, map: keymap, transport: loop.transport)
            if !flow.enabled { flowTrace = FlowTrace() }
        }
    }
    var showingTakeMixer = false
    var synthSlot: Int?
    var visibleSynthSlot: Int? { live.editingLayer ?? synthSlot }
    func focusSynth(_ index: Int) {
        guard scene.layers.indices.contains(index) else { return }
        let same = visibleSynthSlot == index
        showingKeys = false
        showingPressure = false
        showingDuet = false
        if capturing {
            synthSlot = nil
            if same && live.editingLayer != nil { live.active = false }
            else { live.focus(layer: index, macros: scene.layers[index].engine != nil) }
        } else {
            synthSlot = same ? nil : index
        }
    }

    var showingDuet = false {
        didSet {
            if showingDuet {
                synthSlot = nil
                if live.editingLayer != nil { live.active = false }
                showingKeys = false
                showingPressure = false
                if discovering { toggleDiscovery() }
            }
        }
    }
    @ObservationIgnored var flowTrace = FlowTrace()
    private var latchedTempo: Double?
    @ObservationIgnored private var appliedBPM: Double?
    var liveBPM: Double { latchedTempo ?? Double(loop.bpm) }
    var performanceTempo: Int { Int(liveBPM.rounded()) }

    // Phase updates can arrive 24 times per quarter note. Only change
    // the DSP clock when its speed actually moves.
    private func syncTempo(_ learned: Double?) {
        if latchedTempo != learned { latchedTempo = learned }
        if appliedBPM != liveBPM { apply() }
    }
    private var heldKeys: [Hit] {
        hits.compactMap { key, hit in
            if case .key = key { return hit }
            return nil
        }
    }

    func toggleDuet() {
        flow.enabled.toggle()
        showingDuet = flow.enabled
    }

    func toggleLatch() {
        var settings = flow
        settings.latch.toggle()
        if settings.latch { settings.enabled = true }
        flow = settings
        showingDuet = true
    }

    func cycleDuet() {
        let styles = FlowStyle.allCases
        flow.style = styles[((styles.firstIndex(of: flow.style) ?? 0) + 1) % styles.count]
        if !flow.enabled { flow.enabled = true }
        showingDuet = true
    }
    private(set) var heldMotionHz: Double?
    var neural = NeuralSettings() {
        didSet {
            if neural.lfoSource != .hold || !neural.enabled || neural.depth == 0 {
                heldMotionHz = nil
            }
            if oldValue.tremoloBypassed != neural.tremoloBypassed {
                loop.tremoloBypassed = neural.tremoloBypassed
                auditionHand.config.settings.tremoloBypassed = neural.tremoloBypassed
            }
            configure()
        }
    }
    var echoBypassed = false { didSet { apply() } }
    var pressureFit: PressureFit?
    @ObservationIgnored var measurement = PressureMeasurement()
    var pressureCurve = PressureCurve.gentle {
        didSet {
            clearPressureFit()
            configure()
        }
    }
    @ObservationIgnored private var hapticGuide = HapticGuide()
    var haptics = HapticMode.off { didSet { hapticGuide = HapticGuide() } }
    var showingKeys = false { didSet { if showingKeys { showingPressure = false; showingDuet = false } } }
    private(set) var playingKeys = Set<UInt16>()
    // Store the sounding inversion, so lifting the newest key restores the
    // voicing under the player's other hand exactly as it was.
    @ObservationIgnored private var heldChords: [(code: UInt16, pitches: [Int])] = []
    @ObservationIgnored private var chord: [Int] = []
    var showingPressure = false {
        didSet {
            if showingPressure {
                synthSlot = nil
                if live.editingLayer != nil { live.active = false }
                showingDuet = false
                showingKeys = false
                if discovering { toggleDiscovery() }
            } else {
                cancelPressureFit()
            }
        }
    }
    var editingAftertouch = false
    var live = LiveControls()
    var discovering = false
    private(set) var creatingDiscovery = false
    var discovery = Discovery()
    private(set) var timbreBank = [VoicePalette]()
    private(set) var metalTimbres = false
    private var surveying = false
    var auditioning = false
    let lessonAudio = LessonAudio()
    private var comparison = [Scene]()
    private var ahead = [Scene]()
    private var auditionTimer: Timer?
    private var auditionHand = HandEngine()
    private let preferences: UserDefaults
    private let sessions: SessionStore
    private(set) var safetyCopyInfo: String?
    var hasSafetyCopy: Bool { safetyCopyInfo != nil }
    @ObservationIgnored private var mixSave: DispatchWorkItem?
    @ObservationIgnored private var saveTicket = 0
    private static let trainingKey = "discovery.v1"
    var canGoBack: Bool { !comparison.isEmpty }
    var canGoForward: Bool { !ahead.isEmpty }
    var vote: Bool? { discovery.rating(scene) }
    var mayAudition: Bool { !loop.armed && !loop.recording }
    var mayPlayLesson: Bool { mayAudition && !loop.playing }

    var calibrationHint: String?
    var touchInputs: [Double] { hits.values.compactMap { $0.touch?.input } }
    let midi = MPE()
    let midiClock = MIDIClock()
    // Looper sends its corrected transport synchronously from follow().
    // Only an explicit Start, Continue or Song Position resets the players.
    @ObservationIgnored private var clockSeek = false
    let loop: Looper
    var splitOctaves = false {
        didSet { if oldValue != splitOctaves { configure() } }
    }
    @ObservationIgnored private var beforeStrum = PitchMode.guided

    func toggleStrum() {
        keymap.mode = keymap.mode == .strum ? beforeStrum : .strum
    }

    var keymap = Keymap() {
        didSet {
            if oldValue.mode != .strum && keymap.mode == .strum { beforeStrum = oldValue.mode }
            if keymap.changesOnlyStroke(from: oldValue) {
                configure()
                loop.revoice(keymap)
                return
            }
            if oldValue.root != keymap.root || oldValue.scale != keymap.scale || oldValue.mode != keymap.mode {
                release()
                loop.revoice(keymap)
            } else {
                configure()
            }
        }
    }
    @ObservationIgnored private var selectedSlots: Set<Int> = []
    private var naming = false
    var scene = Scene.library[0] { didSet { if !naming { updateSound(oldValue) } } }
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
    var rawActive = false {
        didSet { if oldValue != rawActive { pressureSourceChanged() } }
    }
    var gestureStatus: GestureLockStatus = .idle
    var mpeRoute = MPERoute.aftertouch {
        didSet {
            guard midi.active, mpeRoute != oldValue else { return }
            let touches = arp.capturesPad ? [arpVoice].compactMap { $0 } : Array(hits.values)
            for hit in touches where hit.touch != nil {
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
            if capturing != oldValue {
                calibrationHint = nil
                hapticGuide = HapticGuide()
            }
            if !capturing {
                live.active = false
                // Return makes the comparison buttons clickable. A partial
                // gesture cannot continue across a break in capture.
                if oldValue && pressureFit?.phase != .comparing { cancelPressureFit() }
            } else { showingTakeMixer = false }
            pad?.isPlaying = capturing
            if capturing && !oldValue { pressureSourceChanged() }
            if oldValue && !capturing && flow.enabled && !flow.latch { player.cancelDuet() }
        }
    }
    var fullscreen = false
    var notice: String?
    var audioError: String?
    var favorites: [Scene] = []
    var exporting = false
    var transferring = false
    private(set) var previousPerformance: PerformanceFile?
    @ObservationIgnored private(set) var previousGuide: Int?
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
    var parameters: RSControls { mix(at: liveBPM) }
    var exportParameters: RSControls { mix(at: Double(loop.bpm)) }
    private func mix(at bpm: Double) -> RSControls {
        var result = scene.parameters(exactBPM: bpm, volume: volume)
        result.chords = Float(chordMix)
        result.duet = Float(flow.mix)
        if echoBypassed { result.delay = 0 }
        return result
    }
    var preset: Int { Scene.library.firstIndex(where: { $0.name == scene.name }) ?? 0 }
    var starred: Bool { favorites.contains(scene) }
    var peak: Double { Double(rsPeak(ptr)) }
    var gridBeat: Double { rsGridBeat(ptr) }

    init(preferences: UserDefaults = .standard, loopFile: URL? = nil) {
        self.preferences = preferences
        sessions = SessionStore(file: loopFile ?? Self.defaultLoopFile)
        let output = Output()
        audio = output
        player = HandPipeline(output)
        loop = Looper(ptr: output.synth.ptr)
        if let data = preferences.data(forKey: Self.trainingKey),
            let saved = try? JSONDecoder().decode(Discovery.self, from: data)
        {
            discovery = saved
        }
        player.onFrame = { [weak self] in self?.mirror($0, $1) }
        loop.onFirstReplay = { [weak self] duet, arp in
            self?.player.firstReplay(duetRecorded: duet, arpRecorded: arp)
        }
        loop.onBeforeRecord = { [weak self] in self?.cancelPressureFit() }
        loop.onArm = { [weak self] armed in
            guard let self else { return }
            self.player.primeGrid(armed && !self.loop.playing && !self.loop.followsClock)
        }
        loop.startTempo = { [weak self] in self?.latchedTempo.map { Int($0.rounded()) } }
        loop.onTransport = { [weak self] clock in
            guard let self else { return }
            if clock.anchor != nil { self.lessonAudio.stop() }
            self.syncTempo(nil)
            self.player.transportChanged(clock, following: self.loop.followsClock, seek: self.clockSeek,
                                         firstTake: self.loop.recording && self.loop.count == 0)
            self.midiClock.changed(clock)
        }
        midiClock.onFollow = { [weak self] enabled in
            guard let self else { return }
            // Switching routes while idle has no Looper start/stop callback.
            let stopping = enabled && self.loop.playing
            self.loop.followsClock = enabled
            if enabled { self.syncTempo(nil) }
            if !stopping { self.player.transportChanged(self.loop.transport, following: enabled) }
        }
        midiClock.onBeat = { [weak self] beat in
            guard let self else { return }
            self.clockSeek = beat.seek
            self.loop.follow(beat)
            self.clockSeek = false
        }
        midiClock.onStop = { [weak self] in
            self?.loop.stop()
            self?.player.clockStopped()
        }
        midiClock.onError = { [weak self] in self?.notice = $0 }
        output.onChange = { [weak self] in self?.audioError = self?.audio.error }
        loop.onBeforeStop = { [weak self] in self?.player.flushRecording() }
        loop.onSave = { [weak self] in self?.save() }
    }

    func load() {
        if let data = preferences.data(forKey: "sounds"),
           let stored = try? JSONDecoder().decode([Scene].self, from: data) {
            favorites = stored.filter(\.isPlayable)
        }
        let saved = preferences.data(forKey: "session").flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
        // Restore the Mac's hardware options, even when music came from
        // the safety copy. A portable performance never chooses a MIDI port.
        if let saved {
            haptics = saved.haptics ?? .off
            #if !APP_STORE
            raw = saved.raw
            #endif
            mpe = saved.mpe
            mpeRoute = saved.mpeRoute ?? (saved.neuralMPE == true ? .neural : .aftertouch)
            audio.restoreBuffer(saved.frames)
        }
        let opening = disk.sync { sessions.open() }
        safetyCopyInfo = opening.copyInfo
        if let message = opening.message { notice = message }
        if let music = opening.music {
            install(music, persist: false)
        } else {
            if let saved, saved.validMusic {
                neural = saved.neural ?? NeuralSettings()
                echoBypassed = saved.echoBypassed ?? false
                pressureCurve = saved.pressureCurve ?? .gentle
                scene = saved.scene
                splitOctaves = saved.splitOctaves ?? false
                keymap = saved.map
                volume = saved.volume
                loop.bpm = saved.tempo
                loop.bars = saved.bars
                chordMix = unit(saved.chordMix ?? Scene.chordTrim)
                flow = saved.flow ?? FlowSettings()
                arp = saved.arp ?? ArpSettings()
                showingDuet = flow.enabled
            } else {
                #if APP_STORE
                // AppKit has a fixed pre-click level. Leave headroom above silence.
                pressureCurve = .balanced
                #endif
                scene = .silk
            }
            if let legacy = opening.legacy {
                let edits = saved?.instruments.flatMap { $0.allSatisfy(\.isPlayable) ? $0 : nil }
                loop.bars = legacy.bars
                loop.revoice(keymap)
                loop.load(legacy.takes, persist: false, instruments: edits)
                reserveVoices(legacy.takes)
            }
            configure(seed: serial + 1)
            apply()
        }
        let revision = loop.revision, settings = sessionSettings, music = PerformanceFile(committed: self)
        disk.sync { sessions.didOpen(opening, revision: revision, settings: settings, music: music) }
        // Playing a take while sweeping a knob can change hundreds of
        // parameters per second. Persist a settled mix, not every point.
        loop.onWillReplace = { [weak self] in self?.flushMix() }
        loop.onMixChange = { [weak self] in self?.scheduleMixSave() }
    }

    struct Settings: Codable, Equatable {
        var scene: Scene, map: Keymap, volume: Double, raw: Bool, tempo: Int, bars: Int, mpe: Bool,
            neural: NeuralSettings?, neuralMPE: Bool?, frames: Int?, pressureCurve: PressureCurve?
        var instruments: [PlaybackSound]?
        var mpeRoute: MPERoute?
        var echoBypassed: Bool?
        var flow: FlowSettings?
        var arp: ArpSettings?
        var chordMix: Double?
        var splitOctaves: Bool?
        var haptics: HapticMode?
        var validMusic: Bool {
            guard scene.isPlayable, map.isPlayable, neural?.isPlayable ?? true,
                  (20...300).contains(tempo), [1, 2, 4, 8, 16].contains(bars),
                  (1...4).contains(arp?.octaves ?? 1) else { return false }
            return [volume, pressureCurve?.light, pressureCurve?.full, pressureCurve?.sensitivity,
                    arp?.gate, arp?.swing, arp?.spread, arp?.glide, flow?.mix, flow?.fill]
                .compactMap { $0 }.allSatisfy { (0...1).contains($0) }
        }
    }
    private static var defaultLoopFile: URL {
        #if APP_STORE
        // The store has a private container, separate from the direct build.
        let name = "InstruPad-Store"
        #else
        let name = Bundle.main.bundleIdentifier == "music.instrupad.InstruPad" ? "InstruPad" : "InstruPad-Development"
        #endif
        return URL.applicationSupportDirectory.appending(path: name + "/current.loop")
    }
    private func reserveVoices(_ takes: [[BeatEvent]]) {
        let highest = takes.lazy.joined().map { $0.hit.id }.max() ?? 0
        // Imported IDs can approach the reserved lesson range. Playback
        // has its own negative IDs and makeScore resolves take collisions.
        if highest < 90_000_000 { serial = max(serial, highest + 2) & ~1 }
    }

    /// The incoming performance has already passed file validation. Recheck
    /// recording here too, since a pass may have started during disk I/O.
    @MainActor func restorePerformance(_ incoming: PerformanceFile) throws {
        previousPerformance = try PerformanceFile(self)
        previousGuide = loop.guidedTake
        flushMix()
        capturing = false
        panic()
        if discovering { toggleDiscovery() }
        showingKeys = false
        showingPressure = false
        synthSlot = nil
        install(incoming, persist: true)
    }

    private func install(_ incoming: PerformanceFile, persist: Bool) {
        latchedTempo = nil
        scene = incoming.scene
        keymap = incoming.map
        splitOctaves = incoming.splitOctaves
        pressureCurve = incoming.pressure
        neural = incoming.neural
        echoBypassed = incoming.echoBypassed
        volume = incoming.master
        chordMix = incoming.chords
        loop.bpm = incoming.bpm
        loop.bars = incoming.bars
        flow = incoming.flow
        arp = incoming.arp
        showingDuet = flow.enabled
        loop.revoice(keymap)
        reserveVoices(incoming.takes)
        configure(seed: serial + 1)
        apply()
        loop.load(incoming.takes, persist: persist, instruments: incoming.instruments)
    }

    private var sessionSettings: Settings {
        Settings(
            scene: scene, map: keymap, volume: volume, raw: raw, tempo: loop.bpm, bars: loop.bars, mpe: mpe,
            neural: neural, neuralMPE: mpeRoute == .neural, frames: audio.preferredFrames,
            pressureCurve: pressureCurve,
            instruments: loop.instruments, mpeRoute: mpeRoute, echoBypassed: echoBypassed, flow: flow, arp: arp, chordMix: chordMix,
            splitOctaves: splitOctaves, haptics: haptics)
    }

    private func flushMix() {
        if mixSave != nil { save() }
    }

    private func scheduleMixSave() {
        mixSave?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.save() }
        mixSave = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: item)
    }

    func save() {
        mixSave?.cancel()
        mixSave = nil
        saveTicket &+= 1
        let ticket = saveTicket, settings = sessionSettings, revision = loop.revision
        let music = PerformanceFile(committed: self)
        disk.async { [weak self, sessions, preferences] in
            sessions.save(music, revision: revision, settings: settings, preferences: preferences)
            let problem = sessions.issue, available = sessions.copyInfo
            DispatchQueue.main.async {
                guard let self, self.saveTicket == ticket else { return }
                self.safetyCopyInfo = available
                if let problem { self.notice = "InstruPad couldn’t save your session. " + problem }
            }
        }
    }

    func readSafetyCopy() async throws -> PerformanceFile {
        try await withCheckedThrowingContinuation { done in
            disk.async { [sessions] in
                done.resume(with: Result { try sessions.readCopy() })
            }
        }
    }

    private var disk: DispatchQueue { sessions.queue }
    // Share the serial disk queue with autosave so a normal quit waits for
    // a confirmed Save As operation to finish replacing its destination.
    func writePerformance(_ snapshot: PerformanceFile, to url: URL) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            disk.async {
                do {
                    try snapshot.write(to: url)
                    done.resume()
                } catch {
                    done.resume(throwing: error)
                }
            }
        }
    }

    @discardableResult func close() -> String? {
        capturing = false
        panic()
        midiClock.select(.off, transport: loop.transport)
        save()
        // The quit delegate presents any error synchronously. Invalidate
        // queued notices before AppKit enters a nested alert run loop.
        saveTicket &+= 1
        let status = disk.sync { (sessions.issue, sessions.copyInfo) }
        safetyCopyInfo = status.1
        return status.0
    }
    // Save a new snapshot without applying it to any previously recorded takes.
    @discardableResult func saveNamedSound(_ title: String) -> Bool {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canNameSound(name) else { return false }
        naming = true
        scene.name = name
        naming = false
        favorite()
        return true
    }

    func canNameSound(_ name: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return !name.isEmpty && name.count <= 32 && !(Scene.library + favorites).contains {
            $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
        }
    }

    func favorite() {
        if starred { favorites.removeAll { $0 == scene } } else { favorites.append(scene) }
        preferences.set(try? JSONEncoder().encode(favorites), forKey: "sounds")
    }
    func apply() {
        appliedBPM = liveBPM
        rsSet(ptr, parameters)
    }
    func select(_ sound: Scene) {
        creatingDiscovery = false
        // Re-selecting a visible instrument is meaningful if the takes were
        // recorded with a different sound.
        selectedSlots = Set(sound.layers.indices)
        defer { selectedSlots = [] }
        scene = sound
    }
    func selectPatch(_ patch: Int, at index: Int, design: SynthDesign? = nil) {
        creatingDiscovery = false
        var layer = scene.layers[index]
        layer.patch = patch
        layer.design = design ?? layer.engine?.recipes.first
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
            guard !arp.captures(hit) else { continue }
            perform(edit, on: ptr)
            loop.record(edit)
        }
        for i in pedaled.indices {
            guard let edit = pedaled[i].mixSustained(scene.layers) else { continue }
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
        guard !midiClock.following else { return }
        let bpm = min(200, max(40, value))
        if latchedTempo != nil && bpm == loop.bpm {
            // A learned tempo may be just one step from the dial. In that
            // case Looper's usual change observer won't send an update.
            syncTempo(nil)
            player.transportChanged(loop.transport, following: loop.followsClock, setTempo: true)
        }
        loop.bpm = bpm
    }
    func togglePressure() {
        if pressureFit != nil { return cancelPressureFit() }
        calibrationHint = nil
        showingPressure.toggle()
    }

    func pressureShortcut(light: Bool) {
        cancelPressureFit()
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
        if tunePressureFit(step) { return }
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
            if !preferences.bool(forKey: "gestureLockExplained") && !AXIsProcessTrusted() {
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
                preferences.set(true, forKey: "gestureLockExplained")
                let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
            } else if beforePlaying && reply == .alertSecondButtonReturn {
                preferences.set(true, forKey: "gestureLockExplained")
                if self.fullscreen { self.capturing = true }
            }
        }
    }
    #endif
    func panic() {
        midiClock.cancelFollow()
        loop.stop()
        release()
        midi.panic()
        loop.strings = StringLights()
        rsPanic(ptr)
    }
    func release() {
        if capturing || pressureFit?.phase != .waiting { clearPressureFit() }
        hapticGuide = HapticGuide()
        live.active = false
        stopAudition()
        sustain = false
        configure(stop: true)
        arpStep = nil
        arpScore.removeAll()
        arpVoice = nil
        heldMotionHz = nil
        for id in hits.keys { end(id, immediate: true) }
        bendFree = false
        pitchHeld = false
        playingKeys.removeAll()
        heldChords.removeAll()
        chord.removeAll()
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
            guard playingKeys.remove(code) != nil else { return true }
        }
        defer { player.keysChanged(heldKeys) }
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
            playChord(i, code: code, down: down)
            return true
        }
        return false
    }

    // Number keys play one harmonic part. An overlap is legato, a fresh tap
    // after a lift is a new attack even with the sustain pedal down.
    private func playChord(_ index: Int, code: UInt16, down: Bool) {
        let outgoing = heldChords.last
        if down {
            heldChords.append((code, keymap.chord(index, after: chord)))
        } else {
            heldChords.removeAll { $0.code == code }
            guard outgoing?.code == code else { return }
        }
        guard let incoming = heldChords.last else {
            for n in chord.indices { end(.key(code, n)) }
            return
        }

        // A pedal can prolong the last voicing, never two conflicting ones.
        // Leave sustained melody and touch voices alone.
        for i in pedaled.indices.reversed() where pedaled[i].input == .chords {
            finish(pedaled.remove(at: i))
        }
        chord = incoming.pitches
        var common = [Int: Hit]()
        if let outgoing {
            for (n, pitch) in outgoing.pitches.enumerated() {
                guard let hit = hits.removeValue(forKey: .key(outgoing.code, n)) else { continue }
                if chord.contains(pitch) { common[pitch] = hit }
                else if !arp.captures(hit) { finish(hit) }
            }
        }

        // Preserve the power of a triad when an extension enters. Keep this
        // separate from strike velocity and editable layer gains.
        let level = sqrt(3 / Double(chord.count))
        for (n, pitch) in chord.enumerated() {
            let key = InputID.key(incoming.code, n)
            if var hit = common[pitch] {
                if hit.chordLevel != level {
                    hit.chordLevel = level
                    if !arp.captures(hit) { sound(hit, .move) }
                }
                hits[key] = hit
            } else {
                begin(
                    key, pitch: Double(pitch), x: keymap.chordLane(for: pitch).map(keymap.center) ?? 0.5,
                    y: 0.36 + Double(n) * 0.06, pressure: 0.43, input: .chords, chordLevel: level)
            }
        }
    }

    func begin(
        _ key: InputID, pitch: Double, x: Double, y: Double, pressure: Double, input: Routing,
        chordLevel: Double? = nil
    ) {
        guard hits[key] == nil else { return }
        stopAudition()
        serial += 2
        let velocity = unit(0.35 + pressure * 0.53 + y * 0.15)
        var layers = scene.layers
        for i in layers.indices where !layers[i].route.allows(input) { layers[i].enabled = false }
        let hit = Hit(
            id: serial, pitch: pitch, velocity: velocity, pressure: pressure, slide: y, x: x, layers: layers,
            source: keymap, input: input, chordLevel: chordLevel)
        hits[key] = hit
        guard !arp.captures(hit) else { return }
        playDirect(hit)
    }
    private func playDirect(_ hit: Hit) {
        sound(hit, .on)
        midi.begin(hit.id, pitch: hit.pitch, velocity: hit.velocity, pressure: hit.pressure, slide: hit.slide)
        if flow.enabled { flowTrace.add(hit, at: ProcessInfo.processInfo.systemUptime) }
    }
    private func sound(_ hit: Hit, _ kind: BeatEvent.Kind) {
        let event = BeatEvent(beat: 0, kind: kind, hit: hit)
        // Position the shared LFO before the first keyboard attack, even
        // if the audio thread drains commands during this downbeat.
        if loop.armed && !loop.playing && kind == .on {
            loop.record(event)
            perform(event, on: ptr)
        } else {
            perform(event, on: ptr)
            loop.record(event)
        }
    }
    func refreshPressure() { configure() }

    private func configure(seed: Int? = nil, stop: Bool = false) {
        player.configure(
            HandConfig(
                map: keymap, layers: scene.layers, settings: neural, free: bendFree, pedal: sustain && !arp.capturesPad,
                pitchHeld: pitchHeld, splitOctaves: splitOctaves, pressureCurve: effectivePressureCurve,
                palette: scene.palette, blend: scene.blend),
            seed: seed, stop: stop)
    }
    private func mirror(_ changes: [HandPipeline.Change], _ active: [Int: Hit]) {
        clicks.consume(changes, active: active)
        if haptics != .off, capturing, window?.isKeyWindow == true,
            let cue = hapticGuide.consume(
                changes, active: active, map: keymap, mode: haptics,
                clicks: clicks, now: ProcessInfo.processInfo.systemUptime)
        {
            HapticGuide.play(cue)
        }
        for batch in changes {
            if batch.contactsOnly { continue }
            if batch.isArp {
                arpStep = batch.arpStep
                arpScore = batch.arpScore
            }
            if let meter = batch.meter {
                flowTrace.meter = meter
                let free = flow.enabled && flow.latch && !loop.playing && !loop.followsClock
                syncTempo(free ? meter.grid?.bpm : nil)
            }
            for event in batch.events {
                let hit = event.hit
                if batch.isArp {
                    arpVoice = event.kind == .off ? nil : hit
                }
                if flow.enabled && (event.kind == .on || event.repeatAttack || (event.kind == .move && hit.strikes != nil)) {
                    flowTrace.add(hit, at: batch.time)
                }
                // Drum lanes are unpitched and must not steal MPE channels.
                if hit.flowPart == .rhythm {
                    loop.record(event, at: batch.time)
                    continue
                }
                let (pressure, slide) = hit.mpeExpression(route: mpeRoute)
                if event.kind == .off {
                    midi.end(hit.id)
                } else if event.startsNote {
                    let backing = hit.flowPart != nil
                    let velocity = backing ? hit.velocity * unit(flow.mix) : hit.velocity
                    midi.begin(
                        hit.id, pitch: hit.soundingPitch, velocity: velocity, pressure: pressure, slide: slide,
                        accompaniment: backing)
                } else {
                    midi.move(hit.id, pitch: hit.soundingPitch, pressure: pressure, slide: slide)
                }
                loop.record(event, at: batch.time)
            }
        }
        if neural.lfoSource == .hold,
            let hz = active.first?.value.neural?.articulation?.lfo?.hz {
            let rounded = (Double(hz) * 10).rounded() / 10
            if heldMotionHz != rounded { heldMotionHz = rounded }
        }
        if !active.isEmpty { stopAudition() }
        hits = hits.filter {
            if case .audition = $0.key { return true }
            if case .key = $0.key { return true }
            return false
        }
        for (id, hit) in active { hits[id == HandPipeline.mouse ? .mouse : .finger(id)] = hit }
        // A successful fit can reconfigure and drain the queue again. Finish
        // recording this batch and updating the hand before changing the curve.
        if pressureFit != nil && capturing { updatePressureFit(changes) }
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
        guard !arp.captures(hit) else { return }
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
        // A first take isn't counted until it finishes. Loading a demo
        // during that window would finalize the take and then replace it.
        guard loop.count == 0, !loop.playing, !loop.armed else { return }
        loop.bars = 4
        loop.load([scene.name == Scene.undertow.name ? Bounce.undertow() : Bounce.demo])
        loop.play()
    }
    func playStop() {
        if loop.playing {
            loop.pause()
        } else if loop.followsClock {
            notice = "Waiting for MIDI Start or Continue. Turn off Follow in MIDI clock to play locally."
        } else if loop.count == 0 && !loop.armed && !loop.paused && midiClock.route == .off {
            if loop.canRedo {
                notice = "Press ⇧⌘Z to restore the last take. Loading a demo from the loop menu clears redo."
            } else {
                demo()
            }
        } else {
            loop.play()
        }
    }
    func export() {
        guard loop.count > 0, canTransfer else { return }
        guard loop.instruments.indices.contains(where: loop.isTakeAudible) else {
            notice = "All takes are silent. Open the take mixer with ⌘T and turn up or unmute a take before exporting."
            return
        }
        capturing = false
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.wav]
        panel.nameFieldStringValue = scene.name + ".wav"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        exporting = true
        let score = loop.score
        let beats = loop.beats
        let bpm = loop.bpm
        let settings = exportParameters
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
            if let self, self.creatingDiscovery {
                self.creatingDiscovery = false
                if self.discovering && !self.timbreBank.isEmpty { self.createDiscovery() }
            }
        }
    }

    func toggleDiscovery() {
        stopAudition()
        live.active = false
        creatingDiscovery = false
        discovering.toggle()
        if discovering {
            showingPressure = false
            showingDuet = false
            prepareTimbres()
        }
        comparison.removeAll()
        ahead.removeAll()
    }

    private func saveDiscovery() {
        if let data = try? JSONEncoder().encode(discovery) {
            preferences.set(data, forKey: Self.trainingKey)
        }
    }

    func rateSound(_ liked: Bool) {
        if vote == liked { discovery.unrate(scene) } else { discovery.rate(scene, liked: liked) }
        // A correction should influence the very next draw.
        ahead.removeAll()
        saveDiscovery()
    }

    /// Make always draws from the current ratings. Browsing forward after
    /// Back still recalls the exact patch for a two-way comparison.
    func createDiscovery() {
        live.active = false
        if !discovering { toggleDiscovery() }
        ahead.removeAll()
        browse(forward: true)
    }

    func browse(forward: Bool) {
        if forward {
            guard !timbreBank.isEmpty else {
                creatingDiscovery = discovering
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
        startPreview()
    }

    func auditionClick(_ stage: Int) {
        guard mayAudition, (1...2).contains(stage) else { return }
        stopAudition()
        startPreview(stage: stage)
    }

    private func startPreview(stage: Int? = nil) {
        if flow.enabled { player.cancelDuet() }
        auditionHand = HandEngine()
        auditionHand.serial = 100_000_000
        auditionHand.transport = FlowTransport(bpm: loop.bpm)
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
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            if let stage { self.previewClick(stage, at: elapsed) }
            else { self.previewFrame(elapsed) }
        }
        auditionTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    // Hold the exact same contact and calibrated load across the two
    // thresholds. Preview is local only and never goes to the looper or MIDI.
    private func previewClick(_ target: Int, at time: Double) {
        let duration = target == 2 ? 2.8 : 1.8
        guard time < duration, mayAudition else { return stopAudition() }
        let stage = time < 0.45 || time > duration - 0.32 ? 0 : target == 2 && time >= 1.20 && time < 2.1 ? 2 : 1
        let previous = hits[.audition]?.neural?.click?.stage ?? 0
        if previous < stage { clicks.preview(stage) }
        auditionHand.config.settings = neural
        let finger = PadFinger(
            id: 1, x: keymap.center(min(keymap.scale.steps.count, keymap.count - 1)), y: 0.48,
            pressure: 0.74, area: 0.36, deepPress: stage == 2 ? 1 : 0,
            timestamp: time, pressureStage: stage)
        for e in auditionHand.frame([finger], at: time) { perform(e, on: ptr) }
        hits[.audition] = auditionHand.active[1]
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

    func listenToLesson(_ score: [BeatEvent]) {
        guard mayPlayLesson else { return }
        stopAudition()
        lessonAudio.play(score, on: self)
    }

    func listenToPractice(_ practice: LayerPractice) {
        guard mayPlayLesson else { return }
        stopAudition()
        lessonAudio.play(practice.score(keymap), on: self, practice: practice)
    }

    private func stopAudition() {
        lessonAudio.stop()
        guard auditioning else { return }
        auditioning = false
        auditionTimer?.invalidate()
        auditionTimer = nil
        for e in auditionHand.reset() { perform(e, on: ptr) }
        hits[.audition] = nil
    }
}
