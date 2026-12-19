import SwiftUI

struct Footer: View {
    @Bindable var s: Studio
    private var loop: Looper { s.loop }
    private var willStop: Bool { loop.playing && (loop.recording || loop.armed || loop.followsClock) }
    private var playHint: String {
        if willStop { return "Stop playback and finish the current take    P" }
        if loop.paused { return "Resume from the playhead    P" }
        if loop.playing { return "Pause playback    P" }
        if loop.followsClock { return "Waiting for MIDI Start or Continue" }
        return "Play or start an armed take. An empty loop plays a demo.    P"
    }
    @State private var confirmClear = false
    var body: some View {
        VStack(spacing: 0) {
            DiscoveryBar(s: s)
            Spacer(minLength: 10)
            ReactiveLight(source: .signal(.beat)) { amount in
                Capsule().fill(loop.recording ? Color.red : Color.moss)
                    .frame(height: 2).shadow(color: .white, radius: 2).opacity(amount)
            }
            Spacer(minLength: 10)
            HStack(spacing: 8) {
                PanelPicker(name: "Performances and takes", value: s.scene.name) {
                    HStack(spacing: 5) {
                        SectionTitle(.loop)
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.muted)
                    }.frame(height: 28)
                } choices: {
                    PerformanceChoices(s: s)
                }
                if loop.count > 0 {
                    Button { s.toggleTakeMixer() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "slider.horizontal.3").font(.system(size: 12, weight: .medium))
                                .foregroundStyle(loop.hasSolos ? Color.apricot : Color.moss)
                            status
                        }.padding(.horizontal, 6).frame(height: 26)
                        .background((loop.hasSolos ? Color.apricot : .moss).opacity(0.09), in: Capsule())
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .help("Mix recorded takes    ⌘T")
                        .accessibilityLabel("Take mixer")
                        .accessibilityValue("\(loop.count) takes" + (loop.hasSolos ? ", solo active" : ""))
                        .popover(isPresented: $s.showingTakeMixer) { TakeMixer(s: s) }
                        .onDisappear { s.showingTakeMixer = false }
                } else { status }
                Button {
                    s.loop.undo()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.uturn.backward")
                        KeyMark("⌘Z", size: 11)
                    }
                }
                .disabled(!loop.canUndo).help("Undo last take    ⌘Z     Redo    ⇧⌘Z")
                Button {
                    s.export()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "square.and.arrow.up")
                        KeyMark("⌘E", size: 11)
                    }
                }
                .disabled(loop.count == 0 || !s.canTransfer).help("Export loop as WAV    ⌘E  ·  Export MIDI    ⇧⌘E")
            }.frame(height: 28)
            if loop.count > 0 || loop.armed || loop.playing || loop.paused {
                LoopMap(loop: loop, keymap: s.keymap, revision: loop.revision).equatable()
            }
            Spacer(minLength: 6)
            HStack(spacing: 0) {
                Button {
                    loop.toggleRecord()
                } label: {
                    HStack(spacing: 9) {
                        Circle().fill(loop.recording ? .red : Color(hex: 0xff887e))
                            .overlay(Circle().fill(.white.opacity(0.62)).scaleEffect(0.43))
                            .frame(width: 13, height: 13)
                            .shadow(color: .red.opacity(loop.armed ? 1 : 0.6), radius: loop.armed ? 10 : 5)
                        KeyMark("R")
                    }.frame(width: 80, height: 39)
                }.buttonStyle(HardwareKey(lit: loop.armed)).help("Record a pass    R")
                Spacer(minLength: 7)
                Button {
                    loop.stop()
                } label: {
                    Image(systemName: "square.fill").frame(width: 39, height: 39)
                }
                .buttonStyle(HardwareKey()).help("Stop and return to the first beat")
                Spacer(minLength: 7)
                Button {
                    s.playStop()
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: willStop ? "stop.fill" : loop.playing ? "pause.fill" : "play.fill")
                        KeyMark("P")
                    }.frame(width: 80, height: 39)
                }.buttonStyle(HardwareKey(lit: loop.playing)).help(playHint).accessibilityLabel(playHint)
                Spacer(minLength: 7)
                Button {
                    loop.metronome.toggle()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "metronome").font(.system(size: 17))
                        KeyMark("M")
                    }.frame(width: 72, height: 39)
                }.buttonStyle(HardwareKey(lit: loop.metronome)).help("Metronome    M")
            }
            Spacer(minLength: 7)
            HStack(spacing: 10) {
                Button {
                    s.tempo(s.performanceTempo - 1)
                } label: {
                    Image(systemName: "minus").frame(width: 32, height: 32)
                }
                .buttonStyle(HardwareKey())
                Selector(name: "Tempo", value: "\(s.performanceTempo) BPM") {
                    ForEach([60, 72, 80, 90, 96, 105, 110, 120, 128, 135, 140, 160, 180], id: \.self) { v in
                        ChoiceRow("\(v) BPM", selected: s.performanceTempo == v) { s.tempo(v) }
                    }
                }
                Button {
                    s.tempo(s.performanceTempo + 1)
                } label: {
                    Image(systemName: "plus").frame(width: 32, height: 32)
                }
                .buttonStyle(HardwareKey())
                Spacer(minLength: 3)
                Selector(
                    name: "Loop length, demos and takes", value: "\(loop.bars) bar" + (loop.bars == 1 ? "" : "s")
                ) {
                    ForEach([1, 2, 4, 8, 16], id: \.self) { bars in
                        ChoiceRow("\(bars) " + (bars == 1 ? "bar" : "bars"), selected: loop.bars == bars) {
                            loop.bars = bars
                        }.disabled(loop.count > 0 || loop.playing)
                    }
                    Divider()
                    if loop.instruments.contains(where: { !$0.isOriginal }) {
                        ChoiceRow("Restore recorded instruments", symbol: "arrow.counterclockwise") {
                            loop.restoreInstruments()
                        }
                    }
                    ChoiceRow("Undo last take", symbol: "arrow.uturn.backward", shortcut: "⌘Z") { loop.undo() }.disabled(!loop.canUndo)
                    ChoiceRow("Redo take", symbol: "arrow.uturn.forward", shortcut: "⇧⌘Z") { loop.redo() }.disabled(!loop.canRedo)
                    ChoiceRow("Export WAV…", symbol: "square.and.arrow.up") { s.export() }.disabled(loop.count == 0 || !s.canTransfer)
                    ChoiceRow(s.scene.name == Scene.undertow.name ? "Load Undertow demo" : "Load La Jolla demo", symbol: "play.circle") {
                        s.demo()
                    }
                    .disabled(loop.count > 0 || loop.playing || loop.armed)
                    ChoiceRow("Load pressure & tremolo study", symbol: "waveform.path.ecg") { s.expressionStudy() }.disabled(
                        loop.count > 0 || loop.playing || loop.armed)
                    ChoiceRow("Clear loop…", symbol: "trash") { confirmClear = true }.disabled(!loop.canUndo)
                }
            }
        }
            .alert("Clear all recorded takes?", isPresented: $confirmClear) {
                Button("Cancel", role: .cancel) {}
                Button("Clear loop", role: .destructive) { loop.load([]) }
            }
    }
    var status: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !loop.playing)) { _ in
            VStack(spacing: 5) {
                Group {
                    if loop.armed {
                        Text(loop.playing ? "Next pass" : "Play to record")
                    } else if loop.playing {
                        Text(
                            "\(loop.recording ? "REC" : "Bar")  \(Int(loop.position)/4+1) . \(Int(loop.position)%4+1)  /  \(loop.bars)"
                        )
                    } else if loop.paused {
                        Text("Paused  \(Int(loop.position)/4 + 1) . \(Int(loop.position)%4 + 1)")
                    } else if s.pitchHeld {
                        Label("Pitch held", systemImage: "lock.fill")
                    } else if s.capturing && loop.count == 0 {
                        #if APP_STORE
                        Text("Perform  ·  ↵  Controls")
                        #else
                        if s.gestureStatus == .active {
                            Text((s.rawActive ? "Touch  ·  " : "AppKit  ·  ") + "↵  Controls")
                        } else {
                            ViewThatFits {
                                Text("Swipes on  ·  ↵  Controls")
                                Text("Swipes on  ·  ↵")
                            }
                        }
                        #endif
                    } else if s.transferring {
                        Text("File…")
                    } else if s.exporting {
                        Text("Exporting…")
                    } else if loop.count > 0 {
                        if loop.hasSolos { Text("Solo").foregroundStyle(Color.apricot) }
                        else if !loop.instruments.indices.contains(where: loop.isTakeAudible) {
                            Text("Muted").foregroundStyle(Color.apricot)
                        } else { Text("\(loop.count) take" + (loop.count == 1 ? "" : "s")) }
                    } else {
                        Text("No takes").foregroundStyle(Color.muted)
                    }
                }.font(.system(size: 12, weight: .medium, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.78)
            }
        }.frame(maxWidth: .infinity)
    }
}

