import SwiftUI

struct SoundPanel: View {
    @Bindable var s: Studio
    var body: some View {
        let preset = Scene.library[s.preset]
        VStack(spacing: 0) {
            Etch("Sound", 13, 2.5)
            Spacer(minLength: 3)
            HStack(spacing: 0) {
                MetalKnob("Timbre", $s.scene.tone, preset.tone, 93, glass: true)
                VStack(spacing: 12) {
                    envelope.frame(height: 36).padding(.horizontal, 9).padding(.vertical, 5)
                    HStack(spacing: 0) {
                        MetalKnob("Attack", $s.scene.attack, preset.attack, 46)
                        MetalKnob("Release", $s.scene.release, preset.release, 46)
                        MetalKnob("Vibrato", $s.scene.vibrato, preset.vibrato, 46)
                    }
                }.frame(width: 185)
            }
            Spacer(minLength: 4)
            Groove()
            Spacer(minLength: 6)
            HStack(spacing: 6) {
                Selector(name: "Root note", value: pitchNames[s.keymap.root]) {
                    ForEach(pitchNames.indices, id: \.self) { i in
                        ChoiceRow(pitchNames[i], selected: s.keymap.root == i) { s.keymap.root = i }
                    }
                }
                Selector(name: "Scale", value: s.keymap.scale.rawValue) {
                    ForEach(Scale.allCases, id: \.self) { scale in
                        ChoiceRow(scale.rawValue, selected: s.keymap.scale == scale, steps: scale.steps) {
                            s.keymap.scale = scale
                        }
                    }
                }
                Selector(name: "Pitch mode", value: s.keymap.mode.rawValue) {
                    ForEach(PitchMode.allCases, id: \.self) { mode in
                        ChoiceRow(mode.rawValue, mode.caption, selected: s.keymap.mode == mode) {
                            s.keymap.mode = mode
                        }
                    }
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 9) {
                Etch("Octave", 10, 1.1)
                KeyMark("Z")
                ForEach(-2...2, id: \.self) { oct in
                    Button {
                        s.keymap.octave = oct
                    } label: {
                        Text(oct > 0 ? "+\(oct)" : "\(oct)").frame(width: 31, height: 23)
                    }.buttonStyle(HardwareKey(lit: oct == s.keymap.octave))
                }
                KeyMark("X")
            }
        }.padding(.horizontal, 18).padding(.vertical, 16)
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
                var path = Path()
                path.move(to: CGPoint(x: 0, y: h))
                path.addQuadCurve(to: peak, control: CGPoint(x: peak.x * 0.5, y: 3))
                path.addQuadCurve(to: plateau, control: CGPoint(x: peak.x + 7, y: plateau.y))
                path.addQuadCurve(to: end, control: CGPoint(x: plateau.x + 13, y: h))
                let tint = Bank.sound.light
                ctx.fill(
                    path,
                    with: .linearGradient(
                        Gradient(colors: [tint.opacity(0.27 + 0.4 * intensity), .clear]), startPoint: .zero,
                        endPoint: CGPoint(x: 0, y: h)))
                ctx.stroke(path, with: .color(tint.opacity(0.09 + 0.17 * intensity)), lineWidth: 4.5)
                ctx.stroke(
                    path,
                    with: .linearGradient(
                        Gradient(colors: [.moss, .pearl, tint]),
                        startPoint: .zero, endPoint: end), lineWidth: 1.45)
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
        VStack(spacing: 2) {
            Etch("Effects", 13, 2.5)
            Spacer(minLength: 2)
            HStack(spacing: 0) {
                MetalKnob("Reverb", $s.scene.reverb, preset.reverb, 77, glass: true)
                MetalKnob("Drive", $s.scene.drive, preset.drive, 61)
                MetalKnob("Compress", $s.scene.compression, preset.compression, 61)
            }
            Spacer(minLength: 0)
            Reflections(delay: Double(s.parameters.delaySeconds), mix: Double(s.parameters.delay), feedback: s.scene.feedback)
                .frame(height: 15).padding(.horizontal, 15)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                MetalKnob("Echo", $s.scene.delay, preset.delay, 77, glass: true)
                    .modifier(EffectSwitch(name: "Echo", key: ".", bypassed: $s.echoBypassed))
                MetalKnob("Feedback", $s.scene.feedback, preset.feedback, 61)
                VStack(spacing: 7) {
                    Etch("Delay", 10, 1)
                    Selector(name: "Beat division", value: times[s.scene.delayBeats] ?? "Custom") {
                        ForEach(times.keys.sorted(), id: \.self) { key in
                            ChoiceRow(
                                times[key] ?? "", String(format: "%.0f ms", 60000 * key / Double(s.loop.bpm)),
                                selected: key == s.scene.delayBeats, symbol: "metronome"
                            ) { s.scene.delayBeats = key }
                        }
                    }
                    Text("\(Int(s.parameters.delaySeconds*1000)) ms").monospacedDigit().font(.system(size: 12))
                }.frame(width: 105)
            }
        }.padding(.horizontal, 18).padding(.vertical, 16)
    }
}

