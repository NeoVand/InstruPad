import SwiftUI

/// Main-thread display history. Only note edges enter this buffer.
struct FlowTrace {
    struct Mark {
        let pitch: Double
        let time: Double
        let part: FlowPart?
        let strength: Double
        let drum: Drum?

        func label(in map: Keymap) -> String { drum?.title ?? map.noteName(Int(pitch.rounded())) }

        var tint: Color {
            switch part {
            case nil: return .moss
            case .rhythm: return .drumLight
            case .bed: return .airLight
            default: return .sunlight
            }
        }
    }
    var meter = FlowMeter()
    private(set) var marks = [Mark]()

    mutating func add(_ hit: Hit, at time: Double) {
        if marks.count == 80 { marks.removeFirst() }
        marks.append(
            Mark(
                pitch: hit.pitch, time: time, part: hit.flowPart,
                strength: hit.touch?.level ?? hit.velocity,
                drum: hit.flowPart == .rhythm ? hit.layers.first.flatMap { Drum(rawValue: $0.patch) } : nil))
    }

    /// Keep sounding ambient notes visible after their starts leave the roll.
    /// Their left ends clip to the edge, without adding attacks to history.
    func visible(at time: Double, span: Double) -> [Mark] {
        var recent = marks.filter { time - $0.time < span }
        for pitch in meter.sustained where !recent.contains(where: { $0.part == .bed && $0.pitch == Double(pitch) }) {
            recent.append(Mark(pitch: Double(pitch), time: time - span, part: .bed, strength: 0.45, drum: nil))
        }
        return recent
    }
}

private extension Color {
    static let drumLight = Color(hex: 0xff9874)
    static let airLight = Color(hex: 0xc3acff)
}

private extension FlowVoice {
    var light: Color { isRhythm ? .drumLight : self == .ambient ? .airLight : .sunlight }
}

extension FlowVoice {
    private static let kit = ["drum.fill", "drums.fill", "circle.grid.2x2.fill"].first {
        NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil
    } ?? "square.grid.2x2.fill"

    var symbol: String {
        switch self {
        case .felt: return "pianokeys"
        case .drums: return Self.kit
        case .percussion: return "hand.raised.fill"
        case .ambient: return "cloud.fill"
        case .crystal: return "diamond"
        case .wood: return "tree.fill"
        case .string: return "guitars"
        case .tines: return "tuningfork"
        case .chamber: return "music.note.list"
        case .rotor: return "fanblades"
        case .orbit: return "circle.hexagongrid"
        case .ember: return "flame"
        }
    }
}

