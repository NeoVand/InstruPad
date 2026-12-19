import SwiftUI

enum SynthPage: Int, Identifiable {
    case browse, edit
    var id: Int { rawValue }
}

/// The instrument face and sliders open different pages of a single editor.
/// Keep the browser selection separate from the loaded sound so browsing
/// engine families won't interrupt a playing note.
struct SynthEditor: View {
    @Bindable var s: Studio
    let index: Int
    @Environment(\.dismiss) private var dismiss
    @State private var page: SynthPage
    @State private var group: VoiceGroup
    @State private var original: Layer

    init(s: Studio, index: Int, page: SynthPage) {
        self.s = s
        self.index = index
        let layer = s.scene.layers[index]
        _original = State(initialValue: layer)
        _group = State(initialValue: VoiceGroup(layer))
        _page = State(initialValue: page)
    }

    private var layer: Layer { s.scene.layers[index] }
    private var hue: Color { Bank.layer(index).light }
    private var changed: Bool { original.patch != layer.patch || original.design != layer.design }
    private var design: Binding<SynthDesign> {
        Binding(get: { layer.settings }, set: { s.scene.layers[index].design = $0 })
    }

    var body: some View {
        VStack(spacing: 7) {
            header
            Groove()
            Group {
                if page == .browse {
                    VoiceBrowser(s: s, index: index, group: $group)
                } else {
                    ToneEditor(s: s, layer: layer, settings: design) { page = .browse }
                }
            }.frame(height: 298)
            Groove()
            toolbar
        }
        .frame(width: 524)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(
            LinearGradient(colors: [Color(hex: 0x142734), .coast], startPoint: .top, endPoint: .bottom)
                .overlay(RadialGradient(colors: [hue.opacity(0.07), .clear], center: .topLeading,
                                        startRadius: 0, endRadius: 325))
        )
        .font(.system(size: 13, weight: .medium, design: .rounded))
        .consoleBank(.layer(index)).tint(hue).buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Etch("Layer " + ["A", "B", "C"][index], 12, 1.2).foregroundStyle(hue).fixedSize()
            Text(layer.name).font(.system(size: 18, weight: .semibold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.78)
            Spacer(minLength: 2)
            HStack(spacing: 1) {
                tab(.browse, "Browse", "square.grid.2x2")
                tab(.edit, "Edit", "slider.horizontal.3")
            }.background(Color.keySurface, in: Capsule())
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 17)).frame(width: 26, height: 28)
            }.accessibilityLabel("Close layer editor").help("Close editor and keep changes")
        }.frame(height: 32)
    }

    private func tab(_ tab: SynthPage, _ label: String, _ icon: String) -> some View {
        Button {
            if tab == .browse { group = VoiceGroup(layer) }
            page = tab
        } label: {
            Label(label, systemImage: icon).padding(.horizontal, 12).frame(height: 28)
        }.buttonStyle(HardwareKey(lit: tab == page, subtle: true))
            .accessibilityAddTraits(tab == page ? .isSelected : [])
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            VoicePreview(s: s, index: index, original: original, changed: changed)
            Spacer(minLength: 6)
            Button { vary() } label: {
                Label("Vary", systemImage: "dice").padding(.horizontal, 10).frame(height: 29)
            }.buttonStyle(HardwareKey())
                .help("Try a small change to the current voice. The other layers stay the same.")
            Button {
                s.scene.layers[index] = original
                group = VoiceGroup(original)
            } label: {
                Label("Revert", systemImage: "arrow.uturn.backward")
                    .padding(.horizontal, 10).frame(height: 29)
            }.buttonStyle(HardwareKey(subtle: true)).disabled(layer == original)
                .help("Restore the layer as it was when you opened the editor")
            Menu {
                ForEach(s.scene.layers.indices.filter { $0 != index }, id: \.self) { target in
                    let name = ["A", "B", "C"][target]
                    Button("Layer \(name)  ·  \(s.scene.layers[target].name)") {
                        s.selectPatch(layer.patch, at: target, design: layer.design)
                    }
                }
            } label: {
                Label("Copy to", systemImage: "square.on.square").frame(height: 29)
            }.cleanMenu().help("Copy this voice to another layer, keeping its pan, level, routing and octave")
        }.frame(height: 31)
    }

    private func vary() {
        var d = layer.settings
        func nearby(_ x: Double, _ range: Double) -> Double {
            Double.random(in: max(0, x - range)...min(1, x + range))
        }
        if layer.engine != nil {
            d.macros = d.macros.map { nearby($0, 0.105) }
        } else if d.filter == .off {
            d.filter = .low
            d.cutoff = 0.54
        }
        if d.filter != .off {
            d.cutoff = nearby(d.cutoff, 0.08)
            d.resonance = nearby(d.resonance, 0.12)
            d.sweep = nearby(d.sweep, 0.1)
        }
        if d.depth > 0 { d.depth = nearby(d.depth, 0.08) }
        design.wrappedValue = d
        page = .edit
    }
}

