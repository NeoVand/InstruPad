import SwiftUI

/// Each contact reflects at its horizontal position on the expression rail.
/// A thumb lights a wider patch, and each click has a distinct hue.
private struct ContactRail: View {
    @Environment(ConsoleLights.self) private var lights: ConsoleLights?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let points = lights?.points ?? []
        Canvas { ctx, size in
            let y = size.height / 2
            let track = Path(roundedRect: CGRect(x: 0, y: y - 0.5, width: size.width, height: 1), cornerRadius: 1)
            ctx.fill(
                track,
                with: .linearGradient(
                    Gradient(colors: [.moss.opacity(0.13), .moss.opacity(0.44), .muted.opacity(0.22), .clear]),
                    startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
            for point in points {
                let x = 1.5 + point.x * (size.width - 3)
                let tint: Color =
                    point.stage == 2 ? .iris : point.stage == 1 ? .apricot : .moss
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
                light.fill(Path(ellipseIn: CGRect(x: x - 2, y: y - 2, width: 4, height: 4)), with: .color(tint))
            }
        }.frame(height: 13).allowsHitTesting(false).accessibilityHidden(true)
    }
}

enum CenterRail {
    static let inset: CGFloat = 0.023
}

struct ExpressionBank: View {
    @Bindable var s: Studio
    var body: some View {
        GeometryReader { g in
            let compact = g.size.width < 700
            let inset = g.size.width * CenterRail.inset
            let d = min(138, g.size.height - 78, g.size.width * 0.166)
            VStack(spacing: 0) {
                HStack(spacing: compact ? 4 : 7) {
                    HardwareToggle(on: $s.neural.enabled).accessibilityLabel("Neural expression")
                    Etch("Neural expression", compact ? 12 : 13, compact ? 1.0 : 1.45)
                    KeyMark("N")
                    Spacer(minLength: 0)
                    LayerModes(s: s, compact: compact)
                    Spacer(minLength: 0)
                    KeyMark("T")
                    Selector(name: "Neural profile", value: s.neural.profile.rawValue, glass: true) {
                        ForEach(TouchProfile.allCases, id: \.self) { p in
                            ChoiceRow(p.rawValue, p.caption, selected: p == s.neural.profile, symbol: p.icon) {
                                s.neural.profile = p
                            }
                        }
                        Divider()
                        ChoiceRow("Load Undertow    U", symbol: "arrow.down.circle") { s.undertow() }
                    }
                    #if !APP_STORE
                    Image(systemName: "arrow.right").foregroundStyle(Color.muted).accessibilityHidden(true)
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
                }.padding(.horizontal, inset)
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    MetalKnob("Depth", $s.neural.depth, 0.9, d, glass: true, expression: .depth)
                    MetalKnob("Motion", $s.neural.motion, 0.58, d, glass: true, expression: .motion)
                    MetalKnob("Hand link", $s.neural.coupling, 0.86, d, glass: true, expression: .link)
                    #if !APP_STORE
                    MetalKnob("Area blend", $s.neural.areaMix, 0.80, d, glass: true, expression: .blend)
                    #endif
                }
                .opacity(s.neural.enabled ? 1 : 0.58)
                .padding(.horizontal, inset)
                .background { NeuralCurrent(enabled: s.neural.enabled).padding(.bottom, 16) }
                Spacer(minLength: 0)
                ContactRail().padding(.horizontal, inset)
            }.padding(.top, 14)
        }
    }
}

private struct LayerModes: View {
    let s: Studio
    let compact: Bool
    var body: some View {
        let layered = s.scene.layers.filter { $0.enabled && $0.gain > 0 && $0.route.allows(.pad) }.count > 1
        HStack(spacing: compact ? 1 : 4) {
            KeyMark("O")
            ForEach(LayerBlend.allCases, id: \.self) { mode in
                let selected = s.scene.layerMode == mode
                let hint = layered || mode == .stack ? mode.hint : "Use two or more surface layers. Try Sea Glass."
                Button {
                    s.scene.layerMode = mode
                } label: {
                    Text(mode.rawValue).font(.system(size: compact ? 13 : 14, weight: .medium, design: .rounded))
                        .fixedSize().padding(.horizontal, compact ? 7 : 10).frame(height: 27)
                }.buttonStyle(HardwareKey(lit: selected, subtle: true))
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
        GeometryReader { g in
            let inset = g.size.width * CenterRail.inset
            HStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { i in
                    LayerStrip(s: s, index: i, compact: g.size.height < 146)
                        .padding(.horizontal, inset)
                        .frame(width: g.size.width / 3)
                        .consoleBank(.layer(i))
                }
            }
        }
    }
}

/// A meter for each layer, including recorded voices and their release tails.
private struct LayerMeter: View {
    @Environment(\.bank) private var bank

