import Resonator
import SwiftUI

/// Each sector follows one harmonic of the loudest touch. The highlight
/// follows both signed outputs of the hand oscillator, including its tail.
private struct Rosette: View {
    let s: Studio
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Build the static phase offsets once. Per frame only the eight live
    // harmonics and the LFO highlight displace the ribbon.
    private static let samples = 144
    private static let filaments: [[Double]] = (0...36).map { i in
        let f = Double(i) / 18 - 1
        return (0..<samples).map { j in
            let a = 2 * .pi * Double(j) / Double(samples)
            let fold = 0.126 * sin(6 * a + 2.42 * f) + 0.084 * cos(3 * a - 2.5 * f)
            return fold + 0.135 * f + 0.045 * sin(9 * a + 1.36 * f)
        }
    }

    private func draw(_ ctx: inout GraphicsContext, radius r: Double, display: MotionDisplay) {
        ctx.translateBy(x: r, y: r)
        let x = reduceMotion ? 0 : display.light.x
        let y = reduceMotion ? 0 : display.light.y
        let depth = hypot(x, y)
        let disk = Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
        let haze = Gradient(colors: [.clear, Color.skyBlue.opacity(0.08), .clear])
        ctx.fill(disk, with: .radialGradient(haze, center: .zero, startRadius: 0.24 * r, endRadius: r))

        // Sample the same eight harmonics for all the strands, then sweep
        // the phase across them. No separate animation clock or phase jumps.
        let samples = Self.samples
        let contour = (0..<samples).map { index -> SIMD3<Double> in
            let t = Double(index) * 8 / Double(samples)
            let a = Int(t)
            let b = (a + 1) % 8
            let f = (1 - cos(.pi * (t - Double(a)))) / 2
            let energy = display.radii[a] + (display.radii[b] - display.radii[a]) * f
            let angle = t * .pi / 4
            let u = sin(angle), v = -cos(angle)
            let shape = reduceMotion ? 0 : (energy - MotionDisplay.restingRadius) * 0.113
            let wave = (u * x + v * y) * 0.052
            return SIMD3(u, v, 0.645 + shape + wave)
        }
        let colors = Gradient(colors: [.moss, .moss, .skyBlue, .iris, .apricot])
        let silk = GraphicsContext.Shading.linearGradient(
            colors, startPoint: CGPoint(x: -r * 0.8, y: -r * 0.18), endPoint: CGPoint(x: r * 0.75, y: r * 0.24))
        ctx.blendMode = .plusLighter
        var thread = [CGPoint](repeating: .zero, count: samples)
        for (i, offsets) in Self.filaments.enumerated() {
            for j in contour.indices {
                let point = contour[j]
                let radius = r * max(0.30, point.z + offsets[j])
                thread[j] = CGPoint(x: radius * point.x, y: radius * point.y)
            }
            var path = Path()
            path.addLines(thread)
            path.closeSubpath()
            ctx.opacity = (i == 0 || i == Self.filaments.count - 1 ? 0.58 : 0.25) + 0.045 * depth
            ctx.stroke(path, with: silk, lineWidth: 0.69)
        }
        if depth > 0.001 {
            ctx.opacity = min(1, depth)
            let spot = CGPoint(x: 0.66 * r * x / depth, y: 0.66 * r * y / depth)
            let glint = Gradient(colors: [.white.opacity(0.35), Color.moss.opacity(0.12), .clear])
            ctx.fill(disk, with: .radialGradient(glint, center: spot, startRadius: 0, endRadius: 0.45 * r))
        }
    }

    var body: some View {
        let display = s.lights.motion
        let source = s.neural.lfoSource
        let idleRate = source == .hold ? s.heldMotionHz : source == .sync
            ? Double(s.performanceTempo) / 60 * s.neural.lfoRate.factor : nil
        let hz = display.hz > 0 ? display.hz : (idleRate ?? 0)
        let amount = reduceMotion || idleRate != nil ? 1.0 : display.reading
        let rate = hz > 0 ? String(format: "%.1f", hz) : "–"
        ZStack {
            Canvas { ctx, size in
                draw(&ctx, radius: size.width * 0.5, display: display)
            }
            Text(rate).font(.system(size: 16, weight: .medium)).monospacedDigit()
                .foregroundStyle(.white).offset(y: -5).opacity(amount)
            Text(hz == 0 && source == .hold ? "Rock" : "Hz").font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.pearl)
                .scaleEffect(1 - 0.26 * amount).offset(y: 9 * amount)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Motion LFO rate")
        .accessibilityValue(hz > 0 ? "\(rate) Hz" : "Idle")
        .help(source.hint + " Folds follow harmonics and the light follows oscillator phase.")
    }
}

/// The pressure controls, delay picker and bypass buttons share a column
/// so switching profiles or showing a longer repeat name never shifts them.
enum BankControl {
    static let width: CGFloat = 100
    static let height: CGFloat = 29
    static let inset: CGFloat = 8
}

/// Bypassing the effect leaves its knob, including fine control, editable.
struct EffectSwitch: View {
    let name, key: String
    @Binding var bypassed: Bool