/// A short local reference note at a matched level. Never touch the user's
/// loop or send MIDI. Comparing a sound never edits the mix, even briefly.
private struct VoicePreview: View {
    let s: Studio
    let index: Int
    let original: Layer
    let changed: Bool
    @State private var note: Hit?
    @State private var before = false
    @State private var token: UUID?
    private var layer: Layer { s.scene.layers[index] }

    var body: some View {
        HStack(spacing: 5) {
            listen(false, "Listen").help("Hear just this instrument at a reference level")
            listen(true, "Before").disabled(!changed && !(before && note != nil))
                .help("Compare with \(original.name) as it sounded when you opened the editor")
        }
        .disabled(!s.mayAudition)
        .task(id: token) {
            guard let id = token else { return }
            do { try await Task.sleep(for: .seconds(2.5)) } catch { return }
            if token == id { stop() }
        }
        .onChange(of: layer) {
            guard let old = note, !before else { return }
            let next = hit(layer)
            switchLayers(from: old, to: next, on: s.audio.synth.ptr)
            note = next
        }
        .onChange(of: s.mayAudition) { if !s.mayAudition { stop() } }
        .onChange(of: s.capturing) { if s.capturing { stop() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in stop() }
        .onDisappear { stop() }
    }

    private func hit(_ source: Layer) -> Hit {
        var layers = Array(repeating: Layer(0, 0, on: false), count: 3)
        layers[index] = source
        layers[index].enabled = true
        layers[index].gain = 0.54
        layers[index].route = .both
        let lane = min(s.keymap.scale.steps.count, s.keymap.count - 1)
        return Hit(id: 110_000_000, pitch: Double(s.keymap.pitch(lane)), velocity: 0.73,
                   pressure: 0.64, slide: 0.52, x: s.keymap.center(lane), layers: layers, input: .keys)
    }

    private func listen(_ compare: Bool, _ label: String) -> some View {
        let active = note != nil && before == compare
        let symbol = active ? "stop.fill" : (compare ? "clock.arrow.circlepath" : "headphones")
        return Button {
            stop()
            guard !active else { return }
            before = compare
            let event = hit(compare ? original : layer)
            perform(BeatEvent(beat: 0, kind: .on, hit: event), on: s.audio.synth.ptr)
            note = event
            token = UUID()
        } label: {
            Label(active ? "Stop" : label, systemImage: symbol).frame(width: 86, height: 29)
        }.buttonStyle(HardwareKey(lit: active))
    }

    private func stop() {
        guard let note else { return }
        perform(BeatEvent(beat: 0, kind: .off, hit: note), on: s.audio.synth.ptr)
        self.note = nil
        token = nil
    }
}

private enum VoiceGroup: Hashable {
    case engine(SynthEngine), classic, neural, acoustic, saved

    static let all = SynthEngine.allCases.map(VoiceGroup.engine) + [.classic, .neural, .acoustic]

    init(_ layer: Layer) {
        if let engine = layer.engine { self = .engine(engine) }
        else if Acoustic.instruments.contains(layer.patch) { self = .acoustic }
        else if [18, 16].contains(layer.patch) { self = .neural }
        else { self = .classic }
    }

    var title: String {
        switch self {
        case .engine(let engine): return engine.title
        case .classic: return "Originals"
        case .neural: return "Neural"
        case .acoustic: return "Acoustic"
        case .saved: return "Saved"
        }
    }

