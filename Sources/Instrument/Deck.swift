import SwiftUI

struct Deck: View {
    @Bindable var s: Studio
    @State var feedback = ParameterFeedback()
    @State private var guide = false
    @AppStorage("padWidthMM") private var width = 0.0
    @AppStorage("padHeightMM") private var height = 0.0
    @AppStorage("displayWidthMM") private var displayWidth = 0.0
    @AppStorage("padOffsetMM") private var offset = 0.0

    var body: some View {
        GeometryReader { g in
            let sensor = s.padGeometry.size(widthMM: width, heightMM: height, displayWidthMM: displayWidth)
            let shift = s.padGeometry.offset(pointsForMM: offset, displayWidthMM: displayWidth)
            let layout = PadLayout(canvas: g.size, sensor: sensor, offset: s.padCenterOffset + shift)
            ZStack(alignment: .topLeading) {
                Chassis()
                Header(s: s, layout: layout).fittingPanel(1460, 69)
                    .frame(width: g.size.width, height: layout.header)
                // One compositing pass for the moving lights. Each extra
                // render layer requires another synchronous display lookup.
                // Keep native menu controls and the Metal view outside it.
                ZStack(alignment: .topLeading) {
                    HStack {
                        if s.fullscreen { Grille() }
                        Spacer()
                        Grille()
                    }.padding(.horizontal, 20)
                        .fittingPanel(1460, 69)
                        .frame(width: g.size.width, height: layout.header)
                        .allowsHitTesting(false)
                    LeftBank(s: s).placed(layout.left)
                    RightBank(s: s).placed(layout.right)
                    if s.showingKeys {
                        ShortcutMap(s: s).fittingPanel(712, 325, maxZoom: 1.18)
                            .placed(layout.expression.union(layout.layers))
                    } else {
                        Group {
                            if s.showingPressure {
                                PressurePanel(s: s).padding(.horizontal, 12).padding(.vertical, 5)
                                    .fittingPanel(740, 187).background(Spill())
                            } else {
                                ExpressionBank(s: s).fittingPanel(640, 184)
                                    .background(NeuralCurrent(enabled: s.neural.enabled))
                            }
                        }
                        .consoleBank(.neural)
                        .placed(layout.expression)
                        LayerBank(s: s).fittingPanel(655, 150)
                            .consoleBank(.layers)
                            .placed(layout.layers)
                    }
                }.frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                    .drawingGroup()
                PlaySurface(s: s)
                    .background {
                        RoundedRectangle(cornerRadius: layout.pad.width * 0.041, style: .continuous)
                            .fill(.black)
                            .shadow(color: .cyan.opacity(0.13), radius: 14, y: 5)
                            .shadow(color: .black.opacity(0.85), radius: 11, y: -5)
                    }
                    .placed(layout.pad)
                ParameterDisplay(s: s)
                    .placed(layout.readout)
                    .allowsHitTesting(false)
            }
        }
        .foregroundStyle(Color.pearl)
        .buttonStyle(.plain)
        .environment(feedback)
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
        .sheet(isPresented: $guide) { Guide(s: s, show: $guide) }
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
                        let x = CGFloat(i) * 6 + CGFloat(j % 2) * 3 + 2
                        let y = CGFloat(j) * 5.3 + 4
                        let r = 2.1 - pow((x - 45) / 55, 2) - pow((y - 17) / 26, 2)
                        let dot = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                        let strength = unit(1.25 * level * 8 - abs(Double(i - 7))) * min(1, 8 * level)
                        let color: Color = i == 7 ? .white : abs(i - 7) < 5 ? .cyan : .moss
                        ctx.fill(Path(ellipseIn: dot.offsetBy(dx: 0, dy: 1)), with: .color(.white.opacity(0.17)))
                        ctx.fill(Path(ellipseIn: dot), with: .color(Color(hex: 0x030b10)))
                        if strength > 0 {
                            ctx.fill(Path(ellipseIn: dot), with: .color(color.opacity(strength)))
                        }
                    }
                }
            }
        }.frame(width: 94, height: 35).accessibilityHidden(true)
    }
}

