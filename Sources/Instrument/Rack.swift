import SwiftUI

/// The lower edge of the expression glass is a light guide. Each contact
/// reflects at its horizontal position. A thumb lights a wider patch.
private struct ContactRail: View {
    @Environment(ConsoleLights.self) private var lights: ConsoleLights?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let points = lights?.points ?? []
        Canvas { ctx, size in
            let y = size.height / 2
            let track = Path(roundedRect: CGRect(x: 0, y: y - 0.75, width: size.width, height: 1.5), cornerRadius: 1)
            ctx.fill(
                track,
                with: .linearGradient(
                    Gradient(colors: [.clear, .cyan.opacity(0.42), .clear]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
            for point in points {
                let x = 1.5 + point.x * (size.width - 3)
                let tint: Color =
                    point.stage == 2 ? .init(hex: 0xda92ff) : point.stage == 1 ? .init(hex: 0xffae42) : .cyan
                let reach = 10 + 28 * point.width + 10 * point.strength
                let extent = CGRect(x: x - reach, y: 0, width: 2 * reach, height: size.height)
                let glow = Gradient(colors: [.clear, tint, .white, tint, .clear])
                var light = ctx
                light.opacity = 0.36 + 0.64 * point.strength
                light.fill(
                    track,
                    with: .linearGradient(
                        glow, startPoint: CGPoint(x: x - reach, y: y),
                        endPoint: CGPoint(x: x + reach, y: y)))
                if !reduceMotion {
                    light.fill(
                        Path(extent),
                        with: .radialGradient(
                            Gradient(colors: [.white, tint.opacity(0.75), .clear]),
                            center: CGPoint(x: x, y: y), startRadius: 0, endRadius: y))
                }
                light.fill(Path(ellipseIn: CGRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3)), with: .color(.white))
            }
        }.frame(height: 17).allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct ExpressionBank: View {
    @Bindable var s: Studio
    var body: some View {
        GeometryReader { g in
            let d = min(151, g.size.height - 82, (g.size.width - 72) / 4.45)
            VStack(spacing: 0) {
                HStack(spacing: g.size.width < 725 ? 6 : 9) {
                    HardwareToggle(on: $s.neural.enabled).accessibilityLabel("Neural expression")
                    Text(g.size.width < 745 ? "NEURAL" : "NEURAL EXPRESSION")
                        .tracking(1.7).font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white).shadow(color: .black, radius: 2, y: 1)
                    KeyMark("N")
                    Spacer(minLength: 0)
                    LayerModes(s: s)
                    Spacer(minLength: 0)
                    KeyMark("T")
                    Selector(name: "Neural profile", value: s.neural.profile.rawValue, glass: true) {
                        ForEach(TouchProfile.allCases, id: \.self) { p in
                            ChoiceRow(p.rawValue, p.caption, selected: p == s.neural.profile, symbol: p.icon) {
                                s.neural.profile = p
                            }
                        }
                        Divider()
                        ChoiceRow("Load Undertow    U", symbol: "water.waves") { s.undertow() }
                    }
                    #if !APP_STORE
                    Image(systemName: "arrow.right").foregroundStyle(.white)
                    Selector(
                        name: "Blend toward this sound as the contact widens", value: s.neural.areaProfile.rawValue,
                        glass: true
                    ) {
                        ForEach(TouchProfile.allCases.filter { $0 != s.neural.profile }, id: \.self) { p in
                            ChoiceRow(p.rawValue, p.caption, selected: p == s.neural.areaProfile, symbol: p.icon) {
                                s.neural.areaProfile = p
                            }
                        }
                    }
                    #endif
                }.padding(.horizontal, g.size.width < 755 ? 0 : 10)
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    MetalKnob("Depth", $s.neural.depth, 0.9, d, glass: true, expression: .depth)
                    MetalKnob("Motion", $s.neural.motion, 0.58, d, glass: true, expression: .motion)
                    MetalKnob("Hand link", $s.neural.coupling, 0.86, d, glass: true, expression: .link)
                    #if !APP_STORE
                    MetalKnob("Area blend", $s.neural.areaMix, 0.80, d, glass: true, expression: .blend)
                    #endif
                }.opacity(s.neural.enabled ? 1 : 0.58)
                Spacer(minLength: 0)
            }.padding(.horizontal, 37).padding(.top, 14).padding(.bottom, 18)
                .overlay(alignment: .bottom) {
                    ContactRail().padding(.horizontal, g.size.height * 0.50).padding(.bottom, 1)
                }
        }
    }
}

private struct LayerModes: View {
    let s: Studio
    var body: some View {
        let layered = s.scene.layers.filter { $0.enabled && $0.gain > 0 && $0.route.allows(.pad) }.count > 1
        HStack(spacing: 4) {
            KeyMark("O", size: 11)
            ForEach(LayerBlend.allCases, id: \.self) { mode in
                let selected = s.scene.layerMode == mode
                let hint = layered || mode == .stack ? mode.hint : "Use two or more surface layers. Try Sea Glass."
                Button {
                    s.scene.layerMode = mode
                } label: {
                    Text(mode.rawValue).font(.system(size: 12, weight: .semibold))
                        .frame(width: mode == .rise ? 41 : 52, height: 24)
                }.buttonStyle(HardwareKey(lit: selected))
                    .help(hint + "    O cycles layer modes")
                    .accessibilityLabel(mode.rawValue + " layers")
                    .accessibilityHint(hint)
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.accessibilityElement(children: .contain).accessibilityLabel("Layer mode")
    }
}

struct LayerBank: View {
    @Bindable var s: Studio
    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { i in
                LayerStrip(s: s, index: i).consoleBank(.layer(i))
            }
        }.padding(.vertical, 5).padding(.horizontal, 2)
            .overlay {
                GeometryReader { g in
                    ForEach(1...2, id: \.self) { i in
                        Groove(vertical: true).position(x: g.size.width * CGFloat(i) / 3, y: g.size.height / 2)
                    }
                }.allowsHitTesting(false)
            }
    }
}

/// A pair of small segmented windows frames the layer name. They show
/// pre-master activity, including recorded voices and their release tails.
private struct LayerMeter: View {
    @Environment(\.bank) private var bank