    var symbol: String {
        switch self {
        case .engine(let engine): return engine.symbol
        case .classic: return "waveform.path.ecg"
        case .neural: return "brain.head.profile"
        case .acoustic: return "guitars"
        case .saved: return "heart"
        }
    }

    var hint: String {
        switch self {
        case .engine(let engine): return engine.hint
        case .classic: return "InstruPad’s original synths. Try adding a filter or a tempo-synced LFO in Edit."
        case .neural: return "Touch controls the harmonics of Undertow and the strings of Silk."
        case .acoustic: return "Recorded instruments. Blend a bow, breath or hammer with any synth."
        case .saved: return "Bring in one voice from a favorite. The current level, pan, octave and routing stay in place."
        }
    }

    var patches: [Int] {
        switch self {
        case .classic: return Array(0..<12)
        case .neural: return [18, 16]
        case .acoustic: return Acoustic.instruments
        case .engine, .saved: return []
        }
    }
}

private struct VoiceBrowser: View {
    let s: Studio
    let index: Int
    @Binding var group: VoiceGroup
    @Environment(\.bank) private var bank
    private var layer: Layer { s.scene.layers[index] }
    private var groups: [VoiceGroup] { s.favorites.isEmpty ? VoiceGroup.all : [.saved] + VoiceGroup.all }

    private struct SavedVoice {
        let layer: Layer
        let source: String
    }

    private var saved: [SavedVoice] {
        var result = [SavedVoice]()
        for scene in s.favorites.reversed() {
            for (slot, sound) in scene.layers.prefix(3).enumerated() {
                if result.contains(where: { $0.layer.patch == sound.patch && $0.layer.design == sound.design }) {
                    continue
                }
                result.append(SavedVoice(layer: sound, source: scene.name + " · " + ["A", "B", "C"][slot]))
            }
        }
        return result
    }

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                ForEach(groups, id: \.self) { family in
                    if family == .classic { Groove().padding(.vertical, 4) }
                    Button { group = family } label: {
                        HStack(spacing: 8) {
                            Image(systemName: family.symbol).font(.system(size: 13)).frame(width: 18)
                            Text(family.title).lineLimit(1)
                            Spacer(minLength: 0)
                            Circle().fill(bank.light).frame(width: 5, height: 5)
                                .opacity(VoiceGroup(layer) == family ? 1 : 0)
                        }.padding(.horizontal, 9).frame(height: s.favorites.isEmpty ? 24 : 22)
                    }.buttonStyle(HardwareKey(lit: group == family, subtle: true))
                        .accessibilityLabel(family.title)
                        .accessibilityAddTraits(group == family ? .isSelected : [])
                }
            }.frame(width: 143)
            Groove(vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Text(group.title).font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(bank.light)
                Text(group.hint).font(.system(size: 13)).foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true).frame(height: 36, alignment: .topLeading)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                        if case let .engine(engine) = group {
                            ForEach(engine.recipes, id: \.name) { d in
                                sound(engine.rawValue, d)
                            }
                        } else if group == .saved {
                            let voices = saved
                            ForEach(voices.indices, id: \.self) { i in
                                let voice = voices[i]
                                sound(voice.layer.patch, voice.layer.design, source: voice.source)
                            }
                        } else {
                            ForEach(group.patches, id: \.self) { p in
                                sound(p, nil)
                            }
                        }
                    }
                }.id(group)
            }
        }
    }

    private func sound(_ patch: Int, _ settings: SynthDesign?, source: String? = nil) -> some View {
        let title = settings?.name ?? Scene.patches[patch]
        let match = patch == layer.patch && (source == nil ? layer.name == title : layer.design == settings)
        let detail = source ?? settings.map {
            $0.filter.rawValue + ($0.depth > 0 ? " · " + $0.wave.rawValue : "")
        }
        let height: CGFloat
        if case let .engine(engine) = group { height = engine.recipes.count > 8 ? 40 : 49 }
        else { height = source == nil ? 33 : 43 }
        return Button {
            s.selectPatch(patch, at: index, design: settings)
        } label: {
            HStack(spacing: 5) {
                if match { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.78)
                    if let detail {
                        Text(detail).font(.system(size: 11)).foregroundStyle(Color.muted)
                            .lineLimit(1).minimumScaleFactor(0.88)
                    }
                }
                Spacer(minLength: 0)
                if let settings, source == nil {
                    HStack(alignment: .center, spacing: 2) {
                        ForEach(settings.macros.indices, id: \.self) { i in
                            Capsule().fill(bank.light.opacity(match ? 1 : 0.56))
                                .frame(width: 3, height: 3 + 14 * unit(settings.macros[i]))
                        }
                    }.accessibilityHidden(true)
                }
            }.padding(.horizontal, 11).frame(height: height).contentShape(Rectangle())
        }.buttonStyle(HardwareKey(lit: match))
            .disabled(Acoustic.instruments.contains(patch) && !s.audio.synth.instruments.contains(patch))
            .accessibilityLabel(detail.map { "\(title), \($0)" } ?? title)
            .accessibilityAddTraits(match ? .isSelected : [])
    }
}