struct Mixer: View {
    @Bindable var s: Studio
    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { i in
                VStack(spacing: 10) {
                    Button {
                        s.scene.layers[i].enabled.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            SignalLamp(on: s.scene.layers[i].enabled).frame(width: 9, height: 9)
                            Etch(["A", "B", "C"][i], 13, 1)
                        }.frame(width: 50, height: 22).contentShape(Rectangle())
                    }.help("Toggle \(s.scene.layers[i].name)")
                    VerticalFader(
                        $s.scene.layers[i].gain, reset: Scene.library[s.preset].layers[i].gain,
                        label: "Layer " + ["A", "B", "C"][i]
                    )
                    .accessibilityLabel("Layer " + ["A", "B", "C"][i] + " level")
                }.frame(maxWidth: .infinity).environment(\.bank, .layer(i))
                Groove(vertical: true).padding(.vertical, 9)
            }
            VStack(spacing: 10) {
                HStack(spacing: 5) {
                    Etch("Master", 11, 0.7).fixedSize()
                    KeyMark("↓↑", size: 11)
                }.frame(height: 22)
                HStack(spacing: 0) {
                    VerticalFader($s.volume, reset: 0.74, label: "Master").accessibilityLabel("Master volume")
                    ReactiveLight(source: .signal(.master), meter: true) { level in
                        Canvas { ctx, size in
                            let step = size.height / 22
                            for i in 0..<22 {
                                let rect = CGRect(
                                    x: 0, y: size.height - step * CGFloat(i + 1), width: size.width,
                                    height: step * 0.65)
                                let on = Double(i) / 22 < level
                                ctx.fill(
                                    Path(roundedRect: rect, cornerRadius: 1.5),
                                    with: .color(
                                        on ? (i > 19 ? .orange : i > 14 ? .moss : .cyan) : Color.white.opacity(0.12)))
                            }
                        }.frame(width: 7).padding(.vertical, 10)
                    }
                }
            }.frame(minWidth: 87, maxWidth: .infinity)
        }.padding(.horizontal, 18).padding(.top, 17).padding(.bottom, 20)
    }
}

/// A four-second diagram. Tap spacing comes from the tempo-synced delay,
/// repeat height from the mix and feedback, and brightness from the return.
private struct Reflections: View {
    let delay, mix, feedback: Double

    var body: some View {
        ReactiveLight(source: .signal(.echo)) { level in
            Canvas { context, size in
                let center = 0.5 * size.height
                let width = size.width - 8
                let pitch = max(5, width * delay / 4)
                var line = Path()
                line.move(to: CGPoint(x: 4, y: center))
                line.addLine(to: CGPoint(x: width + 4, y: center))
                context.stroke(line, with: .color(.pearl.opacity(0.12)), lineWidth: 0.75)
                for i in 0...Int(width / pitch) {
                    let x = 4 + pitch * Double(i)
                    let amount = i == 0 ? 1 : mix * pow(feedback, Double(i - 1))
                    guard amount > 0.0005 else { break }
                    let strength = sqrt(amount)
                    let r = center * strength
                    let tint = i == 0 ? Color.pearl : Color.moss
                    let glow = Gradient(colors: [tint.opacity(strength * (0.4 + level * 0.6)), .clear])
                    let point = CGPoint(x: x, y: center)
                    let flare = CGRect(x: x - 8, y: center - 8, width: 16, height: 16)
                    context.fill(
                        Path(ellipseIn: flare),
                        with: .radialGradient(
                            glow,
                            center: point, startRadius: 0, endRadius: 8))
                    let tap = CGRect(x: x - 1, y: center - r, width: 2, height: 2 * r)
                    context.fill(Path(roundedRect: tap, cornerRadius: 1), with: .color(tint))
                }
            }
        }
        .contentShape(Rectangle())
        .help("Echoes over four seconds. Delay controls their spacing and Feedback controls their decay.")
    }
}