    var body: some View {
        ReactiveLight(source: .bank, meter: true) { amount in
            Canvas { ctx, size in
                let count = 16
                let pitch = size.width / Double(count)
                for i in 0..<count {
                    let level = unit(Double(count) * amount - Double(i))
                    let shape = abs(sin(1.17 * Double(i) + 0.42) * cos(0.46 * Double(i)))
                    let h = size.height * (0.20 + 0.68 * shape + 0.12 * level)
                    let led = Path(
                        roundedRect: CGRect(
                            x: pitch * (Double(i) + 0.22), y: (size.height - h) / 2, width: pitch * 0.56,
                            height: h), cornerRadius: pitch * 0.28)
                    ctx.fill(led, with: .color(bank.light.opacity(0.24 + 0.76 * level)))
                }
            }
        }.frame(maxWidth: 78).frame(height: 14)
    }
}

private extension Routing {
    var inputIcon: String {
        switch self {
        case .both: return "square.grid.2x2"
        case .melody: return "music.note"
        case .pad: return "hand.tap"
        case .keys: return "keyboard"
        case .chords: return "square.stack.3d.up"
        }
    }
}

private struct LayerStrip: View {
    @Bindable var s: Studio
    let index: Int
    let compact: Bool
    @Environment(\.bank) private var bank
    @State private var editor: SynthPage?
    @State private var pointingAtVoice = false
    var layer: Layer { s.scene.layers[index] }
    var name: String { "Layer " + ["A", "B", "C"][index] }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button {
                    s.scene.layers[index].enabled.toggle()
                } label: {
                    HStack(spacing: 7) {
                        SignalLamp(on: layer.enabled).frame(width: 9, height: 9)
                        Etch(name, 13, 1.4).foregroundStyle(layer.enabled ? bank.light : .muted).fixedSize()
                        Spacer(minLength: 0)
                        LayerMeter()
                    }.frame(maxWidth: .infinity).contentShape(Rectangle())
                }.help(layer.enabled ? "Mute \(layer.name)" : "Enable \(layer.name)")
                    .accessibilityLabel(name).accessibilityValue(layer.enabled ? "On" : "Muted")
                Button { s.focusSynth(index) } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(layer.enabled ? bank.light : .muted)
                        .frame(width: 27, height: compact ? 21 : 25)
                }.buttonStyle(HardwareKey(lit: s.visibleSynthSlot == index, subtle: true))
                    .accessibilityLabel("Edit \(name)")
                    .help("Edit \(layer.name), filter and layer LFO    ⌥\(index + 1)")
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                MetalKnob("Pan", $s.scene.layers[index].pan.normalized(-1, 1), 0.5, 49, glass: true) {
                    let amount = Int(($0 * 200 - 100).rounded())
                    return amount == 0 ? "Center" : "\(abs(amount)) \(amount < 0 ? "L" : "R")"
                }.frame(width: 49)
                VStack(spacing: 0) {
                    instrument
                    PanelPicker(name: "Send these inputs to \(name)", value: layer.route.rawValue) {
                        pickerLabel(layer.route.rawValue, size: 14, weight: .medium).frame(height: compact ? 22 : 28)
                    } choices: {
                        ForEach(Routing.allCases, id: \.self) { route in
                            ChoiceRow(route.rawValue, selected: route == layer.route, symbol: route.inputIcon) {
                                s.scene.layers[index].route = route
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Etch("Octave", 11, 1).foregroundStyle(Color.muted)
                Spacer(minLength: 0)
                OctaveControl(name: name, octave: $s.scene.layers[index].octave, tint: bank.light)
            }
        }.padding(.vertical, compact ? 1 : 3)
            .popover(item: $editor) { page in
                SynthEditor(s: s, index: index, page: page)
            }
    }

    private func pickerLabel(_ text: String, size: CGFloat, weight: Font.Weight) -> some View {
        Text(text).font(.system(size: size, weight: weight, design: .rounded))
            .lineLimit(1).minimumScaleFactor(0.76)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 22)
            .overlay(alignment: .trailing) {
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.muted).accessibilityHidden(true)
            }
    }

    var instrument: some View {
        Button { editor = .browse } label: {
            VStack(spacing: 0) {
                pickerLabel(layer.name, size: 15, weight: .semibold)
                TimbreLandscape(layer: layer).frame(height: compact ? 25 : 32)
            }.opacity(layer.enabled ? 1 : 0.55)
            .background(bank.light.opacity(editor == .browse ? 0.14 : pointingAtVoice ? 0.075 : 0),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { pointingAtVoice = $0 }
            .accessibilityLabel("\(name) instrument").accessibilityValue(layer.name)
            .help("Browse instruments for \(name)")
    }
}

/// Aligned headings across the performance surface. Only these controls
/// scale. The glass keeps its independently calibrated size and position.
private struct SideBank<Top: View, Middle: View, Bottom: View>: View {
    let alignment: Alignment
    let top: Top
    let middle: Middle
    let bottom: Bottom

    var body: some View {
        GeometryReader { g in
            let unit = g.size.height / 930
            let inset = min(22 * unit, max(5, (g.size.width - 316 * unit) * 0.5))
            let width = min(320 * unit, g.size.width - 2 * inset)
            VStack(spacing: 38 * unit) {
                top.fittingPanel(316, 294, maxZoom: 1.35).frame(height: 294 * unit)
                middle.fittingPanel(316, 262, maxZoom: 1.35).frame(height: 262 * unit)
                bottom.fittingPanel(316, 258, maxZoom: 1.35).frame(height: 258 * unit)
            }
            .frame(width: width)
            .frame(width: g.size.width - 2 * inset, height: g.size.height, alignment: alignment)
            .padding(.horizontal, inset)
        }
    }
}

struct LeftBank: View {
    @Bindable var s: Studio
    var body: some View {
        SideBank(
            alignment: .leading,
            top: MotionPanel(s: s).background(Spill()).consoleBank(.motion),
            middle: SoundPanel(s: s).background(Spill()).consoleBank(.sound),
            bottom: Footer(s: s).background(Spill()).consoleBank(.transport))
    }
}

struct RightBank: View {
    @Bindable var s: Studio
    var body: some View {
        SideBank(
            alignment: .trailing,
            top: DynamicsPanel(s: s).background(Spill()).consoleBank(.pressure),
            middle: EffectsPanel(s: s).background(Spill()).consoleBank(.effects),
            bottom: Mixer(s: s).background(Spill()).consoleBank(.mixer))
    }
}