private enum SynthFocus: String, CaseIterable {
    case sound = "Voice", tone = "Filter", motion = "LFO"
}

/// Bring one row of the full editor into the performance surface. The live
/// keyboard also drives this view so the highlighted controls are audible.
struct SynthStrip: View {
    @Bindable var s: Studio
    let index: Int
    @State private var tab: SynthFocus?
    @State private var editor: SynthPage?
    private var layer: Layer { s.scene.layers[index] }
    private var focus: SynthFocus {
        if s.live.editingLayer == index {
            let p = s.live.parameter
            if p.macroTitle != nil && layer.engine != nil { return .sound }
            return ["LFO shape", "Route", "LFO amount", "Speed", "LFO sync"].contains(p.name) ? .motion : .tone
        }
        if tab == .sound && layer.engine == nil { return .tone }
        return tab ?? (layer.engine == nil ? .tone : .sound)
    }

    var body: some View {
        let hue = Bank.layer(index).light
        VStack(spacing: 8) {
            HStack(spacing: 9) {
                Button { editor = .browse } label: {
                    HStack(spacing: 6) {
                        Etch("ABC".map(String.init)[index], 13, 1)
                        Text(layer.name).font(.system(size: 16, weight: .semibold, design: .rounded))
                            .lineLimit(1).minimumScaleFactor(0.75)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                    }.foregroundStyle(hue).contentShape(Rectangle())
                }.help("Choose a voice for this layer")
                Spacer(minLength: 3)
                ForEach(SynthFocus.allCases.filter { layer.engine != nil || $0 != .sound }, id: \.self) { page in
                    Button { tab = page } label: {
                        Text(page.rawValue).frame(width: 60, height: 27)
                    }.buttonStyle(HardwareKey(lit: page == focus, subtle: true))
                        .accessibilityAddTraits(page == focus ? .isSelected : [])
                }
                Spacer(minLength: 3)
                Button { editor = .edit } label: {
                    Label("Full edit", systemImage: "arrow.up.left.and.arrow.down.right").frame(width: 92, height: 27)
                }.buttonStyle(HardwareKey(subtle: true))
                    .help("Compare, vary, copy and edit all controls together")
                Button { s.focusSynth(index) } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 17)).frame(width: 28, height: 27)
                }.accessibilityLabel("Close synth controls")
            }.frame(height: 30)
            ToneEditor(s: s, layer: layer, settings: Binding(
                get: { layer.settings }, set: { s.scene.layers[index].design = $0 }
            ), browse: { editor = .browse }, focus: focus)
        }.padding(.horizontal, 19).frame(width: 650, height: 154)
            .consoleBank(.layer(index)).font(.system(size: 13, weight: .semibold, design: .rounded))
            .popover(item: $editor) { SynthEditor(s: s, index: index, page: $0) }
    }
}

private struct ToneEditor: View {
    let s: Studio
    let layer: Layer
    @Binding var settings: SynthDesign
    let browse: () -> Void
    var focus: SynthFocus? = nil
    @Environment(\.bank) private var bank

    private var baseline: SynthDesign {
        layer.engine?.recipes.first(where: { $0.name == settings.name }) ?? SynthDesign(name: layer.name)
    }

