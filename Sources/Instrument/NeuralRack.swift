import Resonator
import SwiftUI

/// Each group of three folds follows one harmonic of the loudest gesture.
/// The moving highlight uses the two signed outputs of the hand oscillator,
/// including the release tail. No additional clock runs in this view.
private struct Rosette: View {
    let s: Studio
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Fold {
        let base, middle, shoulder, tip: CGPoint
        let tint: Color
        let light: Double

        var edge: Path {
            var path = Path()
            path.move(to: base)
            path.addCurve(to: tip, control1: middle, control2: shoulder)
            return path
        }

        // Halfway along the cubic edge, for shading across adjacent folds.
        var midpoint: CGPoint {
            CGPoint(
                x: (base.x + 3 * middle.x + 3 * shoulder.x + tip.x) / 8,
                y: (base.y + 3 * middle.y + 3 * shoulder.y + tip.y) / 8)
        }

        func paint(_ ctx: inout GraphicsContext, toward next: Fold) {
            let crown = CGPoint(x: (tip.x + next.tip.x) * 0.54, y: (tip.y + next.tip.y) * 0.54)
            var face = edge
            face.addQuadCurve(to: next.tip, control: crown)
            face.addCurve(to: next.base, control1: next.shoulder, control2: next.middle)
            face.closeSubpath()
            let enamel = Gradient(colors: [
                Color(hex: 0x091017), tint.opacity(0.14 * light), tint.opacity(0.91 * light),
                tint.opacity(0.16 * light), tint.opacity(0.5 * light),
            ])
            ctx.fill(face, with: .linearGradient(enamel, startPoint: base, endPoint: tip))
            let shadow = Gradient(colors: [tint.opacity(0.24 * light), .clear, .black.opacity(0.58)])
            ctx.fill(face, with: .linearGradient(shadow, startPoint: midpoint, endPoint: next.midpoint))
            var cap = Path()
            cap.move(to: tip)
            cap.addQuadCurve(to: next.tip, control: crown)
            ctx.stroke(cap, with: .color(tint.opacity(0.5 * light)), lineWidth: 0.85)
        }

        func highlight(_ ctx: inout GraphicsContext) {
            let reflection = Gradient(colors: [
                .white.opacity(0.15), tint.opacity(0.84), .white.opacity(0.9), tint.opacity(0.48),
            ])
            ctx.opacity = light
            ctx.stroke(edge, with: .linearGradient(reflection, startPoint: base, endPoint: tip), lineWidth: 0.86)
        }
    }

    private func draw(_ ctx: inout GraphicsContext, radius r: Double, display: MotionDisplay) {
        ctx.translateBy(x: r, y: r)
        let x = reduceMotion ? 0 : display.light.x
        let y = reduceMotion ? 0 : display.light.y
        let depth = hypot(x, y)
        let base = Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
        let haze = Gradient(colors: [Color.ink, Color(hex: 0x0a1924), Color(hex: 0x162d42), .clear])
        ctx.fill(base, with: .radialGradient(haze, center: .zero, startRadius: 0, endRadius: r))
        func at(_ radius: Double, _ angle: Double) -> CGPoint {
            CGPoint(x: r * radius * sin(angle), y: -r * radius * cos(angle))
        }
        let folds: [Fold] = (0..<24).map { i in
            let f = Double(i % 3) / 3
            let a = display.radii[i / 3]
            let b = display.radii[(i / 3 + 1) % 8]
            let harmonic = reduceMotion ? MotionDisplay.restingRadius : a + (b - a) * f
            let angle = Double(i) * .pi / 12
            let focus = max(0, x * sin(angle + 0.8) - y * cos(angle + 0.8))
            let sun = 0.45 + 0.55 * sin(angle + 2.22)
            let warm = pow(max(0, -sin(angle + 1.12)), 1.8)
            let violet = 0.42 * max(0, sin(3 * angle + 0.55))
            let tint = Color(
                red: min(1, 0.24 + 0.84 * warm + violet), green: 0.74 + 0.17 * sun, blue: 1 - 0.48 * warm)
            let highlight = pow(0.5 + 0.5 * cos(3 * angle + 0.65), 2)
            // Harmonic strength opens the folds. Fast phase movement only
            // changes the reflected light, never the angle of the blades.
            let reach = 0.76 + 0.145 * harmonic + 0.031 * sin(3 * angle + 0.4)
            return Fold(
                base: at(0.337, angle), middle: at(0.43, angle + 0.56),
                shoulder: at(reach * 1.07, angle + 0.89), tip: at(reach, angle + 0.49),
                tint: tint, light: min(1, 0.34 + 0.6 * highlight + 0.29 * focus))
        }
        for i in folds.indices {
            folds[i].paint(&ctx, toward: folds[(i + 1) % folds.count])
        }
        ctx.blendMode = .plusLighter
        for fold in folds { fold.highlight(&ctx) }
        if depth > 0.001 {
            ctx.opacity = min(1, depth)
            let center = CGPoint(x: 0.61 * r * x / depth, y: 0.61 * r * y / depth)
            let glint = Gradient(colors: [.white.opacity(0.21), Color.moss.opacity(0.075), .clear])
            ctx.fill(base, with: .radialGradient(glint, center: center, startRadius: 0, endRadius: 0.65 * r))
        }
    }

