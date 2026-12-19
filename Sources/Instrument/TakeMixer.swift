import SwiftUI

private enum TakeLayout {
    static let number: CGFloat = 24, picker: CGFloat = 150, strip: CGFloat = 166
    static let gap: CGFloat = 9, row: CGFloat = 62, roll: CGFloat = 23
    static let stripStart = number + picker + 2 * gap
}

/// The recorded gestures stay in the looper. Keep one representative note
/// and the finished geometry so changing a level never scans the recording.
struct TakeSummary {
    private(set) var lead: Hit?
    private(set) var partner: FlowVoice?
    private(set) var hasDuet = false
    private(set) var role = ""
    private(set) var notes = Path(), backing = Path(), bars = Path()

    init(_ events: [BeatEvent], beats: Int) {
        struct Span {
            let start, pitch: Double
            let duet: Bool
            var end: Double
        }
        let length = Double(max(1, beats))
        var spans = [Span]()
        var active = [Int: Int]()
        var rhythm = false, hasVoice = false, hasChords = false, hasMelody = false
        var low = Double.infinity, high = -Double.infinity
        for event in events where event.kind != .move || event.startsNote {
            let hit = event.hit
            if let i = active.removeValue(forKey: hit.id) { spans[i].end = event.beat }
            guard event.kind != .off else { continue }
            if hit.flowPart != nil {
                hasDuet = true
                if let voice = event.partner { partner = voice }
                if hit.flowPart == .rhythm { rhythm = true }
            } else {
                // The first downbeat is often a number key. If a melody
                // follows, name the take for that instrument. Never let
                // a touch with all its slots routed away steal the title.
                let audible = hit.layers.contains { $0.enabled && $0.gain > 0 }
                if lead == nil || (audible && (!hasVoice || (!hasMelody && hit.playbackInput != .chords))) {
                    lead = hit
                }
                if audible {
                    hasVoice = true
                    if hit.playbackInput == .chords { hasChords = true }
                    else { hasMelody = true }
                }
            }
            low = min(low, hit.pitch)
            high = max(high, hit.pitch)
            active[hit.id] = spans.count
            spans.append(Span(start: event.beat, pitch: hit.pitch, duet: hit.flowPart != nil, end: length))
        }
        if let lead {
            switch lead.playbackInput {
            case .pad: role = "Touch"
            case .chords: role = "Chords"
            default: role = "Keys"
            }
            if lead.arpeggiated == true { role = "Arp" }
            if hasMelody && hasChords { role = hasDuet ? "Mix" : role + " + chords" }
            if hasDuet { role += " + Duet" }
        } else {
            role = rhythm ? "Duet rhythm" : "Duet"
        }
        guard !spans.isEmpty else { return }
        let middle = (high + low) / 2
        let width = TakeLayout.strip, height = TakeLayout.roll
        for beat in stride(from: 0, to: beats, by: 4) {
            let x = width * Double(beat) / length
            bars.move(to: CGPoint(x: x, y: 0))
            bars.addLine(to: CGPoint(x: x, y: height))
        }
        for span in spans {
            let x = width * span.start / length
            let y = (height - 2.8) * (0.5 - (span.pitch - middle) / max(8, high - low))
            let w = max(2.4, width * (span.end - span.start) / length - 0.8)
            let rect = CGRect(x: x, y: y, width: w, height: 2.8)
            if span.duet { backing.addRoundedRect(in: rect, cornerSize: CGSize(width: 1.4, height: 1.4)) }
            else { notes.addRoundedRect(in: rect, cornerSize: CGSize(width: 1.4, height: 1.4)) }
        }
    }

    func title(_ sound: PlaybackSound) -> String {
        guard var hit = lead else { return role }
        if let assigned = sound.assignedName { return assigned }
        sound.apply(to: &hit, wide: false)
        return hit.layers.first { $0.enabled && $0.gain > 0 }?.name ?? "Silent layers"
    }
}

@MainActor struct TakeMixer: View {
    let s: Studio
    private var loop: Looper { s.loop }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var summaries = [TakeSummary]()
    @State private var revision: Int?
    @State private var draft: DuetDraft?
    @State private var inserted: Int?

    init(s: Studio, draft: DuetDraft? = nil) {
        self.s = s
        _draft = State(initialValue: draft)
    }