private struct Header: View {
    @Bindable var s: Studio
    let layout: PadLayout
    @State private var calibration = false
    @State private var timing = false
    var body: some View {
        HStack(spacing: s.mpe ? 8 : 13) {
            Color.clear.frame(width: 94, height: 1)
            HStack(spacing: 10) {
                HStack(spacing: 3.8) {
                    ForEach([11, 23, 30, 18, 10], id: \.self) { h in
                        Capsule().fill(Color.moss).frame(width: 2.2, height: CGFloat(h))
                    }
                }.rotationEffect(.degrees(18))
                Text("InstruPad").font(.system(size: 27, weight: .regular)).tracking(-0.95)
                    .lineLimit(1).fixedSize()
            }.shadow(color: .black, radius: 1, y: 1)
            Groove(vertical: true).frame(height: 26)
            #if !APP_STORE
            Button {
                s.raw.toggle()
            } label: {
                HStack(spacing: 7) {
                    SignalLamp(on: s.capturing ? s.rawActive : s.raw).frame(width: 10, height: 10)
                    Etch("Touch", 11, 1.2)
                }.frame(height: 34).contentShape(Rectangle())
            }.help("Use enhanced trackpad input. In Perform the light shows whether raw contact data is available.")
            #endif
            Button {
                s.mpe.toggle()
            } label: {
                HStack(spacing: 7) {
                    SignalLamp(on: s.mpe).frame(width: 10, height: 10)
                    Etch("MPE", 12, 1.2)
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
            sound
            Button {
                s.performMode()
            } label: {
                HStack(spacing: 9) {
                    #if APP_STORE
                    Image(systemName: s.capturing ? "slider.horizontal.3" : "play.fill")
                    #else
                    Image(
                        systemName: s.capturing
                            ? (s.gestureStatus == .active ? "checkmark.shield.fill" : "exclamationmark.shield")
                            : "play.fill")
                    #endif
                    Etch(s.capturing ? "Controls" : "Perform", 13, 1)
                    KeyMark("↩", size: 13)
                }.frame(width: 148, height: 43)
            }.buttonStyle(HardwareKey(lit: true)).help("Switch between trackpad performance and controls    ↩")
            Spacer(minLength: 1)
            Button {
                timing.toggle()
            } label: {
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    HStack(spacing: 6) {
                        Image(systemName: "timer")
                        Text("\(s.audio.bufferFrames) frames").monospacedDigit().fixedSize()
                    }.frame(height: 32).contentShape(Rectangle())
                }
            }.popover(isPresented: $timing) { TimingPanel(s: s) }.help("Audio timing and buffer size")
            Button {
                calibration.toggle()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "ruler")
                    Text(
                        layout.fit < 0.9999
                            ? String(format: "%.0f%%", layout.fit * 100)
                            : !layout.centered ? "Shifted" : s.padGeometry.autoDetected ? "1 : 1" : "Calibrate")
                }.frame(height: 32).contentShape(Rectangle())
            }.popover(isPresented: $calibration) { PadCalibration(s: s, fit: layout.fit) }
                .help("Match the glass to your physical trackpad. Full screen centers it on the display.")
            Groove(vertical: true).frame(height: 26)
            #if APP_STORE
            Button {
                s.showGuide()
            } label: {
                Image(systemName: "questionmark.circle").font(.system(size: 17))
            }.help("Playing guide    ?  or  ⌘/").accessibilityLabel("Playing guide")
            #else
            Button {
                s.showGestureSetup()
            } label: {
                Image(systemName: s.gestureStatus == .active ? "checkmark.shield.fill" : "shield")
                    .font(.system(size: 17))
            }.help("Gesture Lock setup").accessibilityLabel("Gesture Lock")
            #endif
            Button {
                s.showingKeys.toggle()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "keyboard").font(.system(size: 16))
                    Text("Keys").font(.system(size: 13, weight: .semibold)).fixedSize()
                    KeyMark("/", active: s.showingKeys)
                }
                .foregroundStyle(s.showingKeys ? Color.moss : .pearl)
                .frame(height: 34).contentShape(Rectangle())
            }.accessibilityLabel("Keyboard map").accessibilityValue(s.showingKeys ? "Open" : "Closed")
                .help("Show or hide all keyboard shortcuts    /")
            options
            Color.clear.frame(width: 94, height: 1)
        }.padding(.horizontal, 20).lineLimit(1)
    }
    var sound: some View {
        HStack(spacing: 2) {
            arrow(false)
            Groove(vertical: true).frame(height: 32)

            PanelPicker(name: "Sound", value: s.scene.name) {
                HStack(spacing: 10) {
                    Text(s.scene.name).font(.system(size: 20, weight: .regular)).lineLimit(1)
                        .minimumScaleFactor(0.65)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .medium))
                }.frame(width: 208, height: 40).foregroundStyle(.white)
            } choices: {
                ChoiceRow(s.discovering ? "Close Discover    I" : "Discover instruments    I", symbol: "sparkles") {
                    s.toggleDiscovery()
                }
                if !s.favorites.isEmpty {
                    Etch("Saved sounds", 10, 1.4).padding(.leading, 10).padding(.top, 7)
                    ForEach(s.favorites.indices, id: \.self) { i in
                        ChoiceRow(s.favorites[i].name, selected: s.scene == s.favorites[i], symbol: "heart.fill") {
                            s.select(s.favorites[i])
                        }
                    }
                }
                Etch("Factory sounds", 10, 1.4).padding(.leading, 10).padding(.top, 7)
                ForEach(Scene.library.indices, id: \.self) { i in
                    let sound = Scene.library[i]
                    ChoiceRow(
                        sound.name, sound.layers.filter(\.enabled).map(\.name).joined(separator: " · "),
                        selected: s.scene.name == sound.name
                    ) { s.select(sound) }
                }
                if !s.discovery.recent.isEmpty {
                    Etch("Recently generated", 10, 1.4).padding(.leading, 10).padding(.top, 7)
                    ForEach(s.discovery.recent.indices, id: \.self) { i in
                        ChoiceRow(s.discovery.recent[i].name, selected: s.scene == s.discovery.recent[i]) {
                            s.select(s.discovery.recent[i])
                        }
                    }
                }
            }
            arrow(true)
            Button {
                s.favorite()
            } label: {
                Image(systemName: s.starred ? "heart.fill" : "heart")
                    .foregroundStyle(s.starred ? Color.moss : .white)
                    .font(.system(size: 16, weight: .regular)).frame(width: 30, height: 38)
            }.help("Save or remove this exact sound and mix")
        }
        .padding(.leading, 5).padding(.trailing, 13)
        .frame(height: 45).glassDisplay(16)
    }
    func arrow(_ next: Bool) -> some View {
        Button {
            s.change(next ? 1 : -1)
        } label: {
            Image(systemName: next ? "arrow.right" : "arrow.left")
                .font(.system(size: 13, weight: .regular)).frame(width: 36, height: 38)
                .foregroundStyle(.white.opacity(0.9)).contentShape(Rectangle())
        }.disabled(s.discovering && !next && !s.canGoBack)
            .help(next ? "Next sound  →" : "Previous sound  ←")
    }
    var options: some View {
        Menu {
            Button("Keyboard map    /") { s.showingKeys.toggle() }
            Button("How to play    ?") { s.showGuide() }
            Divider()
            Picker("Pitch", selection: $s.keymap.mode) {
                ForEach(PitchMode.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
            }
            #if !APP_STORE
            Toggle("Enhanced trackpad input", isOn: $s.raw)
            #endif
            Button("Pressure curve    C") { s.togglePressure() }
            #if !APP_STORE
            Button("Gesture Lock…") { s.showGestureSetup() }
            #endif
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
            Button("Export loop as WAV…") { s.export() }.disabled(s.loop.count == 0 || s.exporting)
            Button("Stop all sound    Esc") { s.panic() }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 18, weight: .bold)).frame(height: 36)
        }.cleanMenu()
    }
}
