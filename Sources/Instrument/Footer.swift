import SwiftUI

struct Footer: View {
    @Bindable var s: Studio
    private var loop: Looper { s.loop }
    @State private var confirmClear = false
    var body: some View {
        VStack(spacing: 3) {
            DiscoveryBar(s: s)
            Spacer(minLength: 2)
            Groove()
                .overlay {
                    ReactiveLight(source: .signal(.beat)) { amount in
                        Capsule().fill(loop.recording ? Color.red : Color.moss)
                            .frame(height: 2).shadow(color: .white, radius: 2).opacity(amount)
                    }
                }
            Spacer(minLength: 1)
            HStack(spacing: 10) {
                Etch("Loop", 12, 2)
                status
                Button {
                    s.loop.undo()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.uturn.backward")
                        KeyMark("⌘Z", size: 11)
                    }
                }
                .disabled(loop.count == 0).help("Undo last take")
                Button {
                    s.export()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "square.and.arrow.up")
                        KeyMark("⌘E", size: 11)
                    }
                }
                .disabled(loop.count == 0 || s.exporting).help("Export loop as WAV")
            }.frame(height: 26)
            if loop.count > 0 || loop.armed || loop.playing {
                LoopMap(loop: loop, keymap: s.keymap, takeCount: loop.count).equatable()
            }
            Spacer(minLength: 0)
            HStack(spacing: 11) {
                Button {
                    loop.toggleRecord()
                } label: {
                    HStack(spacing: 9) {
                        Circle().fill(loop.recording ? .red : Color.sunlight).frame(width: 14, height: 14)
                            .overlay(Circle().stroke(.black.opacity(0.36)))
                            .shadow(color: loop.recording ? .red : .sunlight, radius: loop.armed ? 10 : 4)
                        KeyMark("R")
                    }.frame(width: 65, height: 35)
                }.buttonStyle(HardwareKey(lit: loop.armed)).help("Record a pass    R")
                Button {
                    loop.stop()
                } label: {
                    Image(systemName: "square.fill").frame(width: 46, height: 35)
                }
                .buttonStyle(HardwareKey()).help("Stop loop")
                Button {
                    s.playStop()
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: loop.playing ? "pause.fill" : "play.fill")
                        KeyMark("P")
                    }.frame(width: 65, height: 35)
                }.buttonStyle(HardwareKey(lit: loop.playing)).help("Play or stop. An empty loop plays a demo.    P")
                Button {
                    loop.metronome.toggle()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "metronome").font(.system(size: 17))
                        KeyMark("M")
                    }.frame(width: 61, height: 35)
                }.buttonStyle(HardwareKey(lit: loop.metronome)).help("Metronome    M")
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Button {
                    s.tempo(loop.bpm - 1)
                } label: {
                    Image(systemName: "minus").frame(width: 25, height: 25)
                }
                .buttonStyle(HardwareKey())
                Selector(name: "Tempo", value: "\(loop.bpm) BPM") {
                    ForEach([60, 72, 80, 90, 96, 105, 110, 120, 128, 135, 140, 160, 180], id: \.self) { v in
                        ChoiceRow("\(v) BPM", selected: loop.bpm == v, symbol: "metronome") { s.tempo(v) }
                    }
                }
                Button {
                    s.tempo(loop.bpm + 1)
                } label: {
                    Image(systemName: "plus").frame(width: 25, height: 25)
                }
                .buttonStyle(HardwareKey())
                Groove(vertical: true).frame(height: 22)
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
                        ChoiceRow("Restore recorded instruments", symbol: "arrow.uturn.backward") {
                            loop.restoreInstruments()
                        }
                    }
                    ChoiceRow("Undo last take    ⌘Z") { loop.undo() }.disabled(loop.count == 0)
                    ChoiceRow("Export WAV…") { s.export() }.disabled(loop.count == 0 || s.exporting)
                    ChoiceRow(s.scene.name == Scene.undertow.name ? "Load Undertow demo" : "Load La Jolla demo") {
                        s.demo()
                    }
                    .disabled(loop.count > 0)
                    ChoiceRow("Load pressure & tremolo study") { s.expressionStudy() }.disabled(
                        loop.count > 0 || loop.playing || loop.armed)
                    ChoiceRow("Clear loop…", symbol: "trash") { confirmClear = true }.disabled(loop.count == 0)
                }
            }
            Spacer(minLength: 1)
        }.padding(.horizontal, 19).padding(.vertical, 12)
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
                    } else if s.pitchHeld {
                        Label("Pitch held", systemImage: "lock.fill")
                    } else if s.capturing {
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
                    } else if s.exporting {
                        Text("Exporting…")
                    } else if loop.count > 0 {
                        Text("\(loop.count) take" + (loop.count == 1 ? "" : "s"))
                    } else {
                        Text("No takes").foregroundStyle(.secondary)
                    }
                }.font(.system(size: 12, weight: .medium, design: .rounded)).monospacedDigit().lineLimit(1)
            }
        }.frame(maxWidth: .infinity)
    }
}

/// Draw the player's note attacks and durations once per completed take.
/// Moving the playhead never requires iterating recorded gesture samples.
private struct LoopMap: View, Equatable {
    let loop: Looper
    let keymap: Keymap
    let takeCount: Int

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.loop === rhs.loop && lhs.keymap == rhs.keymap && lhs.takeCount == rhs.takeCount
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
            if loop.playing {
                TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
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