    var body: some View {
        VStack(spacing: 6) {
            if focus == nil || focus == .sound { oscillator }
            if focus == nil { Groove() }
            if focus == nil || focus == .tone { filter }
            if focus == nil { Groove() }
            if focus == nil || focus == .motion { lfo }
        }
    }

    private var oscillator: some View {
        HStack(spacing: 8) {
            let group = VoiceGroup(layer)
            VStack(alignment: .leading, spacing: 5) {
                Button(action: browse) {
                    HStack(spacing: 6) {
                        Image(systemName: group.symbol)
                        Text(group.title).fontWeight(.semibold)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                    }.foregroundStyle(bank.light).frame(height: 22)
                }.help("Browse instruments")
                Text(group.hint).foregroundStyle(Color.muted).font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
            }.frame(width: 171, alignment: .leading)
            if let engine = layer.engine {
                ForEach(engine.labels.indices, id: \.self) { slot in
                    dial(engine.labels[slot], macro(slot), baseline.macros[slot])
                }
            } else {
                TimbreLandscape(layer: layer).padding(.horizontal, 12).frame(height: 56)
            }
        }.frame(height: 92)
    }

    private func macro(_ slot: Int) -> Binding<Double> {
        Binding(get: {
            settings.macros.indices.contains(slot) ? settings.macros[slot] : 0.5
        }, set: { value in
            var d = settings
            while d.macros.count <= slot { d.macros.append(0.5) }
            d.macros[slot] = value
            settings = d
        })
    }

    private func dial(
        _ name: String, _ amount: Binding<Double>, _ reset: Double,
        format: @escaping (Double) -> String = { String(format: "%.0f%%", 100 * $0) }
    ) -> some View {
        VStack(spacing: 2) {
            MetalKnob(name, amount, reset, 57, format: format)
            Text(format(amount.wrappedValue)).monospacedDigit()
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(bank.light)
                .accessibilityHidden(true)
        }.frame(maxWidth: .infinity)
    }

    private func menu<T: RawRepresentable & Hashable>(
        _ name: String, _ selection: Binding<T>, _ choices: [T], width: CGFloat = 104,
        label: @escaping (T) -> String = { $0.rawValue }
    ) -> some View where T.RawValue == String {
        let value = label(selection.wrappedValue)
        return PanelPicker(name: name, value: value) {
            HStack(spacing: 5) {
                Text(value).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.muted)
            }.padding(.horizontal, 10).frame(width: width, height: 27)
                .background(Color.keySurface, in: Capsule())
        } choices: {
            ForEach(choices, id: \.self) { choice in
                ChoiceRow(label(choice), selected: choice == selection.wrappedValue) {
                    selection.wrappedValue = choice
                }
            }
        }
    }

    private var filter: some View {
        HStack(spacing: 8) {
            VStack(spacing: 5) {
                HStack {
                    Etch("Filter", 11, 1)
                    Spacer(minLength: 0)
                    menu("Filter type", $settings.filter, ToneFilter.allCases)
                }
                ToneTrace(settings: settings, isLFO: false)
            }.frame(width: 171)
            dial("Cutoff", filterValue(\.cutoff), baseline.cutoff) { v in
                let hz = 48 * exp2(8.3 * v)
                return hz >= 1000 ? String(format: "%.1f kHz", hz / 1000) : String(format: "%.0f Hz", hz)
            }
            dial("Resonance", filterValue(\.resonance), baseline.resonance)
            dial("Sweep", filterValue(\.sweep), baseline.sweep) { v in
                let octaves = (8 * (v - 0.5) * 10).rounded() / 10
                return octaves == 0 ? "0 oct" : String(format: "%+.1f oct", octaves)
            }
        }.frame(height: 92)
    }

    /// The first cutoff gesture on a bypassed layer should have an audible effect.
    private func filterValue(_ path: WritableKeyPath<SynthDesign, Double>) -> Binding<Double> {
        Binding(get: { settings[keyPath: path] }, set: { value in
            var d = settings
            d[keyPath: path] = value
            if d.filter == .off { d.filter = .low }
            settings = d
        })
    }

    private var destination: Binding<ModTarget> {
        Binding(get: { settings.target }, set: { value in
            var d = settings
            d.target = value
            if d.depth > 0 && value == .cutoff && d.filter == .off { d.filter = .low }
            settings = d
        })
    }

    private var depth: Binding<Double> {
        Binding(get: { settings.depth }, set: { value in
            var d = settings
            d.depth = value
            if d.depth > 0 && d.target == .cutoff && d.filter == .off { d.filter = .low }
            settings = d
        })
    }

    private var lfo: some View {
        HStack(spacing: 8) {
            VStack(spacing: 5) {
                HStack {
                    Etch("LFO", 11, 1)
                    Spacer(minLength: 0)
                    menu("LFO wave", $settings.wave, ModWave.allCases)
                }
                ToneTrace(settings: settings, isLFO: true, studio: s)
            }.frame(width: 171)
            VStack(spacing: 5) {
                Etch("Rate", 11, 1).foregroundStyle(Color.muted)
                menu("LFO rate", $settings.rate, ModRate.allCases, width: 96)
                LayerSyncSwitch(selection: $settings.syncMode).padding(.top, 5)
            }.frame(maxWidth: .infinity)
            VStack(spacing: 5) {
                Etch("Target", 11, 1).foregroundStyle(Color.muted)
                let targets = ModTarget.allCases.filter { layer.engine != nil || $0.macroIndex == nil }
                menu("LFO target", destination, targets) { choice in
                    if let i = choice.macroIndex, let engine = layer.engine { return engine.labels[i] }
                    return choice.rawValue
                }
                Text(settings.syncMode == .grid ? "One shared beat" : "Restart per key")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .lineLimit(1).foregroundStyle(Color.muted).frame(height: 25).padding(.top, 5)
            }.frame(maxWidth: .infinity)
            dial("Amount", depth, baseline.depth)
        }.frame(height: 92)
    }
}