    var body: some View {
        let display = s.lights.motion
        let amount = reduceMotion ? 1.0 : display.reading
        let rate = display.hz > 0 ? String(format: "%.1f", display.hz) : "–"
        ZStack {
            Canvas { ctx, size in
                draw(&ctx, radius: size.width * 0.5, display: display)
            }
            Text(rate).font(.system(size: 16, weight: .medium)).monospacedDigit()
                .foregroundStyle(.white).offset(y: -5).opacity(amount)
            Text("Hz").font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color(hex: 0xa1edff))
                .scaleEffect(1 - 0.26 * amount).offset(y: 9 * amount)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Motion LFO rate")
        .accessibilityValue(display.hz > 0 ? "\(rate) Hz" : "Idle")
        .help("Rock a finger to set the LFO speed. Folds follow harmonics and the light follows oscillator phase.")
    }
}

/// These switches leave the knob free to adjust the setting while bypassed.
struct EffectSwitch: ViewModifier {
    let name, key: String
    @Binding var bypassed: Bool

    func body(content: Content) -> some View {
        content.opacity(bypassed ? 0.48 : 1)
            .overlay(alignment: .topTrailing) {
                Button {
                    bypassed.toggle()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "power").font(.system(size: 10, weight: .bold))
                            .foregroundStyle(bypassed ? Color.sunlight : Color.moss)
                        Text(verbatim: key).font(.system(size: 16, weight: .bold))
                            .offset(y: -3).foregroundStyle(.white)
                    }.frame(width: 29, height: 18)
                        .background(Color.ink.opacity(0.92), in: Capsule())
                        .frame(width: 33, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain).offset(x: 12, y: -9)
                .accessibilityLabel(name + " bypass").accessibilityValue(bypassed ? "On" : "Off")
                .help((bypassed ? "Restore " : "Bypass ") + name + "    " + key)
            }
    }
}

struct MotionPanel: View {
    @Bindable var s: Studio
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Etch("Motion LFO", 13, 2.5)
                KeyMark("E")
            }.accessibilityElement(children: .ignore).accessibilityLabel("Motion LFO, E cycles the destination")
            Spacer(minLength: 4)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(MotionRoute.allCases, id: \.self) { route in
                        Button {
                            s.neural.lfoRoute = route
                        } label: {
                            HStack(spacing: 9) {
                                SignalLamp(on: s.neural.lfoRoute == route).frame(width: 10, height: 10)
                                Text(route.rawValue)
                            }.frame(height: 23).contentShape(Rectangle())
                        }.help("LFO destination    E")
                    }
                }.frame(width: 69)
                Spacer(minLength: 0)
                Rosette(s: s).frame(width: 136, height: 136)
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    Etch("Rate", 10, 1)
                    ForEach(MotionRate.allCases, id: \.self) { rate in
                        Button {
                            s.neural.lfoRate = rate
                        } label: {
                            Text(rate.rawValue).font(.system(size: 13, weight: .semibold)).frame(
                                width: 49, height: 25)
                        }.buttonStyle(HardwareKey(lit: rate == s.neural.lfoRate))
                            .help("Multiply the speed of your hand rhythm")
                    }
                }.frame(width: 69)
            }
            Spacer(minLength: 5)
            HStack(spacing: 0) {
                MetalKnob("Depth", $s.neural.lfoAmount, 0.78, 57)
                MetalKnob("Fade", $s.neural.lfoRelease.normalized(0.08, 1.5), 0.4 / 1.42, 57) {
                    String(format: "%.2f s", 0.08 + 1.42 * $0)
                }
                MetalKnob("Finger vib", $s.neural.vibratoCents.normalized(0, 60, step: 1), 0, 57) {
                    $0 == 0 ? "Off" : String(format: "±%.0f¢", 60 * $0)
                }
                MetalKnob("Tremolo", $s.neural.tremoloAmount, 0.94, 57)
                    .modifier(EffectSwitch(name: "Tremolo", key: ",", bypassed: $s.neural.tremoloBypassed))
            }
        }.padding(.horizontal, 22).padding(.vertical, 19)
    }
}

