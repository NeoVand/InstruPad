import SwiftUI

struct SoundPanel: View {
    @Bindable var s: Studio
    var body: some View {
        let preset = Scene.library[s.preset]
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                SectionTitle(.sound)
                Spacer()
                Button {
                    s.splitOctaves.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "rectangle.split.1x2").font(.system(size: 14, weight: .medium))
                        Text("Octave split").font(.system(size: 13, weight: .semibold))
                        KeyMark("\\", size: 11)
                    }
                    .foregroundStyle(s.splitOctaves ? Color.moss : Color.pearl)
                    .padding(.leading, 11).padding(.trailing, BankControl.inset)
                    .frame(height: BankControl.height).contentShape(Rectangle())
                }.buttonStyle(HardwareKey(lit: s.splitOctaves))
                    .accessibilityLabel("Octave split").accessibilityValue(s.splitOctaves ? "On" : "Off")
                    .help("Play one octave higher on the upper half of the trackpad.    Backslash")
            }.frame(height: BankControl.height)
            Spacer(minLength: 7)
            HStack(spacing: 0) {
                MetalKnob("Timbre", $s.scene.tone, preset.tone, 102, glass: true).frame(width: 106)
                VStack(spacing: 12) {
                    envelope.frame(height: 44).padding(.leading, 14).padding(.trailing, 7)
                    HStack(spacing: 0) {
                        MetalKnob("Attack", $s.scene.attack, preset.attack, 50)
                        MetalKnob("Release", $s.scene.release, preset.release, 50)
                        MetalKnob("Vibrato", $s.scene.vibrato, preset.vibrato, 50)
                    }
                }
            }
            Spacer(minLength: 10)
            HStack(spacing: 0) {
                Selector(name: "Root note", value: pitchNames[s.keymap.root], width: 56) {
                    ForEach(pitchNames.indices, id: \.self) { i in
                        ChoiceRow(pitchNames[i], selected: s.keymap.root == i) { s.keymap.root = i }
                    }
                }
                Spacer(minLength: 8)
                Selector(name: "Scale", value: s.keymap.scale.rawValue, width: 154) {
                    ForEach(Scale.allCases, id: \.self) { scale in
                        ChoiceRow(scale.rawValue, selected: s.keymap.scale == scale, steps: scale.steps) {
                            s.keymap.scale = scale
                        }
                    }
                }
                Spacer(minLength: 8)
                Selector(name: "Pitch mode", value: s.keymap.mode.rawValue, width: 88) {
                    ForEach(PitchMode.allCases, id: \.self) { mode in
                        ChoiceRow(mode.rawValue, mode.caption, selected: s.keymap.mode == mode) {
                            s.keymap.mode = mode
                        }
                    }
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 8) {
                Etch("Octave", 11, 1.1).foregroundStyle(Color.muted)
                Spacer()
                KeyMark("Z")
                OctaveControl(name: "Keyboard and trackpad", octave: $s.keymap.octave, tint: .moss)
                KeyMark("X")
            }
        }
    }

    private var envelope: some View {
        let attack = s.scene.attack
        let release = s.scene.release
        return ReactiveLight(source: .signal(.voices)) { intensity in
            Canvas { ctx, size in
                let w = size.width
                let h = size.height
                let peak = CGPoint(x: (0.06 + attack * 0.34) * w, y: 2)
                let plateau = CGPoint(x: w * (0.89 - release * 0.36), y: h * 0.36)
                let end = CGPoint(x: w, y: h)
                // Thin contours track the same attack and release times at
                // successively lower amplitudes, like the pressure trace.
                let tint = Color.apricot
                for i in 0...13 {
                    let gain = 1 - Double(i) / 14
                    func level(_ y: Double) -> Double { h - (h - y) * gain }
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: h))
                    path.addQuadCurve(
                        to: CGPoint(x: peak.x, y: level(peak.y)), control: CGPoint(x: peak.x * 0.52, y: level(3)))
                    path.addQuadCurve(
                        to: CGPoint(x: plateau.x, y: level(plateau.y)),
                        control: CGPoint(x: peak.x + 12, y: level(plateau.y)))
                    path.addQuadCurve(to: end, control: CGPoint(x: plateau.x + 13, y: h))
                    if i == 0 {
                        ctx.fill(
                            path,
                            with: .linearGradient(
                                Gradient(colors: [tint.opacity(0.20 + 0.25 * intensity), .clear]), startPoint: .zero,
                                endPoint: CGPoint(x: 0, y: h)))
                    }
                    let strength = i == 0 ? 1.0 : gain * (0.38 + intensity * 0.28)
                    ctx.stroke(path, with: .color(tint.opacity(strength)), lineWidth: i == 0 ? 1.65 : 0.75)
                }
                for p in [peak, plateau] {
                    let glow = CGRect(x: p.x - 10, y: p.y - 10, width: 20, height: 20)
                    let light = Gradient(colors: [.white, .sunlight, .sunlight.opacity(0.19), .clear])
                    ctx.fill(
                        Path(ellipseIn: glow), with: .radialGradient(light, center: p, startRadius: 0, endRadius: 10))
                    ctx.fill(Path(ellipseIn: glow.insetBy(dx: 8, dy: 8)), with: .color(.white))
                }
            }
        }
        .contentShape(Rectangle())
        .help("Attack and release shape the start and end of each note")
    }
}

