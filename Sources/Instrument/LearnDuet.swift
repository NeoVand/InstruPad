import SwiftUI

/// A private, silent four-note performance. Read the live planner's score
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

    init(map: Keymap, lanes: [Int] = initial, response: FlowResponse = .mirror) {
        self.map = map
        self.lanes = lanes
        settings = FlowSettings(enabled: true, style: .answer, voice: .orbit,
                                fill: 0.85, follow: false, response: response)
        call = lanes.enumerated().map { i, lane in
            Hit(id: i + 1, pitch: Double(map.pitch(lane)), velocity: 0.68, pressure: 0.58,
                slide: 0.48, x: map.center(lane), layers: Scene.silk.layers, source: map, input: .keys)
        }
        var duet = FlowEngine()
        let transport = FlowTransport(bpm: Self.bpm, anchor: 0)
        _ = duet.configure(settings, map: map, transport: transport, at: 0)
        let seconds = 60 / Double(Self.bpm)
        for (index, hit) in call.enumerated() {
            _ = duet.listen([hit], at: Double(index) * Self.step * seconds)
        }
        let lift = (Double(call.count - 1) * Self.step + Self.gate) * seconds
        _ = duet.listen([], at: lift)
        reply = duet.meter(at: lift).upcoming
    }
}

struct LearnDuet: View {
    let map: Keymap
    @State private var lanes = DuetLessonPhrase.initial
    @State private var response = FlowResponse.mirror
    @State private var partners = false
    @State private var partner = FlowVoice.orbit

    var body: some View {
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
                    Text("Partners").frame(width: 78, height: 27)
                }.buttonStyle(HardwareKey(lit: partners))
                    .accessibilityAddTraits(partners ? .isSelected : [])
                    .help("Explore the Duet voices")
            }
            if partners {
                voices.frame(height: 63)
            } else {
                let phrase = DuetLessonPhrase(map: map, lanes: lanes, response: response)
                HStack(spacing: 7) {
                    contour(phrase.call.map { Int($0.pitch) }, lead: true)
                    Image(systemName: "arrow.right").foregroundStyle(Color.muted)
                        .accessibilityHidden(true)
                    contour(phrase.reply.map(\.pitch), lead: false)
                }.frame(height: 63)
            }
        }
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
            Text(partner.rawValue + "   ·   " + partner.hint).lineLimit(1).minimumScaleFactor(0.8)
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
                Group {
                    if lead {
                        PhraseKey(lane: $lanes[i], pitch: notes[i], index: i)
                    } else {
                        Text(noteName(notes[i])).monospacedDigit()
                            .foregroundStyle(tint)
                            .frame(width: 37, height: 25)
                            .background(Color(hex: 0x332925), in: Capsule())
                            .accessibilityLabel("Reply note \(i + 1), \(noteName(notes[i]))")
                    }
                }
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
    let pitch: Int
    let index: Int
    @State private var origin: Int?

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
                    move(start - Int((drag.translation.height / 10).rounded()))
                }
                .onEnded { drag in
                    if abs(drag.translation.height) < 3, lane == origin {
                        lane = (lane + 1) % Keymap.keys.count
                    }
                    origin = nil
                })
            .help("\(noteName(pitch))   ·   Drag up or down to change the key")
            .accessibilityLabel("Your note \(index + 1)")
            .accessibilityValue("\(Keymap.keys[lane]), \(noteName(pitch))")
            .accessibilityAdjustableAction { move(lane + ($0 == .increment ? 1 : -1)) }
    }

    private func move(_ value: Int) {
        lane = max(0, min(Keymap.keys.count - 1, value))
    }
}