    var body: some View {
        Button {
            bypassed.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "power").font(.system(size: 14, weight: .medium))
                    .frame(width: 16).foregroundStyle(bypassed ? Color.muted : Color.moss)
                Text(name).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.muted)
                    .lineLimit(1).minimumScaleFactor(0.92).frame(maxWidth: .infinity, alignment: .leading)
                KeyMark(key, size: 11)
            }
            .padding(.trailing, BankControl.inset)
            .frame(width: BankControl.width, height: BankControl.height).contentShape(Rectangle())
        }
        .accessibilityLabel(name + " bypass").accessibilityValue(bypassed ? "On" : "Off")
        .help((bypassed ? "Restore " : "Bypass ") + name + "    " + key)
    }
}

struct MotionPanel: View {
    @Bindable var s: Studio

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    SectionTitle(.motion)
                    KeyMark("E")
                }.accessibilityElement(children: .ignore).accessibilityLabel("Motion LFO, E cycles the destination")
                Spacer()
                EffectSwitch(name: "Tremolo", key: ",", bypassed: $s.neural.tremoloBypassed)
            }.frame(height: BankControl.height)
            Spacer(minLength: 4)
            HStack(spacing: 3) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(MotionRoute.allCases, id: \.self) { route in
                        let chosen = s.neural.lfoRoute == route
                        Button {
                            s.neural.lfoRoute = route
                        } label: {
                            HStack(spacing: 8) {
                                if chosen {
                                    SignalLamp(on: true).frame(width: 10, height: 10)
                                } else {
                                    Circle().strokeBorder(Color.muted.opacity(0.68), lineWidth: 1)
                                        .frame(width: 7, height: 7).frame(width: 10)
                                }
                                Text(route.rawValue).font(.system(size: 14, weight: .medium))
                            }
                            .foregroundStyle(chosen ? Color.moss : Color.muted)
                            .frame(width: 71, height: 26, alignment: .leading).contentShape(Rectangle())
                        }.help("LFO destination    E").accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
                Spacer(minLength: 0)
                Rosette(s: s).frame(width: 138, height: 138)
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    Etch("Rate", 11, 1).foregroundStyle(Color.muted)
                    ForEach(MotionRate.allCases, id: \.self) { rate in
                        let chosen = rate == s.neural.lfoRate
                        Button {
                            s.neural.lfoRate = rate
                        } label: {
                            Text(rate.rawValue).font(.system(size: 14, weight: .medium))
                                .frame(width: 54, height: 26)
                        }.buttonStyle(HardwareKey(lit: chosen, subtle: true))
                            .accessibilityAddTraits(chosen ? .isSelected : [])
                            .help("Multiply the speed of your hand rhythm")
                    }
                }.frame(width: 71)
            }
            HStack(spacing: 3) {
                ForEach(MotionSource.allCases, id: \.self) { source in
                    let active = source == s.neural.lfoSource
                    Button { s.neural.lfoSource = source } label: {
                        HStack(spacing: 5) {
                            Image(systemName: source == .hand ? "hand.draw" : source == .hold ? "infinity" : "metronome")
                            Text(source.rawValue)
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(active ? Color.moss : Color.muted)
                        .frame(maxWidth: .infinity, minHeight: 26).contentShape(Capsule())
                    }
                    .buttonStyle(HardwareKey(lit: active, subtle: true))
                    .accessibilityLabel("Motion source, " + source.rawValue)
                    .accessibilityAddTraits(active ? .isSelected : [])
                    .help(source.hint + "    V cycles sources outside Discover")
                }
                if !s.discovering { KeyMark("V", size: 11).padding(.leading, 4) }
            }
            Spacer(minLength: 9)
            HStack(spacing: 0) {
                MetalKnob("Depth", $s.neural.lfoAmount, 0.78, 58)
                MetalKnob("Fade", $s.neural.lfoRelease.normalized(0.08, 1.5), 0.4 / 1.42, 58) {
                    String(format: "%.2f s", 0.08 + 1.42 * $0)
                }.opacity(s.neural.lfoSource == .hand ? 1 : 0.52)
                    .help("How long Hand coasts after you stop rocking. Hold and Sync keep running.")
                MetalKnob("Finger vib", $s.neural.vibratoCents.normalized(0, 60, step: 1), 0, 58) {
                    $0 == 0 ? "Off" : String(format: "±%.0f¢", 60 * $0)
                }
                MetalKnob("Tremolo", $s.neural.tremoloAmount, 0.94, 58)
                    .opacity(s.neural.tremoloBypassed ? 0.48 : 1)
            }
        }
    }
}