/// The same two positions on the layer panel and in the practice example.
struct LayerSyncSwitch: View {
    @Binding var selection: ModSync
    @Environment(\.liveName) private var liveName
    @Environment(\.bank) private var bank

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ModSync.allCases, id: \.self) { mode in
                let description = mode == .note
                    ? "Restart this layer’s LFO with each new note."
                    : "Share one LFO cycle across chords and arpeggio steps."
                Button { selection = mode } label: {
                    Text(mode.rawValue).font(.system(size: 12, weight: .semibold, design: .rounded))
                        .frame(width: 48, height: 25)
                }
                .buttonStyle(HardwareKey(lit: selection == mode, subtle: true))
                .accessibilityAddTraits(selection == mode ? .isSelected : [])
                .accessibilityHint(description).help(description)
            }
        }
        .background(Color.keySurface, in: Capsule())
        .overlay {
            if liveName == "LFO sync" {
                RoundedRectangle(cornerRadius: 12.5, style: .circular)
                    .stroke(bank.light.opacity(0.68), lineWidth: 1).allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Layer LFO sync")
    }
}

extension ModRate {
    // An integer number of cycles keeps dotted rates in phase when the
    // cursor wraps. Hold and drift need several samples to show the shape.
    func traceCycles(_ wave: ModWave) -> Double {
        max(wave == .random || wave == .drift ? 4 : 1, ceil(2 / beats))
    }

    func tracePosition(at beat: Double, wave: ModWave) -> Double {
        let windows = beat / (beats * traceCycles(wave))
        return windows - floor(windows)
    }
}

/// Small-signal filter response and a tempo-relative LFO trace. The dotted
/// response shows the attack end of a sweep, the solid one the resting cutoff.
struct ToneTrace: View {
    let settings: SynthDesign
    let isLFO: Bool
    var studio: Studio?
    @Environment(\.bank) private var bank
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func response(_ x: Double, corner: Double) -> Double {
        let r = exp2((x - corner) * 8.3)
        let r2 = r * r, k = 1.49 - 1.22 * settings.resonance
        let divisor = hypot(1 - r2, r * k)
        let gain: Double
        switch settings.filter {
        case .off: gain = 1
        case .low: gain = 1 / divisor
        case .high: gain = r2 / divisor
        case .band: gain = (k + 0.38) * r / divisor
        case .notch: gain = abs(1 - r2) / divisor
        case .ladder:
            let feedback = 3.76 * settings.resonance
            gain = (1 + 0.42 * feedback) / hypot(1 - 6 * r2 + r2 * r2 + feedback, 4 * r * (1 - r2))
        }
        return unit((20 * log10(max(gain, 0.001)) + 33) / 48)
    }