struct FlowPanel: View {
    @Bindable var s: Studio
    var body: some View {
        GeometryReader { g in
            let top = min(24, max(12, g.size.width * 0.038 - 13))
            let size = min(110, g.size.height - top - 87, g.size.width * 0.135)
            VStack(spacing: 7) {
                HStack(spacing: 7) {
                    HardwareToggle(on: $s.flow.enabled).accessibilityLabel("Duet accompaniment")
                        .help("Play with Duet    8")
                    SectionTitle(.duet, active: s.flow.enabled)
                    KeyMark("8", active: s.flow.enabled)
                    Spacer(minLength: 1)
                    Etch("Style", 11, 1.2)
                    KeyMark("9")
                    ForEach(FlowStyle.allCases, id: \.self) { style in
                        Button {
                            s.flow.style = style
                        } label: {
                            Text(style.rawValue).font(.system(size: 12, weight: .semibold))
                                .frame(width: 66, height: 26)
                        }.buttonStyle(HardwareKey(lit: s.flow.style == style, subtle: true))
                            .accessibilityAddTraits(s.flow.style == style ? .isSelected : [])
                            .help(s.flow.voice.hint(for: style) + "    9 cycles styles")
                    }
                    Spacer(minLength: 1)
                    Button {
                        s.showingDuet = false
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 17))
                            .frame(width: 26, height: 26).contentShape(Rectangle())
                    }.accessibilityLabel("Close Duet controls").help("Show Neural Expression and keep playing")
                }
                HStack(spacing: 10) {
                    VStack(spacing: 3) {
                        FlowScore(s: s).glassDisplay(13)
                        switches
                    }
                    MetalKnob("Fill", $s.flow.fill, 0.62, size, glass: true)
                        .frame(width: size + 4).help("How often Duet plays    − and =")
                    MetalKnob("Duet mix", $s.flow.mix, 0.60, size, glass: true)
                        .frame(width: size + 4).help("Set the level of the Duet part")
                }.frame(maxHeight: .infinity)
                HStack(spacing: 7) {
                    PanelPicker(name: "Duet partner", value: s.flow.voice.rawValue) {
                        HStack(spacing: 5) {
                            Etch(s.flow.voice.isSynth ? "Synths" : "Partner", 11, 1)
                            Image(systemName: "chevron.down").font(.system(size: 10))
                        }.frame(height: 27).foregroundStyle(Color.moss)
                    } choices: {
                        ForEach([true, false], id: \.self) { synths in
                            Etch(synths ? "Synths" : "Originals", 11, 1.1)
                                .padding(.leading, 10).padding(.top, 6)
                            ForEach(FlowVoice.allCases.filter { $0.isSynth == synths }, id: \.self) { voice in
                                ChoiceRow(voice.rawValue, voice.hint, selected: voice == s.flow.voice,
                                          symbol: voice.symbol) { s.flow.voice = voice }
                            }
                        }
                    }.help("All Duet partners including synths    0")
                    KeyMark("0")
                    HStack(spacing: 1) {
                        ForEach(FlowVoice.allCases.filter { $0.isSynth == s.flow.voice.isSynth }, id: \.self) { voice in
                            PartnerKey(voice: voice, selection: $s.flow.voice)
                        }
                    }.padding(2)
                }
            }.padding(.horizontal, g.size.width * CenterRail.inset).padding(.top, top)
        }
    }

    private var switches: some View {
        let rhythm = s.flow.voice.isRhythm
        let low = rhythm ? (s.flow.voice == .drums ? "Kick" : "Low") : "Bass"
        let hint = rhythm ? "Include the low drum" : s.flow.voice == .ambient
            ? "Include a low voice in the pad" : "Add bass under held notes. Chord keys take its place."
        return HStack(spacing: 4) {
            if s.flow.canShapeReply {
                let response = s.flow.response
                PanelPicker(name: "How to answer", value: response.rawValue) {
                    HStack(spacing: 5) {
                        Image(systemName: response.symbol).foregroundStyle(Color.moss)
                        Text(response.rawValue)
                        Image(systemName: "chevron.down").font(.system(size: 9))
                    }.font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 7).frame(height: 23)
                        .background(Color.moss.opacity(0.07), in: Capsule())
                } choices: {
                    ForEach(FlowResponse.allCases, id: \.self) { mode in
                        ChoiceRow(mode.rawValue, mode.hint, selected: response == mode, symbol: mode.symbol) {
                            s.flow.response = mode
                        }
                    }
                }.help(response.hint + ". Turn on After lift or Latch to play a reply.")
            } else {
                switchKey(low, "speaker.wave.1.fill", $s.flow.bass, hint)
            }
            Spacer(minLength: 0)
            if s.flow.latch {
                HStack(spacing: 5) {
                    KeyMark(rhythm ? "8" : "1–7", size: 11)
                    Text(rhythm ? "Stop Duet" : "Change chord")
                }.font(.system(size: 12, weight: .medium)).foregroundStyle(Color.muted)
                Spacer(minLength: 0)
                HStack(spacing: 5) {
                    Image(systemName: "lock.fill").font(.system(size: 10))
                    Text(s.loop.playing ? "Loop sync" : "Steady tempo")
                }
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.muted)
                .help("Latch keeps the beat through pauses. Turn it off to restore After lift and Follow.")
            } else {
                switchKey("After lift", "wind", $s.flow.tails, "Finish a phrase when you lift your hand.")
                Spacer(minLength: 0)
                switchKey(
                    s.loop.playing ? "Loop sync" : "Follow", "metronome",
                    s.loop.playing ? .constant(true) : $s.flow.follow,
                    "Learn tempo from taps. Turn off for fixed BPM. A running loop always leads."
                ).disabled(s.loop.playing)
            }
            Spacer(minLength: 0)
            Button { s.toggleLatch() } label: {
                HStack(spacing: 5) {
                    Image(systemName: s.flow.latch ? "pin.fill" : "pin").accessibilityHidden(true)
                    Text("Latch")
                    KeyMark("`", active: s.flow.latch, size: 11)
                }
                .padding(.horizontal, 7).frame(height: 23)
                .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(HardwareKey(lit: s.flow.latch))
            .accessibilityLabel("Duet latch").accessibilityValue(s.flow.latch ? "On" : "Off")
            .help("Keep playing after lift at the current tempo. Use 1–7 to steer the harmony and ` to release.")
        }.lineLimit(1).minimumScaleFactor(0.86)
    }

    private func switchKey(_ title: String, _ symbol: String, _ value: Binding<Bool>, _ hint: String) -> some View {
        let selected = value.wrappedValue
        return Button {
            value.wrappedValue.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                    .foregroundStyle(selected ? Color.moss : .muted).accessibilityHidden(true)
                Text(title).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected ? Color.pearl : .muted)
            }.padding(.horizontal, 7).frame(height: 23)
                .background(selected ? Color.moss.opacity(0.07) : .clear, in: Capsule())
        }.buttonStyle(HardwareKey(subtle: true))
            .help(hint).accessibilityValue(selected ? "On" : "Off")
    }
}

