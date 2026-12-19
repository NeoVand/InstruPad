import SwiftUI

/// A private four-note performance. Read the live planner's score
/// at lift so the example respects the player's key, mode and register.
struct DuetLessonPhrase {
    static let initial = [5, 6, 7, 8]  // H J K L
    static let bpm = 96
    static let step = 0.5
    static let gate = 0.36

    let map: Keymap
    let lanes: [Int]
    let settings: FlowSettings
    let call: [Hit]
    let reply: [FlowMotif.Note]

    init(map: Keymap, lanes: [Int] = initial, response: FlowResponse = .mirror, voice: FlowVoice = .orbit) {
        self.map = map
        self.lanes = lanes
        let answering = voice.isRhythm || voice == .ambient ? FlowVoice.orbit : voice
        settings = FlowSettings(enabled: true, style: .answer, voice: answering,
                                fill: 0.85, mix: 0.80, follow: false, response: response)
        call = lanes.enumerated().map { i, lane in
            Hit(id: i + 1, pitch: Double(map.pitch(lane)), velocity: 0.68, pressure: 0.58,
                slide: 0.48, x: map.center(lane), layers: Scene.silk.layers, source: map, input: .keys)
        }
        var duet = FlowEngine()
        let transport = FlowTransport(bpm: Self.bpm, anchor: 0)
        _ = duet.configure(settings, map: map, transport: transport, at: 0)
        let seconds = 60 / Double(Self.bpm)
        for (index, hit) in call.enumerated() {
            let start = Double(index) * Self.step
            _ = duet.listen([hit], at: start * seconds)
            _ = duet.listen([], at: (start + Self.gate) * seconds)
        }
        reply = duet.meter(at: Double(call.count) * Self.step * seconds).upcoming
    }
}

struct LearnDuet: View {
    let s: Studio
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lanes = DuetLessonPhrase.initial
    @State private var response = FlowResponse.mirror
    @State private var partners = false
    @State private var partner = FlowVoice.orbit

    private var phrase: DuetLessonPhrase {
        DuetLessonPhrase(map: s.keymap, lanes: lanes, response: response, voice: partner)
    }

    var body: some View {
        let playing = s.lessonAudio.playing
        let title = playing ? "Stop" : s.mayPlayLesson ? "Listen" : s.loop.playing ? "Loop on" : "Armed"
        VStack(spacing: 7) {
            HStack(spacing: 4) {
                if partners {
                    Text("0 partner  ·  9 style").foregroundStyle(Color.muted)
                } else {
                    Label("Drag keys", systemImage: "arrow.up.and.down").foregroundStyle(Color.moss)
                    Button { lanes = DuetLessonPhrase.initial } label: {
                        Image(systemName: "arrow.counterclockwise").frame(width: 27, height: 27)
                    }.buttonStyle(HardwareKey(subtle: true))
                        .disabled(lanes == DuetLessonPhrase.initial)
                        .accessibilityLabel("Reset phrase").help("Reset to H J K L")
                }
                Spacer(minLength: 1)
                ForEach([FlowResponse.mirror, .echo], id: \.self) { shape in
                    Button {
                        partners = false
                        response = shape
                    } label: {
                        Text(shape.rawValue).frame(width: 61, height: 27)
                    }.buttonStyle(HardwareKey(lit: !partners && response == shape))
                        .accessibilityAddTraits(!partners && response == shape ? .isSelected : [])
                        .accessibilityHint(shape.hint).help(shape.hint)
                }
                Button { partners.toggle() } label: {
                    HStack(spacing: 4) {
                        Text(partners ? "Partners" : phrase.settings.voice.rawValue)
                        Image(systemName: partners ? "chevron.up" : "chevron.down").font(.system(size: 9))
                    }.lineLimit(1).minimumScaleFactor(0.80).frame(width: 81, height: 27)
                }.buttonStyle(HardwareKey(lit: partners))
                    .accessibilityAddTraits(partners ? .isSelected : [])
                    .help("Explore the Duet voices")
                Button {
                    if playing { s.lessonAudio.stop() }
                    else { s.listenToLesson(phrase.score(solo: partners ? partner : nil)) }
                } label: {
                    Label(title, systemImage: playing ? "stop.fill" : "play.fill")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .frame(width: 76, height: 27)
                }
                .buttonStyle(HardwareKey(lit: playing)).disabled(!s.mayPlayLesson)
                .help(!s.mayPlayLesson ? "Stop the loop and disarm recording to hear this example" :
                    partners ? "Hear a bar of " + partner.rawValue : "Hear both sides of the phrase")
            }
            if partners {
                voices.frame(height: 63)
            } else {
                let phrase = self.phrase
                HStack(spacing: 7) {
                    contour(phrase.call.map { Int($0.pitch) }, lead: true)
                    Image(systemName: "arrow.right")
                        .foregroundStyle(s.lessonAudio.waitingForReply ? Color.apricot : Color.muted)
                        .accessibilityHidden(true)
                    contour(phrase.reply.map(\.pitch), lead: false)
                }.frame(height: 63)
            }
        }
        .onChange(of: lanes) { s.lessonAudio.stop() }
        .onChange(of: response) { s.lessonAudio.stop() }
        .onChange(of: partners) { s.lessonAudio.stop() }
        .onChange(of: partner) { s.lessonAudio.stop() }
        .onChange(of: s.keymap) { s.lessonAudio.stop() }
        .onDisappear { s.lessonAudio.stop() }
    }

