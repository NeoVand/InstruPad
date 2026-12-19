import SwiftUI

struct Deck: View {
    @Bindable var s: Studio
    @State var feedback = ParameterFeedback()
    @State private var guide = false
    @AppStorage("padWidthMM") private var width = 0.0
    @AppStorage("padHeightMM") private var height = 0.0
    @AppStorage("displayWidthMM") private var displayWidth = 0.0
    @AppStorage("padCornerRadiusMM") private var corner = 0.0
    @AppStorage("padOffsetMM") private var offset = 0.0

    var body: some View {
        GeometryReader { g in
            let sensor = s.padGeometry.size(widthMM: width, heightMM: height, displayWidthMM: displayWidth)
            let shift = s.padGeometry.offset(pointsForMM: offset, displayWidthMM: displayWidth)
            let radius = s.padGeometry.cornerRadius(mm: corner, displayWidthMM: displayWidth)
            let layout = PadLayout(canvas: g.size, sensor: sensor, offset: s.padCenterOffset + shift)
            ZStack(alignment: .topLeading) {
                Chassis()
                Ocean(studio: s, padFraction: layout.padFraction)
                    .placed(layout.water)
                    .allowsHitTesting(false)
                Header(s: s, layout: layout).fittingPanel(1526, 69)
                    .frame(width: g.size.width, height: layout.header)
                // One compositing pass for the moving lights. Each extra
                // render layer requires another synchronous display lookup.
                // Keep native menu controls and the Metal view outside it.
                ZStack(alignment: .topLeading) {
                    HStack {
                        Spacer()
                        Grille()
                    }.padding(.horizontal, 20)
                        .fittingPanel(1526, 69)
                        .frame(width: g.size.width, height: layout.header)
                        .allowsHitTesting(false)
                    LeftBank(s: s).placed(layout.left)
                    RightBank(s: s).placed(layout.right)
                    if s.showingKeys {
                        ShortcutMap(s: s).fittingPanel(712, 325, maxZoom: 1.18)
                            .placed(layout.expression.union(layout.layers))
                    } else {
                        Group {
                            if s.showingDuet {
                                FlowPanel(s: s).fittingPanel(660, 190).background(Spill())
                            } else if s.showingPressure {
                                Group {
                                    if s.pressureFit != nil { PressureFitView(s: s) }
                                    else { PressurePanel(s: s) }
                                }.padding(.horizontal, 12).padding(.vertical, 5)
                                    .fittingPanel(740, 187).background(Spill())
                            } else if let i = s.visibleSynthSlot {
                                SynthStrip(s: s, index: i).id(i)
                                    .fittingPanel(650, 154).background(Spill())
                            } else {
                                ExpressionBank(s: s).fittingPanel(640, 151)
                            }
                        }
                        .consoleBank(.neural)
                        .placed(layout.expression)
                        LayerBank(s: s).fittingPanel(655, 122)
                            .consoleBank(.layers)
                            .placed(layout.layers)
                    }
                }.frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                    .drawingGroup()
                PlaySurface(s: s, cornerRadius: radius * layout.fit)
                    .placed(layout.pad)
                ParameterDisplay(s: s)
                    .padding(.horizontal, layout.readout.width * CenterRail.inset)
                    .placed(layout.readout)
                    .allowsHitTesting(false)
            }
        }
        .foregroundStyle(Color.pearl)
        .buttonStyle(.plain)
        .environment(feedback)
        .environment(\.liveName, s.live.focusedName)
        .environment(s.lights)
        .font(.system(size: 13, weight: .medium, design: .rounded))
        .preferredColorScheme(.dark)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
        .onAppear {
            s.showGuide = {
                s.capturing = false
                guide = true
            }
        }
        .sheet(isPresented: $guide) { LearnGuide(s: s, show: $guide) }
        .alert("InstruPad", isPresented: Binding(get: { s.notice != nil }, set: { if !$0 { s.notice = nil } })) {
            Button("OK") { s.notice = nil }
        } message: {
            Text(s.notice ?? "")
        }
    }
}

private struct Grille: View {
    var body: some View {
        ReactiveLight(source: .signal(.master)) { level in
            Canvas { ctx, _ in
                for i in 0..<15 {
                    for j in 0..<6 {
                        let center = CGPoint(x: 7 + CGFloat(i) * 5.55, y: 4 + CGFloat(j) * 5.35)
                        let dot = CGRect(x: center.x - 1.56, y: center.y - 1.56, width: 3.12, height: 3.12)
                        let energy = unit(1.32 * level * 8 - abs(Double(i - 7))) * min(1, 8 * level)
                        let light: Color = (i + j).isMultiple(of: 4) ? .white : .moss
                        ctx.fill(Path(ellipseIn: dot), with: .color(Color.muted.opacity(0.26)))
                        if energy > 0 { ctx.fill(Path(ellipseIn: dot), with: .color(light.opacity(energy))) }
                    }
                }
            }
        }.frame(width: 94, height: 35).accessibilityHidden(true)
    }
}