    var body: some View {
        ReactiveLight(source: .bank, meter: true) { amount in
            Canvas { ctx, size in
                let pitch = size.width / 10
                for i in 0..<10 {
                    let led = Path(
                        roundedRect: CGRect(
                            x: pitch * Double(i), y: 0, width: pitch * 0.68,
                            height: size.height), cornerRadius: 1.1)
                    ctx.fill(led, with: .color(bank.light.opacity(0.17)))
                    let level = unit(10 * amount - Double(i))
                    if level > 0 {
                        ctx.fill(led, with: .color(bank.light))
                        ctx.fill(led, with: .color(.white.opacity(level * 0.8)))
                    }
                }
            }
        }.frame(width: 42, height: 6).shadow(color: bank.light.opacity(0.32), radius: 2)
    }
}

private struct LayerStrip: View {
    @Bindable var s: Studio
    let index: Int
    @Environment(\.bank) private var bank
    var layer: Layer { s.scene.layers[index] }
    var name: String { "Layer " + ["A", "B", "C"][index] }
    var body: some View {
        VStack(spacing: 4) {
            Button {
                s.scene.layers[index].enabled.toggle()
            } label: {
                HStack(spacing: 8) {
                    LayerMeter().scaleEffect(x: -1, y: 1)
                    SignalLamp(on: layer.enabled).frame(width: 11, height: 11)
                    Etch(name, 12, 1.8).foregroundStyle(layer.enabled ? bank.light : .pearl.opacity(0.55))
                    LayerMeter()
                }.frame(maxWidth: .infinity).frame(height: 22).contentShape(Rectangle())
            }.help(layer.enabled ? "Mute \(layer.name)" : "Enable \(layer.name)")
            Spacer(minLength: 0)
            HStack(spacing: 9) {
                MetalKnob("Pan", $s.scene.layers[index].pan.normalized(-1, 1), 0.5, 48, glass: true) {
                    let amount = Int(($0 * 200 - 100).rounded())
                    return amount == 0 ? "Center" : "\(abs(amount)) \(amount < 0 ? "L" : "R")"
                }.frame(width: 52)
                VStack(spacing: 3) {
                    instrument
                    Selector(name: "Send these inputs to \(name)", value: layer.route.rawValue) {
                        ForEach(Routing.allCases, id: \.self) { route in
                            ChoiceRow(route.rawValue, selected: route == layer.route) {
                                s.scene.layers[index].route = route
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 11) {
                Etch("Oct", 10, 1)
                ForEach(-2...2, id: \.self) { octave in
                    Button {
                        s.scene.layers[index].octave = octave
                    } label: {
                        Text(octave > 0 ? "+\(octave)" : "\(octave)")
                            .font(.system(size: 11, weight: .semibold)).frame(width: 22, height: 20)
                            .foregroundStyle(layer.octave == octave ? bank.light : Color.pearl.opacity(0.8))
                            .background(
                                layer.octave == octave ? bank.gem.opacity(0.20) : .clear,
                                in: RoundedRectangle(cornerRadius: 6)
                            )
                            .contentShape(Rectangle())
                    }.accessibilityLabel("\(name) octave \(octave)")
                }
            }
        }.padding(.horizontal, 9)
    }
    var instrument: some View {
        PanelPicker(name: "\(name) instrument", value: layer.name) {
            HStack(spacing: 6) {
                Text(layer.name).lineLimit(1).minimumScaleFactor(0.8)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }.font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white).shadow(color: .black, radius: 2, y: 1)
                .frame(maxWidth: .infinity).frame(height: 23)
                .frame(height: 43, alignment: .top)
                .background {
                    TimbreLandscape(layer: layer)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .glassDisplay(9).opacity(layer.enabled ? 1 : 0.55)
        } choices: {
            ForEach(["Neural", "Synths", "Acoustic"], id: \.self) { category in
                Etch(category, 10, 1.4).padding(.top, 7).padding(.leading, 10)
                ForEach(category == "Neural" ? 16..<17 : (category == "Synths" ? 0..<12 : 12..<16), id: \.self) { p in
                    ChoiceRow(
                        Scene.patches[p], selected: layer.patch == p,
                        symbol: p == 16 ? "water.waves" : p < 12 ? "waveform" : "music.note"
                    ) {
                        s.selectPatch(p, at: index)
                    }.disabled((12...15).contains(p) && !s.audio.synth.instruments.contains(p))
                }
            }
        }
    }
}

struct LeftBank: View {
    @Bindable var s: Studio
    var body: some View {
        GeometryReader { g in
            let gap = g.size.height * 0.025
            let h = g.size.height - 2 * gap
            VStack(spacing: gap) {
                MotionPanel(s: s).fittingPanel(360, 284)
                    .background(Spill()).frame(height: h * 0.354).consoleBank(.motion)
                SoundPanel(s: s).fittingPanel(344, 250)
                    .background(Spill()).frame(height: h * 0.314).consoleBank(.sound)
                Footer(s: s).fittingPanel(346, 262)
                    .background(Spill()).frame(height: h * 0.332).consoleBank(
                        .transport
                    )
            }
        }
    }
}

struct RightBank: View {
    @Bindable var s: Studio
    var body: some View {
        GeometryReader { g in
            let gap = g.size.height * 0.025
            let h = g.size.height - 2 * gap
            VStack(spacing: gap) {
                DynamicsPanel(s: s).fittingPanel(356, 304)
                    .background(Spill()).frame(height: h * 0.378).consoleBank(
                        .pressure
                    )
                EffectsPanel(s: s).fittingPanel(340, 256)
                    .background(Spill()).frame(height: h * 0.325).consoleBank(
                        .effects
                    )
                Mixer(s: s).fittingPanel(340, 213)
                    .background(Spill()).frame(height: h * 0.297).consoleBank(.mixer)
            }
        }
    }
}
