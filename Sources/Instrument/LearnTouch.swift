import SwiftUI

/// Drag to choose a starting string, then follow one continuous contact.
struct LearnTouch: View {
    let s: Studio
    @State private var position = 0.5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let map = s.keymap
        let touch = s.lessonAudio.contact
        let pitch = touch?.pitch ?? Double(map.pitch(map.index(position)))
        // A crossing can stay on a string just beyond the midpoint. Draw the
        // glow on the sounding string and keep the pointer on the finger.
        let lane = (0..<map.count).min {
            abs(Double(map.pitch($0)) - pitch) < abs(Double(map.pitch($1)) - pitch)
        } ?? map.index(position)
        let x = reduceMotion ? map.center(lane) : (touch?.x ?? position)
        let stage = touch?.stage ?? 0
        let tint: Color = stage == 2 ? .iris : stage == 1 ? .apricot : .moss
        let weight = touch?.pressure ?? 0.46
        let playing = s.lessonAudio.playing
        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text(pitchNames[map.root] + " " + map.scale.rawValue).foregroundStyle(Color.moss)
                Spacer(minLength: 2)
                if let touch {
                    Text(stage == 2 ? "2  Air" : stage == 1 ? "1  Body" : "Touch")
                        .fontWeight(.semibold).foregroundStyle(tint)
                    Text("\(Int((touch.pressure * 100).rounded()))%")
                        .frame(width: 40, alignment: .trailing).monospacedDigit()
                } else {
                    Text("Drag to pick a note").foregroundStyle(Color.muted)
                }
                Button {
                    if playing { s.lessonAudio.stop() }
                    else { s.listenToLesson(TouchPractice.score(map, lane: map.index(position))) }
                } label: {
                    Label(playing ? "Stop" : s.mayPlayLesson ? "Listen" : s.loop.playing ? "Loop on" : "Armed",
                          systemImage: playing ? "stop.fill" : "play.fill")
                        .font(.system(size: 12, weight: .semibold)).frame(width: 76, height: 27)
                }.buttonStyle(HardwareKey(lit: playing))
                    .disabled(!playing && !s.mayPlayLesson)
                    .help(s.mayPlayLesson ? "Hear a slide and two clicks on Silk"
                          : "Stop the loop and disarm recording to hear this example")
            }.lineLimit(1).minimumScaleFactor(0.88)
            GeometryReader { g in
                ZStack {
                    HStack(spacing: 2) {
                        ForEach(0..<map.count, id: \.self) { i in
                            VStack {
                                Spacer()
                                Text(map.noteName(map.pitch(i)))
                                    .fontWeight(.semibold).foregroundStyle(i == lane ? tint : Color.pearl)
                            }.padding(.bottom, 5).frame(maxWidth: .infinity)
                                .background(tint.opacity(i == lane ? 0.21 : 0.045), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    Canvas { ctx, size in
                        let height = reduceMotion ? 16 : 9 + 18 * weight
                        for i in 0...15 {
                            var line = Path()
                            for j in 0...125 {
                                let u = Double(j) / 125, d = u - x
                                let wave = sin(11 * u + Double(i) * 0.16) * 4
                                let peak = exp(-100 * d * d) * (height - Double(i) * 0.8)
                                let p = CGPoint(x: size.width * u, y: 31 + wave - peak)
                                if j == 0 { line.move(to: p) } else { line.addLine(to: p) }
                            }
                            ctx.stroke(line, with: .color((i < 9 ? tint : Color.iris).opacity(0.46)), lineWidth: 0.7)
                        }
                        let r = reduceMotion ? 5 : 3 + weight * 4
                        let center = CGPoint(x: min(size.width - r, max(r, size.width * x)),
                                             y: max(r, 31 + sin(11 * x) * 4 - height))
                        let point = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
                        ctx.addFilter(.shadow(color: tint, radius: 6))
                        ctx.fill(point, with: .color(tint))
                    }
                }
                .contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged {
                    s.lessonAudio.stop()
                    position = unit($0.location.x / max(1, g.size.width))
                })
            }
            .frame(height: 65).accessibilityElement(children: .ignore)
            .accessibilityLabel("Starting pitch").accessibilityValue(map.noteName(map.pitch(map.index(position))))
            .accessibilityAdjustableAction {
                s.lessonAudio.stop()
                position = unit(position + ($0 == .increment ? 1 : -1) / Double(map.count))
            }
        }
        .onChange(of: s.keymap) { s.lessonAudio.stop() }
        .onDisappear { s.lessonAudio.stop() }
    }
}