private enum HeaderControl {
    static let height: CGFloat = 44
}

private struct PerformStyle: ButtonStyle {
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.ink)
            .background {
                Capsule().fill(LinearGradient(colors: [.moss, .skyBlue], startPoint: .leading, endPoint: .trailing))
                    .brightness(configuration.isPressed ? -0.11 : hover ? 0.08 : 0)
                    // A bright fill looks taller than the adjacent dark selector.
                    .padding(.vertical, 1.5)
                    .shadow(color: Color.moss.opacity(hover ? 0.13 : 0.04), radius: 7)
            }
            .contentShape(Capsule())
            .onHover { hover = $0 }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: hover)
    }
}

private struct Header: View {
    @Bindable var s: Studio
    let layout: PadLayout
    @State private var calibration = false
    @State private var timing = false
    var body: some View {
        HStack(spacing: s.mpe ? 8 : 14) {
            // Keep the native traffic lights clear in a window. In full
            // screen the logo lines up with the controls directly below it.
            if !s.fullscreen && s.window != nil { Color.clear.frame(width: 85, height: 1) }
            HStack(spacing: 10) {
                HStack(spacing: 3.8) {
                    ForEach([11, 23, 30, 18, 10], id: \.self) { h in
                        Capsule().fill(Color.moss).frame(width: 2.2, height: CGFloat(h))
                    }
                }.rotationEffect(.degrees(18))
                Text("InstruPad").font(.system(size: 26, weight: .semibold, design: .rounded)).tracking(-0.88)
                    .lineLimit(1).fixedSize()
            }
            Groove(vertical: true).frame(height: 26)
            #if !APP_STORE
            Button {
                s.raw.toggle()
            } label: {
                HStack(spacing: 7) {
                    SignalLamp(on: s.capturing ? s.rawActive : s.raw).frame(width: 10, height: 10)
                    Etch("Touch", 11.5, 1.15)
                        .foregroundStyle((s.capturing ? s.rawActive : s.raw) ? Color.moss : .muted)
                }.frame(height: 34).contentShape(Rectangle())
            }.help("Use enhanced trackpad input. In Perform the light shows whether raw contact data is available.")
            #endif
            Button {
                s.mpe.toggle()
            } label: {
                HStack(spacing: 7) {
                    SignalLamp(on: s.mpe).frame(width: 10, height: 10)
                    Etch("MPE", 11.5, 1.15).foregroundStyle(s.mpe ? Color.moss : .muted)
                }.frame(height: 34).contentShape(Rectangle())
            }.help("Send gestures and notes to InstruPad MPE")
            if s.mpe {
                PanelPicker(name: "MPE timbre (CC74)", value: s.mpeRoute.rawValue) {
                    HStack(spacing: 4) {
                        Etch("CC74", 10, 0.6)
                        Text(s.mpeRoute.badge).font(.system(size: 11, weight: .bold)).foregroundStyle(Color.moss)
                        Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                    }.frame(height: 34).contentShape(Rectangle())
                } choices: {
                    ForEach(MPERoute.allCases, id: \.self) { route in
                        ChoiceRow(route.rawValue, route.detail, selected: s.mpeRoute == route) {
                            s.mpeRoute = route
                        }
                    }
                }.fixedSize()
            }
            Spacer(minLength: 1)
            ArpButton(s: s)
            sound
            Button {
                s.performMode()
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: s.capturing ? "switch.2" : "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Etch(s.capturing ? "Controls" : "Perform", 12.5, 1.05)
                    Image(systemName: "return").font(.system(size: 12, weight: .semibold)).accessibilityHidden(true)
                }.frame(width: 146, height: HeaderControl.height)
            }.buttonStyle(PerformStyle())
                .accessibilityLabel(s.capturing ? "Controls" : "Perform").help("Switch between trackpad performance and controls    ↩")
            Spacer(minLength: 1)
            Button {
                timing.toggle()
            } label: {
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    HStack(spacing: 6) {
                        Image(systemName: "timer").font(.system(size: 14, weight: .medium))
                        Text("\(s.audio.bufferFrames) frames").monospacedDigit().fixedSize()
                    }.frame(height: 32).contentShape(Rectangle())
                }
            }.popover(isPresented: $timing) { TimingPanel(s: s) }.help("Audio timing and buffer size")
            Button {
                calibration.toggle()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "rectangle").font(.system(size: 14, weight: .medium))
                    Text(
                        layout.fit < 0.9999
                            ? String(format: "%.0f%%", layout.fit * 100)
                            : !layout.centered ? "Shifted" : s.padGeometry.autoDetected ? "1 : 1" : "Calibrate")
                }.frame(height: 32).contentShape(Rectangle())
            }.popover(isPresented: $calibration) { PadCalibration(s: s, fit: layout.fit) }
                .help("Match the glass to your physical trackpad. Full screen centers it on the display.")
            Groove(vertical: true).frame(height: 26)
            LearnButton(s: s)
            #if !APP_STORE
            Button {
                s.showGestureSetup()
            } label: {
                let warning = s.capturing && s.gestureStatus != .active
                Image(systemName: warning ? "exclamationmark.shield" :
                        s.gestureStatus == .active ? "checkmark.shield.fill" : "shield")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(warning ? Color.apricot : (s.gestureStatus == .active ? .moss : .muted))
                    .frame(width: 24, height: 34).contentShape(Rectangle())
            }.help("Gesture Lock setup").accessibilityLabel("Gesture Lock")
            #endif
            Button {
                s.showingKeys.toggle()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "keyboard").font(.system(size: 16, weight: .medium))
                    Text("Keys").font(.system(size: 13, weight: .semibold)).fixedSize()
                    KeyMark("/", active: s.showingKeys)
                }
                .foregroundStyle(s.showingKeys ? Color.moss : .pearl)
                .frame(height: 34).contentShape(Rectangle())
            }.accessibilityLabel("Keyboard map").accessibilityValue(s.showingKeys ? "Open" : "Closed")
                .help("Show or hide all keyboard shortcuts    /")
            options
            Color.clear.frame(width: 94, height: 1)
        }.padding(.horizontal, 22).lineLimit(1)
    }
    var sound: some View {
        HStack(spacing: 2) {
            arrow(false)
            Groove(vertical: true).frame(height: 32)

            SoundLibrary(s: s)
            arrow(true)
            Groove(vertical: true).frame(height: 25)
            Button {
                s.favorite()
            } label: {
                Image(systemName: s.starred ? "heart.fill" : "heart")
                    .foregroundStyle(s.starred ? Color.moss : .white)
                    .font(.system(size: 16, weight: .regular)).frame(width: 36, height: 40).contentShape(Rectangle())
            }.help("Save or remove this exact sound and mix")
        }
        .padding(.horizontal, 7)
        .frame(height: HeaderControl.height).background(Color.ink.opacity(0.76), in: Capsule())
    }
    func arrow(_ next: Bool) -> some View {
        Button {
            s.change(next ? 1 : -1)
        } label: {
            Image(systemName: next ? "arrow.right" : "arrow.left")
                .font(.system(size: 15, weight: .medium)).frame(width: 36, height: 40)
                .foregroundStyle(.white.opacity(0.9)).contentShape(Rectangle())
        }.disabled(s.discovering && !next && !s.canGoBack)
            .help(s.discovering
                ? (next ? (s.canGoForward ? "Recall next idea  →" : "Make a new sound  →") : "Recall last idea  ←")
                : (next ? "Next sound  →" : "Previous sound  ←"))
    }
    var options: some View {
        Menu {
            Button("Keyboard map    /") { s.showingKeys.toggle() }
            Button("How to play    ?") { s.showGuide() }
            Divider()
            Picker("Pitch", selection: $s.keymap.mode) {
                ForEach(PitchMode.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
            }
            Toggle("Octave split    \\", isOn: $s.splitOctaves)
            #if !APP_STORE
            Toggle("Enhanced trackpad input", isOn: $s.raw)
            #endif
            Picker("Haptic guides", selection: $s.haptics) {
                ForEach(HapticMode.allCases, id: \.self) { mode in
                    Label(mode.rawValue, systemImage: mode.symbol).tag(mode).help(mode.hint)
                }
            }
            Button("Pressure curve    C") { s.togglePressure() }
            #if !APP_STORE
            Button("Gesture Lock…") { s.showGestureSetup() }
            #endif
            MIDIClockMenu(s: s)
            Toggle("Send MPE output", isOn: $s.mpe)
            if s.mpe {
                Picker("CC74 source", selection: $s.mpeRoute) {
                    ForEach(MPERoute.allCases, id: \.self) { route in Text(route.rawValue).tag(route) }
                }
                Button("Resend MPE configuration") { s.midi.configure() }
            }
            Button("Reset expression controls") {
                let enabled = s.neural.enabled
                let profile = s.neural.profile
                var settings = NeuralSettings()
                settings.enabled = enabled
                settings.profile = profile
                settings.depth = s.neural.depth
                settings.coupling = s.neural.coupling
                s.neural = settings
            }
            Button("Restart audio") { s.audio.start() }
            Divider()
            Button("Export loop as WAV…") { s.export() }.disabled(s.loop.count == 0 || !s.canTransfer)
            Button("Export MIDI…") { s.exportMIDI() }.disabled(s.loop.count == 0 || !s.canTransfer)
            Button("Stop all sound    Esc") { s.panic() }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 18, weight: .bold)).frame(height: 36)
        }.cleanMenu()
    }
}