struct DynamicsPanel: View {
    @State private var highlightTrace = false
    @Bindable var s: Studio
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Etch("Pressure", 12, 1.8)
                Spacer(minLength: 2)
                #if APP_STORE
                Text("Shared Force Touch")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Bank.pressure.light)
                    .help("Each finger controls its own pitch. Force Touch adds pressure to one note in a chord.")
                #else
                HardwareToggle(on: $s.neural.pressureRepeats.enabled)
                    .accessibilityLabel("Pressure repeat")
                    .help("Repeat a note with a quick pressure rebound    Y")
                Button {
                    s.neural.pressureRepeats.enabled.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Text("Repeat").font(.system(size: 13, weight: .semibold))
                        KeyMark("Y", active: s.neural.pressureRepeats.enabled, size: 11)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityHidden(true)
                Selector(
                    name: "Pressure repeat response",
                    value: s.neural.pressureRepeats.enabled ? s.neural.pressureRepeats.feel.rawValue : "Off"
                ) {
                    ChoiceRow("Off", "Keep one attack as pressure changes.", selected: !s.neural.pressureRepeats.enabled) {
                        s.neural.pressureRepeats.enabled = false
                    }
                    ForEach(RepeatFeel.allCases, id: \.self) { feel in
                        let selected = s.neural.pressureRepeats.enabled && s.neural.pressureRepeats.feel == feel
                        ChoiceRow(feel.rawValue, feel.detail, selected: selected) {
                            s.neural.pressureRepeats = PressureRepeats(enabled: true, feel: feel)
                        }
                    }
                }.frame(width: 86, alignment: .leading)
                #endif
            }.frame(height: 26)
            Spacer(minLength: 5)
            HStack(spacing: 16) {
                Button {
                    s.togglePressure()
                } label: {
                    ZStack {
                        PressureTrace(curve: s.pressureCurve)
                        PressurePoints(lights: s.lights)
                    }.padding(.vertical, 10).padding(.horizontal, 4).frame(height: 68)
                        .brightness(highlightTrace ? 0.12 : 0)
                        .contentShape(Rectangle())
                }.onHover { highlightTrace = $0 }
                    .accessibilityLabel("Pressure curve")
                    .help("Expand the pressure curve and calibrate   C")
                VStack(spacing: 9) {
                    Selector(name: "Pressure response", value: s.pressureCurve.name) {
                        ForEach(PressureCurve.presets, id: \.0) { name, preset in
                            ChoiceRow(name, selected: s.pressureCurve == preset, symbol: "chart.line.uptrend.xyaxis")
                            {
                                s.pressureCurve = preset
                                s.calibrationHint = nil
                            }
                        }
                    }
                    Button {
                        s.togglePressure()
                    } label: {
                        HStack(spacing: 6) {
                            Text(s.showingPressure ? "Done" : "Calibrate")
                            KeyMark("C", size: 11)
                        }.font(.system(size: 12, weight: .semibold)).frame(width: 98, height: 26)
                    }.buttonStyle(HardwareKey(lit: s.showingPressure))
                }
            }.padding(.horizontal, 15)
            Spacer(minLength: 6)
            HStack(spacing: 0) {
                MetalKnob(
                    "Light", Binding(get: { s.pressureCurve.softPoint }, set: { s.pressureCurve.setLight($0) }), 0.38,
                    53)
                MetalKnob("Sense", $s.pressureCurve.sensitivity, 0.50, 60, glass: true)
                MetalKnob(
                    "Full", Binding(get: { s.pressureCurve.fullPoint }, set: { s.pressureCurve.setFull($0) }), 0.96,
                    53)
                MetalKnob("Bloom", $s.neural.riseSeconds.normalized(0.4, 2.5), 0.9 / 2.1, 53) {
                    String(format: "%.1f s", 0.4 + 2.1 * $0)
                }
            }
            Spacer(minLength: 4)
            Spacer(minLength: 4)
            HStack(spacing: 2) {
                ClickLights(s: s).frame(width: 86)
                MetalKnob("Body", $s.neural.bodyLevel, 0.68, 49)
                MetalKnob("Air", $s.neural.airLevel, 0.57, 49)
                MetalKnob("Pull", $s.neural.stretchCents.normalized(0, 300, step: 50), 2.0 / 3.0, 49) {
                    $0 == 0 ? "Off" : String(format: "±%.0f¢", $0 * 300)
                }
            }.help("First click adds body. Click deeper for air, then pull sideways to bend the note.")
        }.padding(.horizontal, 20).padding(.vertical, 17)
    }
}