private struct PartnerKey: View {
    let voice: FlowVoice
    @Binding var selection: FlowVoice
    @State private var hover = false

    var body: some View {
        let tint = voice.light
        let selected = selection == voice
        Button {
            selection = voice
        } label: {
            HStack(spacing: 4) {
                Image(systemName: voice.symbol).font(.system(size: 12, weight: .medium))
                    .foregroundStyle(selected ? tint : .muted).accessibilityHidden(true)
                Text(voice.rawValue).font(.system(size: 12, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.87)
            }
                // Reserve the longest label before sharing the remaining
                // width. Extra padding used to squeeze it out at 1:1 scale.
                .frame(minWidth: voice == .percussion ? 92 : nil, maxWidth: .infinity, minHeight: 25)
                .padding(.horizontal, 1)
                .foregroundStyle(selected ? tint : hover ? .white : Color.pearl)
                .background(selected ? tint.opacity(0.16) : hover ? Color.keySurface : .clear, in: Capsule())
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .onHover { hover = $0 }
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityHint(voice.hint)
            .help(voice.hint + "    0 cycles partners")
    }
}

/// Four beats of actual attacks. Pitched parts share a vertical scale.
/// The two kits have separate lanes below the player, independent of MIDI pitch.
private struct FlowScore: View {
    let s: Studio
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 0.2 : 1 / 24, paused: !s.flow.enabled)) { _ in
            let now = ProcessInfo.processInfo.systemUptime
            let trace = s.flowTrace
            let meter = trace.meter
            let follow = s.flow.followsTaps && !s.loop.playing
            let bpm = meter.running ? Int(meter.bpm.rounded()) : s.loop.bpm
            let span = 240.0 / Double(bpm)
            let recent = trace.visible(at: now, span: span)
            let latched = s.flow.latch && meter.running
            let idle = (recent.isEmpty && !latched) || !s.flow.enabled || s.flow.mix == 0 || s.flow.fill == 0
            let voice = s.flow.voice
            let duet = recent.last { $0.part != nil }
            VStack(spacing: 4) {
                HStack(spacing: 10) {
                    legend("You", .moss, recent.last { $0.part == nil }?.label(in: s.keymap))
                    legend(s.flow.shapesReply ? s.flow.response.rawValue : "Duet",
                           duet?.tint ?? voice.light, duetLabel(duet, recent), drum: duet?.drum != nil)
                    Spacer(minLength: 0)
                    if s.flow.latch && s.flow.enabled {
                        Text(latched ? "Latched" : "Armed").foregroundStyle(Color.moss)
                        if latched && !voice.isRhythm && !meter.latchedChord.isEmpty {
                            Text(meter.latchedChord.map(s.keymap.pitchName).joined(separator: " "))
                                .foregroundStyle(voice.light).lineLimit(1).minimumScaleFactor(0.8)
                        }
                    } else if follow && meter.running {
                        HStack(alignment: .bottom, spacing: 2) {
                            ForEach(1...4, id: \.self) { i in
                                Capsule().fill(Color.moss.opacity(meter.confidence >= Double(i) / 5 ? 0.94 : 0.22))
                                    .frame(width: 2, height: CGFloat(3 + 2 * i))
                            }
                        }.accessibilityLabel("Pulse confidence")
                    }
                    Text("\(bpm) BPM").monospacedDigit().foregroundStyle(Color.pearl)
                }.font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                ZStack {
                    roll(recent, now: now, span: span, meter: meter, idle: idle)
                        .clipped().accessibilityHidden(true)
                    if idle {
                        VStack(spacing: 3) {
                            Text(s.flow.enabled ? instruction : "Press 8 to play with Duet")
                                .foregroundStyle(Color.pearl).font(.system(size: 14, weight: .medium))
                            Text(s.flow.shapesReply ? s.flow.response.hint : voice.hint(for: s.flow.style)).foregroundStyle(Color(hex: 0x9eb8cc))
                                .font(.system(size: 12))
                        }.lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
            }.padding(.horizontal, 12).padding(.vertical, 8)
        }
    }

    private func roll(
        _ recent: [FlowTrace.Mark], now: Double, span: Double, meter: FlowMeter, idle: Bool
    ) -> some View {
        let rhythm = s.flow.voice.isRhythm
        let steps = rhythm && s.flow.style != .sway ? 4 : s.flow.style.division
        let preview = s.flow.shapesReply && !idle
        return Canvas { ctx, size in
            let w = Double(size.width)
            let h = Double(size.height)
            let phase = meter.beat + (now - meter.time) * meter.bpm / 60
            let shift = idle || reduceMotion ? 0.0 : phase - floor(phase)
            // Keep the present fixed between four played beats and a
            // two-and-a-half beat look ahead. A new touch can erase this
            // pencilled-in answer without sounding or recording a note.
            let perBeat = (w - 10) / (preview ? 6.5 : 4)
            let playhead = 5 + 4 * perBeat
            let first = preview ? -3 * steps : -steps
            for i in first...(4 * steps) {
                let x = playhead - perBeat * (Double(i) / Double(steps) + shift)
                let major = i.isMultiple(of: steps)
                let line = CGRect(x: x, y: 1, width: 1, height: h - 2)
                ctx.fill(Path(line), with: .color(Color.moss.opacity(major ? 0.18 : 0.055)))
            }
            guard !idle else { return }
            let notes = recent.compactMap { $0.drum == nil ? $0.pitch : nil } + meter.upcoming.map { Double($0.pitch) }
            let low = min(notes.min() ?? 45, 48)
            let range = max(24, (notes.max() ?? 72) - low)
            let kit = rhythm || recent.contains { $0.drum != nil }
            let track = kit ? min(10, h * 0.17) : 0
            if kit {
                for row in 0..<3 {
                    let y = h - (Double(row) + 0.5) * track
                    ctx.fill(Path(CGRect(x: 0, y: y, width: w, height: 0.7)),
                             with: .color(.drumLight.opacity(0.17)))
                }
            }
            if preview {
                let ink = Color.sunlight
                let area = CGRect(x: playhead, y: 0, width: w - playhead, height: h)
                ctx.fill(Path(area), with: .linearGradient(
                    Gradient(colors: [ink.opacity(0.065), .clear]),
                    startPoint: CGPoint(x: playhead, y: 0), endPoint: CGPoint(x: w, y: 0)))
                ctx.fill(Path(CGRect(x: playhead, y: 0, width: 1.0, height: h)), with: .color(.pearl.opacity(0.6)))
                var line = Path()
                for note in meter.upcoming where note.beat >= phase {
                    let x = playhead + (note.beat - phase) * perBeat
                    let y = 5 + unit(1 - (Double(note.pitch) - low) / range) * (h - 10 - 3 * track)
                    let point = CGPoint(x: x, y: y)
                    if line.isEmpty { line.move(to: point) } else { line.addLine(to: point) }
                    let radius = 1.5 + note.strength * 1.4
                    let dot = CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)
                    ctx.stroke(Path(ellipseIn: dot), with: .color(ink.opacity(0.94)), lineWidth: 1.2)
                    let gate = CGRect(x: x + radius, y: y - 0.85, width: max(1, note.gate * perBeat - radius), height: 1.7)
                    ctx.fill(Path(roundedRect: gate, cornerRadius: 1), with: .color(ink.opacity(0.39)))
                }
                ctx.stroke(line, with: .color(ink.opacity(0.35)), style: .init(lineWidth: 1, dash: [2, 3]))
            }
            for mark in recent {
                let progress = unit(1 - (now - mark.time) / span)
                let x = 5 + progress * (playhead - 5)
                let tint = mark.tint
                ctx.opacity = min(1, progress * 3)
                if let drum = mark.drum {
                    // Both kits run from low to high, kick to hat or hand to shaker.
                    let row = drum.isLow ? 0 : (drum == .hat || drum == .shaker ? 2 : 1)
                    let y = h - (Double(row) + 0.5) * track
                    let radius = min(track * 0.48, 1.45 + 2.6 * mark.strength)
                    let dot = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                    ctx.fill(Path(ellipseIn: dot), with: .radialGradient(
                        Gradient(colors: [.white, tint, tint.opacity(0.75)]),
                        center: CGPoint(x: x, y: y - 0.7), startRadius: 0, endRadius: radius))
                    continue
                }
                let y = 5 + unit(1 - (mark.pitch - low) / range) * (h - 10 - 3 * track)
                if mark.part == .bed {
                    // Diffuse each chord tone from its own onset, toward the present.
                    let sustained = meter.sustained.contains(Int(mark.pitch))
                    if sustained { ctx.opacity = 0.88 }
                    let width = sustained ? w - x : min(w - x, w * (0.16 + mark.strength * 0.12))
                    let beam = CGRect(x: x, y: y - 1.6, width: width, height: 3.2)
                    let ramp = Gradient(colors: sustained ? [tint.opacity(0.24), tint, .white] : [.white, tint, tint.opacity(0.32), .clear])
                    let light = GraphicsContext.Shading.linearGradient(
                        ramp, startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x + width, y: y))
                    ctx.fill(Path(roundedRect: beam, cornerRadius: 2), with: light)
                    ctx.opacity *= 0.21
                    ctx.fill(Path(ellipseIn: beam.insetBy(dx: 0, dy: -6)), with: light)
                    continue
                }
                let length = (mark.part == .bass ? 17.0 : 7.0) + 9 * mark.strength
                let shape = CGRect(x: x - length + 2, y: y - 1.7, width: length, height: 3.4)
                let center = CGPoint(x: x, y: y)
                ctx.fill(
                    Path(ellipseIn: CGRect(x: x - 9, y: y - 9, width: 18, height: 18)),
                    with: .radialGradient(
                        Gradient(colors: [tint.opacity(0.44), .clear]),
                        center: center, startRadius: 0, endRadius: 9))
                ctx.fill(
                    Path(roundedRect: shape, cornerRadius: 2),
                    with: .linearGradient(
                        Gradient(colors: [tint.opacity(0.26), tint, .white]),
                        startPoint: CGPoint(x: x - length, y: y), endPoint: center))
            }
        }
    }

    private var instruction: String {
        if s.flow.mix == 0 || s.flow.fill == 0 { return "Raise Fill and Duet mix to hear the second part" }
        if s.flow.shapesReply { return "Play three notes, then lift. Keep a chord down if you like." }
        if s.flow.canShapeReply && s.flow.response != .natural {
            return "Turn on After lift or Latch for a reply"
        }
        if s.flow.latch { return "Tap to start. Turn Latch off to finish." }
        if s.flow.style == .answer { return "Play three notes, then pause" }
        if s.flow.voice.isRhythm { return "Tap a steady pulse, then play over it" }
        if s.flow.voice == .ambient { return "Hold a note and change chords with 1–7" }
        return "Tap a beat, then hold a note"
    }

    private func duetLabel(_ last: FlowTrace.Mark?, _ marks: [FlowTrace.Mark]) -> String? {
        guard let last, last.drum != nil else { return last?.label(in: s.keymap) }
        // Simultaneous kick and hat strokes arrive in the same batch.
        return marks.compactMap { $0.time == last.time ? $0.drum?.title : nil }.joined(separator: " · ")
    }

    private func legend(_ title: String, _ tint: Color, _ label: String?, drum: Bool = false) -> some View {
        HStack(spacing: 4) {
            Capsule().fill(tint).frame(width: drum ? 6 : 9, height: drum ? 6 : 3)
            Text(title).foregroundStyle(tint)
            Text(label ?? "–")
                .frame(minWidth: 26, alignment: .leading)
        }.lineLimit(1).accessibilityElement(children: .combine)
    }
}
