import SwiftUI

/// Compare a new part against the running loop before committing it.
@MainActor struct DuetComposer: View {
    @Bindable var draft: DuetDraft
    let done: (Bool) -> Void
    private var loop: Looper { draft.s.loop }
    private var voice: FlowVoice { draft.settings.voice }
    private var tint: Color {
        voice.isRhythm ? Color(hex: 0xff9874) : voice == .ambient ? Color(hex: 0xc3acff) : .sunlight
    }
    private var sourceTitle: String { draft.source.map { "Take \($0 + 1)" } ?? "All audible" }

    var body: some View {
        VStack(spacing: 10) {
            header
            score
            players
            styles
            shaping
            Groove()
            footer
        }
        .task(id: draft.request) { await draft.prepare() }
        .onDisappear { draft.close() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button { draft.close(); done(false) } label: {
                Image(systemName: "chevron.left").frame(width: 28, height: 28)
            }.buttonStyle(HardwareKey()).accessibilityLabel("Discard preview and return to takes")
            Etch("Add Duet", 12, 1.3)
            Spacer(minLength: 0)
            Text("Follow").foregroundStyle(Color.muted)
            Menu {
                Button { draft.source = nil } label: {
                    if draft.source == nil { Label("All audible takes", systemImage: "checkmark") }
                    else { Text("All audible takes") }
                }.disabled(!loop.playerTakes.contains(where: loop.isTakeAudible))
                Divider()
                ForEach(loop.playerTakes.sorted(), id: \.self) { index in
                    let name = "Take \(index + 1)" + (loop.isTakeAudible(index) ? "" : " · silent")
                    Button { draft.source = index } label: {
                        if draft.source == index { Label(name, systemImage: "checkmark") }
                        else { Text(name) }
                    }
                }
            } label: {
                Text(sourceTitle).lineLimit(1).minimumScaleFactor(0.8)
            }
            .menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10).frame(width: 120, height: 28).background(Color.keySurface, in: Capsule())
            .accessibilityLabel("Source for Duet").accessibilityValue(sourceTitle)
            .help("Listen to the player notes in one take or all audible takes. Earlier Duet parts stay out.")
            let waiting = loop.followsClock && !loop.playing
            let action = waiting ? "Waiting for MIDI Start or Continue"
                : loop.playing ? (loop.followsClock ? "Stop" : "Pause") : "Play"
            Button { draft.s.playStop() } label: {
                Image(systemName: loop.playing ? (loop.followsClock ? "stop.fill" : "pause.fill") : "play.fill")
                    .foregroundStyle(Color.ink).frame(width: 30, height: 30)
                    .background(Color.moss.gradient, in: Circle())
            }.accessibilityLabel(action).help(action).disabled(waiting || loop.recording || loop.armed)
        }
    }

    private var score: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text("You").foregroundStyle(Color.moss).frame(height: 37)
                Text(voice.rawValue).foregroundStyle(tint).frame(height: 37).lineLimit(1)
            }.font(.system(size: 12, weight: .semibold, design: .rounded)).frame(width: 73, alignment: .leading)
            ZStack {
                if let plan = draft.plan {
                    DuetScore(loop: loop, plan: plan, tint: tint, listening: draft.listening)
                        .opacity(draft.working ? 0.45 : 1)
                } else if draft.failed || draft.request == nil {
                    Text(draft.request == nil ? "Select a player take to follow."
                         : "No part yet. Try more Fill or switch to Ripple.")
                        .foregroundStyle(Color.muted).multilineTextAlignment(.center)
                } else {
                    ProgressView().controlSize(.small)
                }
            }.frame(maxWidth: .infinity)
        }.padding(.horizontal, 11).frame(height: 82)
            .background(Color.ink.opacity(0.56), in: RoundedRectangle(cornerRadius: 12))
    }

    private var players: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 4) {
            ForEach(0..<3) { row in
                GridRow {
                    ForEach(Array(FlowVoice.allCases.dropFirst(row * 4).prefix(4)), id: \.self) { choice in
                        let selected = choice == voice
                        Button { draft.settings.voice = choice } label: {
                            HStack(spacing: 5) {
                                Image(systemName: choice.symbol).frame(width: 16)
                                Text(choice.rawValue).lineLimit(1).minimumScaleFactor(0.85)
                            }
                            .foregroundStyle(selected ? tint : Color.pearl)
                            .padding(.leading, 8).frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
                            .background(selected ? tint.opacity(0.16) : Color.clear, in: Capsule())
                            .contentShape(Capsule())
                        }.buttonStyle(HardwareKey(subtle: true))
                            .accessibilityLabel(choice.rawValue).accessibilityAddTraits(selected ? .isSelected : [])
                            .help(choice.hint)
                    }
                }
            }
        }
    }

    private var styles: some View {
        HStack(spacing: 3) {
            ForEach(FlowStyle.allCases, id: \.self) { style in
                let picked = draft.settings.style == style
                Button { draft.settings.style = style } label: {
                    Text(style.rawValue).fontWeight(.semibold)
                        .frame(maxWidth: .infinity, minHeight: 27).contentShape(Capsule())
                }.buttonStyle(HardwareKey(lit: picked, subtle: true))
                    .accessibilityAddTraits(picked ? .isSelected : []).help(voice.hint(for: style))
            }
        }.padding(2).background(Color.ink.opacity(0.45), in: Capsule())
    }

    private var shaping: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text("Fill")
                Slider(value: $draft.settings.fill, in: 0.10...1).controlSize(.small)
                    .accessibilityLabel("Fill").tint(tint)
                Text(draft.settings.fill.formatted(.percent.precision(.fractionLength(0))))
                    .foregroundStyle(tint).monospacedDigit().frame(width: 38, alignment: .trailing)
                if draft.settings.canShapeReply {
                    Menu {
                        ForEach(FlowResponse.allCases, id: \.self) { response in
                            Button {
                                draft.settings.response = response
                                if response != .natural { draft.settings.tails = true }
                            } label: { Label(response.rawValue, systemImage: response.symbol) }
                        }
                    } label: { Text(draft.settings.response.rawValue) }
                        .menuStyle(.borderlessButton).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 9).frame(width: 89, height: 26).background(Color.keySurface, in: Capsule())
                        .accessibilityLabel("Reply").accessibilityValue(draft.settings.response.rawValue)
                } else {
                    toggle(voice == .drums ? "Kick" : voice.isRhythm ? "Low" : "Bass", $draft.settings.bass, width: 89)
                }
                toggle("After lift", $draft.settings.tails, width: 76).disabled(draft.settings.latch)
                toggle("Latch", $draft.settings.latch, width: 58)
            }
            .onChange(of: draft.settings) {
                if draft.settings.canShapeReply && !draft.settings.tails && !draft.settings.latch {
                    draft.settings.response = .natural
                }
            }
            HStack(spacing: 4) {
                if draft.s.flow.mix == 0 {
                    Text("The shared Duet mix is silent.")
                    Button("Set to 60%") { draft.s.flow.mix = 0.6 }.foregroundStyle(Color.moss)
                } else {
                    Text(draft.settings.shapesReply ? draft.settings.response.hint : voice.hint(for: draft.settings.style))
                }
                Spacer(minLength: 0)
            }.font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(Color.muted)
                .lineLimit(1).minimumScaleFactor(0.85)
        }
    }

    private func toggle(_ title: String, _ setting: Binding<Bool>, width: CGFloat) -> some View {
        Button { setting.wrappedValue.toggle() } label: {
            Text(title).frame(width: width, height: 26)
        }.buttonStyle(HardwareKey(lit: setting.wrappedValue))
            .accessibilityValue(setting.wrappedValue ? "On" : "Off")
    }

    private var footer: some View {
        HStack(spacing: 9) {
            Button { draft.setListening(!draft.listening) } label: {
                Label("Preview", systemImage: draft.listening ? "speaker.wave.2.fill" : "speaker.slash")
                    .frame(width: 102, height: 30)
            }.buttonStyle(HardwareKey(lit: draft.listening))
                .accessibilityValue(draft.listening ? "On" : "Off")
                .help("Switch the new part in and out while the loop plays")
            Text(!draft.listening ? "Original mix" : loop.playing ? "Playing with your loop"
                 : loop.followsClock ? "Waiting for MIDI clock" : "Press play to listen")
                .foregroundStyle(Color.muted).font(.system(size: 12, weight: .medium, design: .rounded))
            Spacer(minLength: 0)
            Button { if draft.add() { done(true) } } label: {
                Label("Add take", systemImage: "plus").fontWeight(.bold).foregroundStyle(Color.ink)
                    .padding(.horizontal, 15).frame(height: 31).background(Color.moss.gradient, in: Capsule())
            }.disabled(!draft.ready).opacity(draft.ready ? 1 : 0.45)
                .help("Save as a separate take. Undo with ⌘Z.")
        }
    }
}