struct EffectsPanel: View {
    @Bindable var s: Studio
    private let times: [Double: String] = [
        0.25: "1/16", 0.5: "1/8", 0.75: "1/8 dotted", 1: "1/4", 1.5: "1/4 dotted", 2: "1/2",
    ]
    var body: some View {
        let preset = Scene.library[s.preset]
        VStack(spacing: 0) {
            HStack {
                SectionTitle(.effects)
                Spacer()
                EffectSwitch(name: "Echo", key: ".", bypassed: $s.echoBypassed)
            }.frame(height: BankControl.height)
            Spacer(minLength: 6)
            HStack(spacing: 0) {
                MetalKnob("Reverb", $s.scene.reverb, preset.reverb, 75, glass: true)
                MetalKnob("Drive", $s.scene.drive, preset.drive, 75)
                MetalKnob("Compress", $s.scene.compression, preset.compression, 75)
            }
            Spacer(minLength: 0)
            Reflections(delay: Double(s.parameters.delaySeconds), mix: Double(s.parameters.delay), feedback: s.scene.feedback)
                .frame(height: 21)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                MetalKnob("Echo", $s.scene.delay, preset.delay, 75, glass: true)
                    .opacity(s.echoBypassed ? 0.48 : 1)
                MetalKnob("Feedback", $s.scene.feedback, preset.feedback, 75)
                VStack(alignment: .trailing, spacing: 7) {
                    Etch("Delay", 11, 1).foregroundStyle(Color.muted).padding(.trailing, BankControl.inset)
                    Selector(
                        name: "Beat division", value: times[s.scene.delayBeats] ?? "Custom", glass: true,
                        width: BankControl.width, trailing: true
                    ) {
                        ForEach(times.keys.sorted(), id: \.self) { key in
                            ChoiceRow(
                                times[key] ?? "", String(format: "%.0f ms", 1000 * Scene.delaySeconds(beats: key, bpm: s.liveBPM)),
                                selected: key == s.scene.delayBeats
                            ) { s.scene.delayBeats = key }
                        }
                    }
                    Text("\(Int((s.parameters.delaySeconds * 1000).rounded())) ms").monospacedDigit()
                        .font(.system(size: 13)).foregroundStyle(Color.muted).padding(.trailing, BankControl.inset)
                }.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}

struct Mixer: View {
    @Bindable var s: Studio
    @State private var previousChords = Scene.chordTrim
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                SectionTitle(.mixer)
                Spacer()
                KeyMark("↓↑").padding(.trailing, BankControl.inset)
                    .help("Adjust master volume with the arrow keys")
            }.frame(height: BankControl.height)
            Spacer(minLength: 9)
            channels.frame(maxHeight: 210)
        }
    }

    private var channels: some View {
        HStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { i in
                VStack(spacing: 10) {
                    Button {
                        s.scene.layers[i].enabled.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            SignalLamp(on: s.scene.layers[i].enabled).frame(width: 9, height: 9)
                            Etch(["A", "B", "C"][i], 13, 1)
                        }
                        .foregroundStyle(s.scene.layers[i].enabled ? Bank.layer(i).light : Color.muted)
                        .frame(width: 50, height: 22).contentShape(Rectangle())
                    }.help("Toggle \(s.scene.layers[i].name)")
                    VerticalFader(
                        $s.scene.layers[i].gain, reset: Scene.library[s.preset].layers[i].gain,
                        label: "Layer " + ["A", "B", "C"][i]
                    )
                    .accessibilityLabel("Layer " + ["A", "B", "C"][i] + " level")
                }.frame(maxWidth: .infinity).environment(\.bank, .layer(i))
            }
            VStack(spacing: 10) {
                Button {
                    if s.chordMix > 0 {
                        previousChords = s.chordMix
                        s.chordMix = 0
                    } else { s.chordMix = previousChords }
                } label: {
                    Etch("Chords", 11, 0.5).fixedSize()
                        .foregroundStyle(s.chordMix > 0 ? Color.pearl : Color.muted.opacity(0.65))
                        .strikethrough(s.chordMix == 0)
                        .frame(width: 58, height: 22).contentShape(Rectangle())
                }.help("Mute or restore chords. Keys 1–7 still guide the harmony.")
                    .accessibilityLabel(s.chordMix > 0 ? "Mute chords" : "Unmute chords")
                VerticalFader($s.chordMix, reset: Scene.chordTrim, label: "Chords")
                    .accessibilityLabel("Chord volume").help("Keys 1–7 and recorded chords    ⌥↓  ⌥↑")
            }.frame(minWidth: 61, maxWidth: .infinity)
            VStack(spacing: 10) {
                Etch("Master", 11, 0.5).fixedSize().frame(height: 22).padding(.trailing, 14)
                HStack(spacing: 0) {
                    VerticalFader($s.volume, reset: 0.74, label: "Master").accessibilityLabel("Master volume")
                    ReactiveLight(source: .signal(.master), meter: true) { level in
                        Canvas { ctx, size in
                            let count = 26
                            let step = size.height / Double(count)
                            for i in 0..<count {
                                let active = Double(i) / Double(count) < level
                                let shade: Color = i >= 23 ? .apricot : i >= 18 ? .skyBlue : .moss
                                let rect = CGRect(
                                    x: 0, y: size.height - step * Double(i + 1), width: size.width,
                                    height: step * 0.67)
                                ctx.fill(Path(roundedRect: rect, cornerRadius: 1.5),
                                         with: .color(active ? shade : Color.muted.opacity(0.20)))
                            }
                        }.frame(width: 8).padding(.leading, 6).padding(.vertical, 8)
                    }
                }
            }.frame(minWidth: 75, maxWidth: .infinity)
        }
    }
}

