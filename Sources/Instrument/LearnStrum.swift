import SwiftUI

/// Listen in the player's key. All chords, strokes and note offs belong
/// to this example alone, away from the recorder, arp and MIDI ports.
struct StrumPractice: Equatable {
    var chord = 1
    var open = true

    func shape(_ map: Keymap) -> [Int] {
        (1...7).contains(chord) ? map.chord(chord - 1) : []
    }

    func score(_ current: Keymap) -> [BeatEvent] {
        var map = current
        map.mode = .strum
        var hand = HandEngine()
        hand.serial = 122_000_000
        hand.config.map = map
        hand.config.layers = Scene.silk.layers
        var parts = Scene.silk.layers
        for i in parts.indices where !parts[i].route.allows(.chords) { parts[i].enabled = false }
        let pitches = shape(map)
        let keys = pitches.enumerated().map { i, note in
            Hit(id: 122_000_100 + i, pitch: Double(note), velocity: 0.56, pressure: 0.41, slide: 0.48,
                x: 0.5, layers: parts, source: map, input: .chords, chordLevel: sqrt(3 / Double(pitches.count)))
        }
        _ = hand.setKeys(keys)
        var score = keys.map { BeatEvent(beat: 0, kind: .on, hit: $0) }
        // A broad upward brush, a rest, then a faster return. The
        // comparison holds speed, pressure and note order constant.
        for i in 0...180 {
            let time = Double(i) / 60
            let back = time >= 1.75
            let t = unit(back ? (time - 1.75) / 0.61 : time / 1.18)
            let u = back ? 1 - t : t
            let x = map.center(1) + u * (map.center(8) - map.center(1))
            let touch = PadFinger(id: 1, x: x, y: open ? 0.88 : 0.10,
                                  pressure: 0.686 + 0.031 * sin(.pi * t), area: 0.29)
            let raised = time >= 3 || (1.48..<1.75).contains(time)
            for var event in hand.frame(raised ? [] : [touch], at: time) {
                event.beat = time * Double(DuetLessonPhrase.bpm) / 60
                score.append(event)
            }
        }
        score += keys.map { BeatEvent(beat: Double(DuetLessonPhrase.bpm) / 20, kind: .off, hit: $0) }
        return score
    }
}

struct LearnStrum: View {
    let s: Studio
    @State private var study = StrumPractice()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let map = s.keymap
        let chord = Set(study.shape(map).map { $0 % 12 })
        let contact = s.lessonAudio.contact
        let playing = s.lessonAudio.playing
        VStack(spacing: 8) {
            HStack(spacing: 5) {
                ForEach([0, 1, 4, 5], id: \.self) { key in
                    Button { study.chord = key } label: {
                        Text(key == 0 ? "Solo" : "\(key)").frame(width: key == 0 ? 42 : 26, height: 27)
                    }.buttonStyle(HardwareKey(lit: study.chord == key))
                        .accessibilityLabel(key == 0 ? "No chord" : "Chord \(key)")
                        .accessibilityAddTraits(study.chord == key ? .isSelected : [])
                }
                Spacer(minLength: 3)
                ForEach([false, true], id: \.self) { open in
                    Button { study.open = open } label: {
                        Text(open ? "Open" : "Damped").frame(width: open ? 51 : 66, height: 27)
                    }.buttonStyle(HardwareKey(lit: study.open == open))
                        .accessibilityAddTraits(study.open == open ? .isSelected : [])
                }
                Spacer(minLength: 3)
                Button {
                    if playing { s.lessonAudio.stop() }
                    else { s.listenToLesson(study.score(map)) }
                } label: {
                    Label(playing ? "Stop" : s.mayPlayLesson ? "Listen" : s.loop.playing ? "Loop on" : "Armed",
                          systemImage: playing ? "stop.fill" : "play.fill")
                        .frame(width: 78, height: 27)
                }.buttonStyle(HardwareKey(lit: playing)).disabled(!playing && !s.mayPlayLesson)
            }.font(.system(size: 12, weight: .semibold, design: .rounded)).lineLimit(1)
            ZStack {
                HStack(spacing: 2) {
                    ForEach(0..<map.count, id: \.self) { i in
                        let pitch = map.pitch(i)
                        let full = chord.isEmpty || chord.contains(pitch % 12)
                        let on = contact?.pitch == Double(pitch)
                        let tint: Color = on ? .apricot : full ? .moss : .muted
                        VStack(spacing: 2) {
                            Capsule().fill(LinearGradient(colors: [tint.opacity(0.12), tint, tint.opacity(0.15)],
                                                           startPoint: .top, endPoint: .bottom))
                                .frame(width: on ? 2.8 : full ? 1.4 : 0.8, height: 35)
                            Text(map.noteName(pitch)).fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity).foregroundStyle(tint)
                        .background(tint.opacity(on ? 0.18 : full ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 7))
                        .accessibilityLabel(map.noteName(pitch) + (full ? ", ringing" : ", passing"))
                    }
                }
                Canvas { ctx, size in
                    let y: CGFloat = study.open ? 7 : 29
                    let x = (contact?.x ?? map.center(1)) * size.width
                    let start = CGPoint(x: map.center(1) * size.width, y: y)
                    let end = CGPoint(x: map.center(8) * size.width, y: y)
                    var path = Path()
                    path.move(to: start)
                    path.addLine(to: end)
                    ctx.stroke(path, with: .color(.apricot.opacity(0.55)),
                               style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                    if !reduceMotion || contact == nil {
                        let r: CGFloat = contact == nil ? 3.6 : 5
                        ctx.addFilter(.shadow(color: .apricot, radius: 4))
                        ctx.fill(Path(ellipseIn: CGRect(x: x-r, y: y-r, width: 2*r, height: 2*r)),
                                 with: .color(.apricot))
                    }
                }.accessibilityHidden(true)
            }.frame(height: 54)
        }
        .onChange(of: study) {
            if s.lessonAudio.playing { s.listenToLesson(study.score(map)) }
        }
        .onChange(of: s.keymap) { s.lessonAudio.stop() }
        .onDisappear { s.lessonAudio.stop() }
    }
}