    var body: some View {
        VStack(spacing: 7) {
            if let draft {
                DuetComposer(draft: draft) { added in
                    inserted = added ? loop.count - 1 : nil
                    self.draft = nil
                }
            } else {
                strips
            }
        }
        .frame(width: 458).padding(.horizontal, 16).padding(.vertical, 12)
        .background(
            LinearGradient(colors: [Color(hex: 0x142734), .coast], startPoint: .top, endPoint: .bottom)
                .overlay(RadialGradient(colors: [Color.moss.opacity(0.07), .clear], center: .topLeading,
                                        startRadius: 0, endRadius: 310))
        )
        .font(.system(size: 13, weight: .medium, design: .rounded))
        .foregroundStyle(Color.pearl).buttonStyle(.plain).consoleBank(.mixer)
        .environment(\.colorScheme, .dark)
        .onChange(of: loop.revision, initial: true) {
            if revision != nil { draft = nil }
            summaries = loop.snapshot().map { TakeSummary($0, beats: loop.beats) }
            revision = loop.revision
        }
    }

    @ViewBuilder private var strips: some View {
        header
        Groove()
        if loop.count > 0 {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(summaries.indices, id: \.self) { i in
                            if let revision, revision == loop.revision, loop.instruments.indices.contains(i) {
                                TakeStrip(s: s, index: i, revision: revision, summary: summaries[i]).id(i)
                            }
                        }
                    }.overlay(alignment: .topLeading) { playhead }
                }
                .scrollDisabled(loop.count <= 5)
                .frame(height: TakeLayout.row * CGFloat(min(5, loop.count)))
                .onChange(of: revision, initial: true) {
                    if let inserted, revision == loop.revision {
                        if loop.count > 5 { proxy.scrollTo(inserted, anchor: .bottom) }
                        self.inserted = nil
                    }
                }
            }
        } else {
            Text("Record a take to start mixing.").foregroundStyle(Color.muted)
                .frame(height: TakeLayout.row)
        }
        Groove()
        HStack(spacing: 6) {
            if loop.guideTakes.isEmpty {
                Label(loop.count > 5 ? "Scroll for more takes. Pin to keep a sound."
                      : "Pin to keep a sound through live changes.", systemImage: "pin.fill")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.muted).lineLimit(1).minimumScaleFactor(0.84)
            } else {
                padGuide
            }
            Spacer(minLength: 0)
            Button { draft = DuetDraft(s) } label: {
                Label("Add Duet", systemImage: "plus").fontWeight(.semibold)
                    .padding(.horizontal, 12).frame(height: 26)
            }.buttonStyle(HardwareKey(lit: true, subtle: true))
                .help("Hear a partner play along with a recording and add it as a separate take")
                .disabled(loop.playerTakes.isEmpty || loop.armed || loop.recording)
        }
    }

    private var padGuide: some View {
        let value = loop.guidedTake.map { "Take \($0 + 1)" } ?? "Off"
        let lit = loop.guidedTake != nil
        return HStack(spacing: 8) {
            Button { loop.togglePadGuide() } label: {
                HStack(spacing: 6) {
                    Image(systemName: lit ? "lightbulb.fill" : "lightbulb")
                    Text("Pad guide").fontWeight(.semibold)
                    KeyMark("⌥G", active: lit, size: 11)
                }.padding(.horizontal, 11).frame(height: 27)
            }
            .buttonStyle(HardwareKey(lit: lit)).consoleBank(.layer(0))
            .help("Light up the next notes on the pad during playback    ⌥G")
            .accessibilityValue(lit ? "On" : "Off")
            Menu {
                Button { loop.showPadGuide(for: nil) } label: {
                    if !lit { Label("Off", systemImage: "checkmark") }
                    else { Text("Off") }
                }
                Divider()
                ForEach(loop.guideTakes.sorted(), id: \.self) { i in
                    if summaries.indices.contains(i), loop.instruments.indices.contains(i) {
                        let sound = loop.instruments[i]
                        let title = "Take \(i + 1) · \(summaries[i].title(sound))" + (sound.mix.muted ? " (muted)" : "")
                        Button {
                            if revision == loop.revision { loop.showPadGuide(for: i) }
                        } label: {
                            if loop.guidedTake == i { Label(title, systemImage: "checkmark") }
                            else { Text(title) }
                        }
                    }
                }
            } label: {
                HStack(spacing: 7) {
                    Text(value).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                }.padding(.horizontal, 10).frame(height: 27).background(Color.keySurface, in: Capsule())
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Touch take for the pad guide").accessibilityValue(value)
                .help("Choose a touch take to follow. Mute it to play the melody yourself.")
        }
    }

    private var header: some View {
        let soloing = loop.hasSolos
        let changed = loop.instruments.contains { $0.mix != TakeMix() }
        let stops = loop.playing && (loop.armed || loop.recording || loop.followsClock)
        let waiting = loop.followsClock && !loop.playing
        let action = stops ? "Stop" : loop.playing ? "Pause" : loop.paused ? "Resume" : "Play"
        return HStack(spacing: 9) {
            Button { s.playStop() } label: {
                Image(systemName: stops ? "stop.fill" : loop.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 12)).foregroundStyle(Color.ink)
                    .frame(width: 30, height: 30).background(Color.moss.gradient, in: Circle())
            }.accessibilityLabel(action).help(waiting ? "Waiting for MIDI Start or Continue" : action)
                .disabled(loop.count == 0 || waiting)
            Etch("Take mixer", 12, 1.3)
            Text("\(loop.count)").monospacedDigit().foregroundStyle(Color.moss)
                .accessibilityLabel(loop.count == 1 ? "1 take" : "\(loop.count) takes")
            Spacer(minLength: 0)
            Button { loop.clearSolos() } label: {
                Text("Clear solos").padding(.horizontal, 7).frame(height: 28)
            }.buttonStyle(HardwareKey(lit: soloing, subtle: true)).disabled(!soloing)
            Button { loop.resetTakeMix() } label: {
                Label("Reset mix", systemImage: "arrow.counterclockwise").padding(.horizontal, 10).frame(height: 28)
            }.buttonStyle(HardwareKey()).disabled(!changed)
                .help("Restore levels and clear mutes, solos and pins. Keep assigned sounds.")
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 17)).frame(width: 25, height: 28)
            }.accessibilityLabel("Close take mixer")
        }.frame(height: 32)
    }

    /// One dashed line spans the stack. Only this overlay ticks during playback.
    @ViewBuilder private var playhead: some View {
        if loop.playing || loop.paused {
            TimelineView(.animation(minimumInterval: reduceMotion ? 1 / 10 : 1 / 30, paused: !loop.playing)) { _ in
                let x = TakeLayout.stripStart + TakeLayout.strip * loop.position / Double(loop.beats)
                let roll = TakeLayout.roll
                Path { path in
                    path.move(to: CGPoint(x: x, y: 8))
                    path.addLine(to: CGPoint(x: x, y: TakeLayout.row * CGFloat(loop.count)))
                }
                .stroke(Color.pearl, style: StrokeStyle(lineWidth: 1.4, dash: [roll, TakeLayout.row - roll]))
            }.allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

private struct TakeStrip: View {
    let s: Studio
    let index, revision: Int
    let summary: TakeSummary
    private var loop: Looper { s.loop }
    private var name: String { "Take \(index + 1)" }
    private var hue: Color { [Color.moss, .apricot, .iris, .skyBlue][index % 4] }
    private var current: PlaybackSound? {
        guard loop.revision == revision, loop.instruments.indices.contains(index) else { return nil }
        return loop.instruments[index]
    }

    var body: some View {
        if let sound = current {
            let mix = sound.mix
            HStack(spacing: TakeLayout.gap) {
                Text(String(format: "%02d", index + 1)).monospacedDigit().foregroundStyle(hue)
                    .frame(width: TakeLayout.number).minimumScaleFactor(0.7).lineLimit(1)
                    .accessibilityLabel(name)
                instrument(sound)
                    .frame(width: TakeLayout.picker, alignment: .leading)
                VStack(spacing: 3) {
                    ZStack {
                        summary.bars.stroke(Color.muted.opacity(0.18), lineWidth: 1)
                        summary.backing.fill(summary.lead == nil ? hue : Color.skyBlue.opacity(0.6))
                        summary.notes.fill(hue)
                    }
                    .frame(width: TakeLayout.strip, height: TakeLayout.roll)
                    .clipped().opacity(loop.isTakeAudible(index) ? 0.95 : 0.32)
                    .accessibilityHidden(true)
                    HStack(spacing: 4) {
                        Slider(value: Binding(get: { current?.mix.level ?? 0 }, set: { value in
                            edit { $0.level = value }
                        }), in: 0...1)
                        .tint(hue).controlSize(.small).accessibilityLabel("\(name) level")
                        Text(mix.level.formatted(.percent.precision(.fractionLength(0))))
                            .font(.system(size: 12, weight: .medium, design: .rounded)).monospacedDigit()
                            .foregroundStyle(Color.muted).frame(width: 39, alignment: .trailing)
                    }.frame(height: 20)
                }.frame(width: TakeLayout.strip)
                HStack(spacing: 3) {
                    toggle("Mute", active: mix.muted, bank: .layer(1)) {
                        $0.muted.toggle()
                        if $0.muted { $0.solo = false }
                    }
                    toggle("Solo", active: mix.solo, bank: .mixer) {
                        $0.solo.toggle()
                        if $0.solo { $0.muted = false }
                    }
                }
            }
            .frame(height: TakeLayout.row)
        }
    }

    private func edit(_ update: (inout TakeMix) -> Void) {
        guard var mix = current?.mix else { return }
        update(&mix)
        loop.setTakeMix(mix, at: index)
    }

    private func toggle(_ label: String, active: Bool, bank: Bank, change: @escaping (inout TakeMix) -> Void) -> some View {
        Button { edit(change) } label: {
            Text(label).font(.system(size: 12, weight: .semibold, design: .rounded)).frame(width: 44, height: 28)
        }
        .buttonStyle(HardwareKey(lit: active)).consoleBank(bank)
        .accessibilityLabel("\(label) \(name)").accessibilityValue(active ? "On" : "Off")
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    @ViewBuilder private func instrument(_ sound: PlaybackSound) -> some View {
        if summary.lead != nil {
            let pinned = sound.mix.pinned
            let title = summary.title(sound)
            VStack(alignment: .leading, spacing: 1) {
                Menu {
                    Button { assign(nil) } label: {
                        if pinned { Text("Restore recorded layers and unpin") }
                        else if sound.isOriginal { Label("Recorded layers", systemImage: "checkmark") }
                        else { Text("Restore recorded layers") }
                    }
                    if summary.hasDuet { Text("Duet keeps its own sound") }
                    Divider()
                    if !s.favorites.isEmpty { group("Saved", Array(s.favorites.reversed()), sound) }
                    group("Originals", Scene.originals, sound)
                    ForEach(SynthBank.collections.indices, id: \.self) { i in
                        let bank = SynthBank.collections[i]
                        group(bank.title, bank.sounds, sound)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(title).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.86)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                    }.padding(.horizontal, 9).frame(height: 27).background(Color.keySurface, in: Capsule())
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("\(name) sound").accessibilityValue(title)
                .help("\(title) · Choose a sound to pin its layers. Duet keeps its own instruments.")
                HStack(spacing: 5) {
                    Button { edit { $0.pinned.toggle() } } label: {
                        HStack(spacing: 4) {
                            Image(systemName: pinned ? "pin.fill" : "pin")
                            Text(pinned ? "Pinned" : "Pin")
                        }.foregroundStyle(pinned ? hue : Color.muted).padding(.horizontal, 7)
                            .frame(height: 22).background(hue.opacity(pinned ? 0.12 : 0), in: Capsule())
                    }.accessibilityLabel("Pin \(name)").accessibilityValue(pinned ? "On" : "Off")
                        .help(pinned ? "Follow live layer changes again" : "Keep this sound through live layer changes")
                    Text(summary.role).foregroundStyle(Color.muted).lineLimit(1).minimumScaleFactor(0.82)
                }.font(.system(size: 11.5, weight: .medium, design: .rounded))
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if let partner = summary.partner {
                    Label(partner.rawValue, systemImage: partner.symbol).fontWeight(.semibold)
                } else {
                    Text(summary.role).fontWeight(.semibold)
                }
                Text(summary.partner == nil ? "Recorded part" : summary.role)
                    .foregroundStyle(Color.muted).font(.system(size: 12))
            }.padding(.leading, 9).help("Duet keeps its own instruments through sound changes")
        }
    }

    private func group(_ title: String, _ items: [Scene], _ sound: PlaybackSound) -> some View {
        Menu(title) {
            ForEach(items.indices, id: \.self) { i in
                let scene = items[i]
                Button { assign(scene) } label: {
                    if sound.assignedName == scene.name { Label(scene.name, systemImage: "checkmark") }
                    else { Text(scene.name) }
                }
            }
        }
    }

    private func assign(_ scene: Scene?) {
        guard current != nil else { return }
        loop.setTakeScene(scene, at: index)
    }
}