/// A four-second diagram. Tap spacing comes from the tempo-synced delay,
/// dot size from mix and feedback, and brightness from the return.
private struct Reflections: View {
    let delay, mix, feedback: Double

    var body: some View {
        ReactiveLight(source: .signal(.echo)) { level in
            Canvas { context, size in
                let center = 0.5 * size.height
                let width = size.width - 8
                let pitch = max(5, width * delay / 4)
                // The ribbon spreads with the delay level. The tap points
                // below retain the exact time and attenuation of each echo.
                let colors = Gradient(colors: [.moss, .skyBlue])
                let ribbon = GraphicsContext.Shading.linearGradient(
                    colors, startPoint: .zero, endPoint: CGPoint(x: width, y: center))
                for strand in 0...10 {
                    let f = Double(strand) / 5 - 1
                    var path = Path()
                    for i in 0...100 {
                        let t = Double(i) / 100
                        let spread = sin(.pi * t) * (0.6 * sqrt(mix) + 0.4 * level)
                        let bend = sin(8 * .pi * t + f * 1.54) + 0.5 * cos(6 * .pi * t - f)
                        let p = CGPoint(x: t * width + 4, y: center + bend * spread * center * 0.66)
                        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                    context.opacity = strand == 5 ? 0.72 : 0.22
                    context.stroke(path, with: ribbon, lineWidth: strand == 5 ? 1 : 0.65)
                }
                context.opacity = 1
                for i in 0...Int(width / pitch) {
                    let x = 4 + pitch * Double(i)
                    let amount = i == 0 ? 1 : mix * pow(feedback, Double(i - 1))
                    guard amount > 0.0005 else { break }
                    let strength = sqrt(amount)
                    let r = 1.0 + 1.8 * strength
                    let tint = i == 0 ? Color.moss : Color.skyBlue
                    let glow = Gradient(colors: [tint.opacity(strength * (0.4 + level * 0.6)), .clear])
                    let point = CGPoint(x: x, y: center)
                    let flare = CGRect(x: x - 8, y: center - 8, width: 16, height: 16)
                    context.fill(
                        Path(ellipseIn: flare),
                        with: .radialGradient(
                            glow,
                            center: point, startRadius: 0, endRadius: 8))
                    let tap = CGRect(x: x - r, y: center - r, width: 2 * r, height: 2 * r)
                    context.fill(Path(ellipseIn: tap), with: .color(tint.opacity(strength)))
                }
            }
        }
        .contentShape(Rectangle())
        .help("Echoes over four seconds. Delay controls their spacing and Feedback controls their decay.")
    }
}