struct PerformanceChoices: View {
    let s: Studio

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ChoiceRow("Mix recorded takes", symbol: "slider.horizontal.3", shortcut: "⌘T") {
                // Allow the Loop menu to dismiss before presenting another popover.
                DispatchQueue.main.async { s.toggleTakeMixer() }
            }.disabled(s.loop.count == 0)
            ChoiceRow("Save Performance As…",
                      s.mayAudition ? "Editable takes and mix" : "Finish recording to save",
                      symbol: "doc.badge.plus", shortcut: "⌘S") { s.savePerformance() }.disabled(!s.canTransfer)
            ChoiceRow("Open Performance…", "Choose a .instrupad file",
                      symbol: "folder", shortcut: "⌘O") { s.openPerformance() }.disabled(!s.canTransfer)
            if let previous = s.previousPerformance {
                ChoiceRow("Swap with previous", previous.scene.name, symbol: "arrow.left.arrow.right") {
                    s.swapPerformance()
                }.lineLimit(1).minimumScaleFactor(0.9).help(previous.scene.name).disabled(!s.canTransfer)
            }
            let copy = s.safetyCopyInfo ?? "No earlier takes saved"
            ChoiceRow("Open Safety Copy…", copy, symbol: "clock.arrow.circlepath") {
                s.openSafetyCopy()
            }.lineLimit(1).minimumScaleFactor(0.9).help(copy).disabled(!s.canTransfer || !s.hasSafetyCopy)
            ChoiceRow("Export WAV…", symbol: "waveform", shortcut: "⌘E") {
                s.export()
            }.disabled(!s.canTransfer || s.loop.count == 0)
            ChoiceRow("Export MIDI…", symbol: "pianokeys", shortcut: "⇧⌘E") {
                s.exportMIDI()
            }.disabled(!s.canTransfer || s.loop.count == 0)
            Divider()
            ChoiceRow("Undo last take", symbol: "arrow.uturn.backward", shortcut: "⌘Z") {
                s.loop.undo()
            }.disabled(!s.loop.canUndo)
            ChoiceRow("Redo take", symbol: "arrow.uturn.forward", shortcut: "⇧⌘Z") {
                s.loop.redo()
            }.disabled(!s.loop.canRedo)
        }
    }
}