    private var voices: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(FlowVoice.allCases, id: \.self) { voice in
                    Button { partner = voice } label: {
                        Image(systemName: voice.symbol).font(.system(size: 16))
                            .frame(maxWidth: .infinity, minHeight: 30)
                    }.buttonStyle(HardwareKey(lit: partner == voice)).help(voice.rawValue)
                        .accessibilityLabel(voice.rawValue)
                        .accessibilityAddTraits(partner == voice ? .isSelected : [])
                }
            }
            let tip = partner.isRhythm || partner == .ambient ? "Solo only   ·   Orbit plays the melodic reply" : partner.hint
            Text(partner.rawValue + "   ·   " + tip).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    // Center each hand on its own register. An octave change should never
    // flatten one phrase into a straight line at the edge of the display.
    private func contour(_ notes: [Int], lead: Bool) -> some View {
        let low = notes.min() ?? 0, high = notes.max() ?? 0
        let center = Double(low + high) / 2
        let scale = 34 / Double(max(4, high - low))
        let offsets = notes.map { (center - Double($0)) * scale }
        let tint = lead ? Color.moss : .apricot
        return HStack(spacing: 0) {
            ForEach(notes.indices, id: \.self) { i in
                let active = s.lessonAudio.cue == i + (lead ? 0 : lanes.count)
                Group {
                    if lead {
                        PhraseKey(lane: $lanes[i], pitch: s.keymap.noteName(notes[i]), index: i)
                    } else {
                        Text(s.keymap.noteName(notes[i])).monospacedDigit()
                            .foregroundStyle(tint)
                            .frame(width: 37, height: 25)
                            .background(Color(hex: 0x332925), in: Capsule())
                            .accessibilityLabel("Reply note \(i + 1), \(s.keymap.noteName(notes[i]))")
                    }
                }
                .shadow(color: tint.opacity(active ? 0.85 : 0), radius: 6)
                .scaleEffect(active && !reduceMotion ? 1.12 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: active)
                .offset(y: offsets[i])
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxHeight: .infinity)
        .background {
            Canvas { context, size in
                guard let first = offsets.first else { return }
                let span = size.width / Double(notes.count)
                var curve = Path()
                var previous = CGPoint(x: span / 2, y: size.height / 2 + first)
                curve.move(to: previous)
                for i in offsets.indices.dropFirst() {
                    let x = Double(i) * span
                    let point = CGPoint(x: x + span / 2, y: size.height / 2 + offsets[i])
                    curve.addCurve(to: point, control1: CGPoint(x: x, y: previous.y),
                                   control2: CGPoint(x: x, y: point.y))
                    previous = point
                }
                context.stroke(curve, with: .color(tint.opacity(0.16)), lineWidth: 5)
                context.stroke(curve, with: .color(tint.opacity(0.88)), lineWidth: 1.5)
            }
        }
    }
}

private struct PhraseKey: View {
    @Binding var lane: Int
    let pitch: String
    let index: Int
    @State private var origin: Int?
    @State private var dragged = false

    var body: some View {
        Text(Keymap.keys[lane]).fontWeight(.bold)
            .foregroundStyle(Color.coast).frame(width: 28, height: 25)
            .background(Color.moss, in: RoundedRectangle(cornerRadius: 8))
            .shadow(color: Color.moss.opacity(origin == nil ? 0.15 : 0.52), radius: 6)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { drag in
                    let start = origin ?? lane
                    origin = start
                    if abs(drag.translation.height) >= 3 { dragged = true }
                    move(start - Int((drag.translation.height / 10).rounded()))
                }
                .onEnded { drag in
                    if !dragged, abs(drag.translation.height) < 3, lane == origin {
                        lane = (lane + 1) % Keymap.keys.count
                    }
                    origin = nil
                    dragged = false
                })
            .help("\(pitch)   ·   Drag up or down to change the key")
            .accessibilityLabel("Your note \(index + 1)")
            .accessibilityValue("\(Keymap.keys[lane]), \(pitch)")
            .accessibilityAdjustableAction { move(lane + ($0 == .increment ? 1 : -1)) }
    }

    private func move(_ value: Int) {
        lane = max(0, min(Keymap.keys.count - 1, value))
    }
}