    private func wave(_ x: Double) -> Double {
        let position = x * settings.rate.traceCycles(settings.wave)
        let phase = position - floor(position)
        let value: Double
        switch settings.wave {
        case .sine: value = sin(2 * Double.pi * phase)
        case .triangle: value = 1 - 4 * abs(phase - 0.5)
        case .pulse: value = phase < 0.5 ? 1 : -1
        case .ramp: value = 2 * phase - 1
        case .duck: value = 1 - 2 * pow(1 - phase, 3)
        case .random, .drift:
            let n = floor(position)
            let a = sin(4 * n), b = sin(4 * (n + 1))
            value = settings.wave == .random ? b : a + (b - a) * phase * phase * (3 - 2 * phase)
        }
        return 0.5 + (0.16 + settings.depth * 0.33) * value
    }

    var body: some View {
        let tint = bank.light
        let bypass = isLFO ? settings.depth == 0 : settings.filter == .off
        return Canvas { context, size in
            let w = size.width, h = size.height - 8
            let color = bypass ? Color.muted.opacity(0.55) : tint
            for y in [4, size.height * 0.5, size.height - 4] {
                var rail = Path()
                rail.move(to: CGPoint(x: 0, y: y))
                rail.addLine(to: CGPoint(x: w, y: y))
                context.stroke(rail, with: .color(.white.opacity(0.14)), style: StrokeStyle(lineWidth: 1, dash: [1, 5]))
            }
            func trace(_ corner: Double) -> Path {
                var p = Path()
                for i in 0...340 {
                    let x = Double(i) / 340
                    let y = isLFO ? wave(x) : response(x, corner: corner)
                    let point = CGPoint(x: x * w, y: 4 + (1 - y) * h)
                    if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
                }
                return p
            }
            let line = trace(settings.cutoff)
            var fill = line
            fill.addLine(to: CGPoint(x: w, y: h + 4))
            fill.addLine(to: CGPoint(x: 0, y: h + 4))
            fill.closeSubpath()
            context.fill(fill, with: .linearGradient(Gradient(colors: [color.opacity(0.3), .clear]),
                         startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            if !isLFO && !bypass {
                let attack = settings.cutoff + 8 * (settings.sweep - 0.5) / 8.3
                if abs(attack - settings.cutoff) > 0.02 {
                    context.stroke(trace(attack), with: .color(tint.opacity(0.5)),
                                   style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                }
                let y = 4 + (1 - response(settings.cutoff, corner: settings.cutoff)) * h
                let dot = CGRect(x: w * settings.cutoff - 2.5, y: y - 2.5, width: 5, height: 5)
                context.fill(Path(ellipseIn: dot), with: .color(.white))
            }
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
        .frame(height: 51)
        .overlay {
            if isLFO, !bypass, settings.syncMode == .grid, !reduceMotion, let studio {
                cursor(studio, tint: tint)
            }
        }
        .accessibilityHidden(true)
    }

    // Only the cursor refreshes. Sample the very same curve as the static
    // trace. Random and Drift have illustrative contours, so show time alone.
    private func cursor(_ studio: Studio, tint: Color) -> some View {
        GeometryReader { geometry in
            TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
                let beat = studio.gridBeat
                let x = settings.rate.tracePosition(at: beat, wave: settings.wave)
                let w = geometry.size.width, h = geometry.size.height - 8
                ZStack {
                    Rectangle().fill(tint.opacity(0.52)).frame(width: 1, height: h)
                        .position(x: x * w, y: 4 + h / 2)
                    if settings.wave != .random && settings.wave != .drift {
                        Circle().fill(Color.pearl).frame(width: 6, height: 6)
                            .shadow(color: tint, radius: 3)
                            .position(x: x * w, y: 4 + (1 - wave(x)) * h)
                    }
                }
            }
        }.allowsHitTesting(false)
    }
}