private struct DuetScore: View {
    let loop: Looper
    let plan: DuetPlan
    let tint: Color
    let listening: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let beats = Double(plan.request.bars * 4)
        Canvas { context, size in
            let step = size.width / beats
            for bar in 0..<plan.request.bars {
                let rect = CGRect(x: 4 * Double(bar) * step, y: 0, width: 1, height: size.height)
                context.fill(Path(rect), with: .color(Color.muted.opacity(0.18)))
            }
            func notes(_ row: DuetRoll, top: Double, color: Color) {
                var soft = Path(), main = Path(), accents = Path()
                let middle = (row.low + row.high) * 0.5
                for note in row.notes {
                    let y = top + 17.5 + (middle - note.pitch) * 26 / max(8, row.high - row.low)
                    let height = 2.2 + 1.6 * note.strength
                    let rect = CGRect(x: step * note.beat, y: y - 0.5 * height,
                                      width: max(height, step * (note.end - note.beat) - 1), height: height)
                    let radius = CGSize(width: height / 2, height: height / 2)
                    if note.strength < 0.4 { soft.addRoundedRect(in: rect, cornerSize: radius) }
                    else if note.strength < 0.7 { main.addRoundedRect(in: rect, cornerSize: radius) }
                    else { accents.addRoundedRect(in: rect, cornerSize: radius) }
                }
                context.fill(soft, with: .color(color.opacity(0.58)))
                context.fill(main, with: .color(color.opacity(0.83)))
                context.fill(accents, with: .color(color))
            }
            notes(plan.input, top: 1, color: .moss)
            notes(plan.output, top: 38, color: tint.opacity(listening ? 1 : 0.34))
        }
        .frame(height: 74).clipped()
        .overlay {
            if loop.playing || loop.paused {
                GeometryReader { rect in
                    TimelineView(.animation(minimumInterval: reduceMotion ? 0.1 : 1 / 30, paused: !loop.playing)) { _ in
                        Capsule().fill(Color.pearl.opacity(0.82)).frame(width: 1.5)
                            .offset(x: (rect.size.width - 1.5) * loop.position / beats)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Duet preview")
        .accessibilityValue("\(plan.request.bars) bars, \(plan.input.notes.count) player notes, \(plan.output.notes.count) partner notes")
    }
}