/// Draw the player's note attacks and durations once per completed take.
/// Moving the playhead never requires iterating recorded gesture samples.
private struct LoopMap: View, Equatable {
    let loop: Looper
    let keymap: Keymap
    let revision: Int

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.loop === rhs.loop && lhs.keymap == rhs.keymap && lhs.revision == rhs.revision
    }

    private struct Span {
        var start, end, pitch: Double
        var layer: Int
    }

    private func makeSpans() -> [Span] {
        var held = [Int: Int]()
        var spans = [Span]()
        for event in loop.noteEdges {
            let hit = event.hit
            if let current = held.removeValue(forKey: hit.id) {
                spans[current].end = event.beat
            }
            if event.kind == .on {
                let voice = hit.layers.firstIndex(where: \.enabled) ?? 0
                held[hit.id] = spans.count
                spans.append(Span(start: event.beat, end: Double(loop.beats), pitch: hit.pitch, layer: voice))
            }
        }
        return spans
    }

    var body: some View {
        let beats = loop.beats
        let notes = makeSpans()
        Canvas { ctx, size in
            let unit = size.width / Double(beats)
            let pitches = notes.map(\.pitch)
            let base = pitches.min() ?? 0
            let range = max(7, (pitches.max() ?? base) - base)
            for i in 0..<beats {
                let bar = i.isMultiple(of: 4)
                let y = bar ? 1.0 : 0.4 * size.height
                let mark = CGRect(x: Double(i) * unit, y: y, width: 1, height: size.height - 2 * y)
                ctx.fill(Path(mark), with: .color(.white.opacity(bar ? 0.24 : 0.13)))
            }
            for note in notes {
                let y = 1.5 + (size.height - 4) * (1 - (note.pitch - base) / range)
                let width = max(2.4, (note.end - note.start) * unit - 0.6)
                let mark = CGRect(x: note.start * unit, y: y, width: width, height: 1.8)
                ctx.fill(Path(roundedRect: mark, cornerRadius: 1), with: .color(Bank.layer(note.layer).light))
            }
        }
        .overlay {
            if loop.playing || loop.paused {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: loop.paused)) { _ in
                    let progress = loop.position / Double(beats)
                    GeometryReader { g in
                        let color: Color = loop.recording ? .red : .sunlight
                        Rectangle().fill(color).frame(width: 1.4).shadow(color: color, radius: 3)
                            .offset(x: g.size.width * progress)
                    }
                }
            }
        }
        .frame(height: 18)
        .clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}