private struct ClickLights: View {
    let s: Studio
    @State private var hovered: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(1...2, id: \.self) { i in
                let tint = i == 1 ? Bank.pressure.light : Bank.layer(2).light
                let name = i == 1 ? "Body" : "Air"
                let strength = s.lights[i == 1 ? .body : .air]
                Button {
                    s.clicks.preview(i)
                } label: {
                    HStack(spacing: 5) {
                        ripple(stage: i, tint: tint, level: strength)
                        Text("\(i)  \(name.uppercased())").font(.system(size: 10, weight: .bold)).tracking(0.55)
                    }.frame(width: 80, height: 23, alignment: .leading)
                        .foregroundStyle(strength > 0.52 || hovered == i ? .white : tint)
                        .shadow(color: tint.opacity(0.66 * strength), radius: 4)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .onHover { hover in hovered = hover ? i : nil }
                    .help(
                        i == 1
                            ? "Preview the amber ripple of the first click"
                            : "Preview the violet ripple of the second click"
                    )
                    .accessibilityLabel("Preview click \(i), \(name)")
            }
        }
    }

    // One or two wakes mark the physical click. Pressing or previewing
    // brightens the droplet and sends its reflection across the surface.
    private func ripple(stage: Int, tint: Color, level: Double) -> some View {
        let lift = reduceMotion ? 0 : level
        return ZStack {
            ForEach(0..<stage, id: \.self) { index in
                let width = 17 + Double(index) * 9 + 5 * lift
                Ellipse()
                    .stroke(
                        LinearGradient(
                            colors: [tint.opacity(0.65), .clear, tint], startPoint: .top, endPoint: .bottom),
                        lineWidth: 1 + level * 0.55
                    )
                    .frame(width: width, height: width * 0.35)
                    .offset(y: 4)
            }
            Circle().fill(
                RadialGradient(
                    colors: [.white, tint, tint.opacity(0.42)],
                    center: UnitPoint(x: 0.3, y: 0.23), startRadius: 0.5, endRadius: 9)
            )
            .frame(width: 9, height: 9)
            .shadow(color: tint.opacity(hovered == stage ? 1 : 0.46 + 0.54 * level), radius: 3 + 3 * lift)
            .offset(y: -2 - 2 * lift)
        }.frame(width: 26, height: 23)
    }
}

struct TimingPanel: View {
    @Bindable var s: Studio
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.4)) { _ in
            let stats = rsRenderStats(s.audio.synth.ptr)
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("Audio timing").font(.headline)
                    Spacer()
                    Text(String(format: "%.1f kHz", s.audio.sampleRate / 1000))
                }
                Picker(
                    "Frames",
                    selection: Binding(
                        get: { s.audio.bufferFrames },
                        set: { size in
                            if !s.audio.requestBuffer(size) {
                                s.notice = "The audio output could not use that buffer size."
                            }
                        })
                ) {
                    ForEach(Array(Set([64, 128, 256, 512, s.audio.bufferFrames])).sorted(), id: \.self) { n in
                        Text(String(n)).tag(n)
                    }
                }.pickerStyle(.segmented)
                Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
                    metric("Gesture to synth · p95", ms(s.player.p95))
                    metric("Wait for render · p95", ms(s.audio.callbackMS))
                    metric(
                        "Render budget used · p95", stats.count == 0 ? "—" : String(format: "%.1f%%", stats.p95 * 100)
                    )
                    metric("Peak protection", ms(s.audio.protectionMS))
                    metric("Output path · estimate", ms(s.audio.outputLatencyMS))
                }
                Text(
                    "The output estimate includes one buffer and peak protection. These readings overlap and exclude touch acquisition and speaker onset. Raise the buffer if audio crackles."
                )
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.frame(width: 312).padding(20)
        }
    }
    func metric(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name)
            Text(value).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
    func ms(_ value: Double?) -> String { value.map { String(format: "%.2f ms", $0) } ?? "—" }
}