struct DynamicsPanel: View {
    @State private var highlightTrace = false
    @Bindable var s: Studio
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                SectionTitle(.pressure)
                Spacer(minLength: 4)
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
                        Text("Repeat").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.muted)
                        KeyMark("Y", active: s.neural.pressureRepeats.enabled, size: 11)
                    }.padding(.leading, 5).frame(height: BankControl.height).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityHidden(true)
                Selector(
                    name: "Pressure repeat response",
                    value: s.neural.pressureRepeats.enabled ? s.neural.pressureRepeats.feel.rawValue : "Off",
                    glass: true, width: 80, trailing: true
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
                }
                #endif
            }.frame(height: BankControl.height)
            Spacer(minLength: 5)
            HStack(spacing: 16) {
                Button {
                    s.togglePressure()
                } label: {
                    PressureTrace(plot: PressurePlot(curve: s.effectivePressureCurve), lights: s.lights)
                        .padding(.vertical, 10).padding(.horizontal, 5).frame(height: 82)
                        .brightness(highlightTrace ? 0.12 : 0)
                        .contentShape(Rectangle())
                }.onHover { highlightTrace = $0 }
                    .accessibilityLabel("Pressure curve")
                    .help("Expand the pressure curve and calibrate   C")
                VStack(alignment: .trailing, spacing: 9) {
                    Selector(
                        name: "Pressure response", value: s.pressureFit?.hearingFit == true ? "Fitted" : s.pressureCurve.name,
                        glass: true, width: BankControl.width, trailing: true
                    ) {
                        ForEach(PressureCurve.presets, id: \.0) { name, preset in
                            ChoiceRow(name, selected: s.effectivePressureCurve == preset, curve: preset)
                            {
                                s.pressureCurve = preset
                                s.calibrationHint = nil
                            }
                        }
                    }
                    Button {
                        s.togglePressure()
                    } label: {
                        HStack(spacing: 5) {
                            Text(s.pressureFit != nil ? "Cancel" : (s.showingPressure ? "Done" : "Calibrate"))
                            KeyMark("C", size: 11)
                        }
                        .font(.system(size: 13, weight: .medium))
                        .padding(.trailing, BankControl.inset)
                        .frame(width: BankControl.width, height: BankControl.height, alignment: .trailing)
                    }.buttonStyle(HardwareKey(lit: s.showingPressure))
                }
            }
            Spacer(minLength: 6)
            HStack(spacing: 0) {
                MetalKnob(
                    "Light", Binding(get: { s.effectivePressureCurve.softPoint }, set: { s.pressureCurve.setLight($0) }), 0.38,
                    53)
                MetalKnob(
                    "Sense", Binding(get: { s.effectivePressureCurve.sensitivity }, set: { s.pressureCurve.sensitivity = $0 }),
                    0.50, 53, glass: true)
                MetalKnob(
                    "Full", Binding(get: { s.effectivePressureCurve.fullPoint }, set: { s.pressureCurve.setFull($0) }), 0.96,
                    53)
                MetalKnob("Bloom", $s.neural.riseSeconds.normalized(0.4, 2.5), 0.9 / 2.1, 53) {
                    String(format: "%.1f s", 0.4 + 2.1 * $0)
                }
            }
            Spacer(minLength: 14)
            HStack(spacing: 0) {
                ClickLights(s: s).frame(width: 79, alignment: .leading)
                MetalKnob("Body", $s.neural.bodyLevel, 0.68, 53)
                MetalKnob("Air", $s.neural.airLevel, 0.57, 53)
                MetalKnob("Pull", $s.neural.stretchCents.normalized(0, 300, step: 50), 2.0 / 3.0, 53) {
                    $0 == 0 ? "Off" : String(format: "±%.0f¢", $0 * 300)
                }
            }.help("First click adds cello. Click deeper for a flute harmony, then pull sideways to bend the lead.")
        }
    }
}

private struct ClickLights: View {
    let s: Studio
    @State private var hovered: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(1...2, id: \.self) { i in
                let tint = i == 1 ? Color.apricot : Color.iris
                let name = i == 1 ? "Body" : "Air"
                let strength = s.lights[i == 1 ? .body : .air]
                Button {
                    s.auditionClick(i)
                } label: {
                    HStack(spacing: 5) {
                        ripple(stage: i, tint: tint, level: strength)
                        Text("\(i)  \(name.uppercased())").font(.system(size: 11, weight: .semibold)).tracking(0.8)
                    }.frame(width: 79, height: 23, alignment: .leading)
                        .foregroundStyle(strength > 0.52 || hovered == i ? .white : tint)
                        .shadow(color: tint.opacity(0.66 * strength), radius: 4)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(!s.mayAudition)
                    .onHover { hover in hovered = hover ? i : nil }
                    .help(
                        i == 1
                            ? "Hear a single note grow into a cello duet at the first click"
                            : "Hear both clicks add cello, then flute, to one note"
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
                    .offset(y: 4).opacity(hovered == stage ? 0.75 : lift)
            }
            Circle().fill(
                RadialGradient(
                    colors: [.white, tint, tint.opacity(0.42)],
                    center: UnitPoint(x: 0.3, y: 0.23), startRadius: 0.5, endRadius: 9)
            )
            .frame(width: 9, height: 9)
            .shadow(color: tint.opacity(hovered == stage ? 1 : 0.46 + 0.54 * level), radius: 3 + 3 * lift)
            .offset(y: -2 - 2 * lift)
        }.frame(width: 17, height: 23)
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
