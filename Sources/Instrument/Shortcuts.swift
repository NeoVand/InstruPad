import SwiftUI

/// Physical US positions, shared by the note and chord rows and AppKit.
enum PlayingKeys {
    static let notes: [UInt16] = [0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39]
    static let chords: [UInt16] = [18, 19, 20, 21, 23, 22, 26]
}

/// A small top-lit key legend. Avoids a separate outlined button for every hint.
struct KeyMark: View {
    let key: String
    var active: Bool
    var size: CGFloat
    init(_ key: String, active: Bool = false, size: CGFloat = 12) {
        self.key = key
        self.active = active
        self.size = size
    }
    var body: some View {
        Text(verbatim: key)
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .foregroundStyle(active ? Color.ink : Color(hex: 0xc8dfec))
            .lineLimit(1).fixedSize()
            .padding(.horizontal, size * 0.38)
            .frame(minWidth: size * 1.55, minHeight: size * 1.52)
            .background {
                // Paint the bevel in a single pass. Blurring two shadows
                // per key forced extra work on every instrument-light frame.
                RoundedRectangle(cornerRadius: size * 0.37, style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: active ? Color.white : Color(hex: 0x60717c), location: 0),
                                .init(color: active ? Color.white : Color(hex: 0x344752), location: 0.07),
                                .init(color: active ? Color.moss : Color(hex: 0x1a2b36), location: 0.91),
                                .init(color: active ? Color(hex: 0x30b6aa) : Color(hex: 0x09131c), location: 1),
                            ], startPoint: .top, endPoint: .bottom))
            }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

/// A reference that can stay open in Perform. It replaces only the two
/// center banks and never moves the tracks, the audio clock or the glass.
struct ShortcutMap: View {
    let s: Studio
    private var scale: Keymap { s.keymap }
    #if APP_STORE
    private static let repeatKey: [(String, String)] = []
    private static let restartKey: [(String, String)] = []
    #else
    private static let repeatKey = [("Y", "Pressure repeat")]
    private static let restartKey = [("⌘R", "Restart")]
    #endif

    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 10) {
                Image(systemName: "keyboard").font(.system(size: 18)).foregroundStyle(Color.moss)
                Text("Mac keyboard").font(.system(size: 18, weight: .semibold))
                Text(pitchNames[scale.root] + " " + scale.scale.rawValue)
                    .font(.system(size: 14)).foregroundStyle(Color.moss)
                Spacer()
                Button {
                    s.showGuide()
                } label: {
                    HStack {
                        Text("Playing guide")
                        KeyMark("?")
                    }.frame(height: 26).contentShape(Rectangle())
                }.help("Playing guide    ?  or  ⌘/")
                Button {
                    s.showingKeys = false
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 18)).frame(width: 30, height: 26)
                }.accessibilityLabel("Close keyboard map").help("Close keyboard map    /")
            }.lineLimit(1)
            HStack(spacing: 6) {
                ForEach(PlayingKeys.chords.indices, id: \.self) { i in
                    let pitches = scale.chord(i).map { pitchNames[$0 % 12] }.joined(separator: " ")
                    playingKey(PlayingKeys.chords[i], key: String(i + 1), detail: pitches, chord: true)
                }
            }
            HStack(spacing: 6) {
                ForEach(PlayingKeys.notes.indices, id: \.self) { i in
                    playingKey(
                        PlayingKeys.notes[i], key: Keymap.keys[i], detail: noteName(scale.pitch(i)), chord: false)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                column(
                    "Sound",
                    [
                        ("← →", s.discovering ? "Back / next idea" : "Previous / next"),
                        ("U", "Load Undertow"), ("N", "Neural on / off"), ("T", "Cycle profile"),
                        ("E", "LFO destination"), ("Z X", "Octave down / up"), ("↓ ↑", "Volume down / up"),
                        ("O", "Layer mode"), (",  .", "Tremolo / echo"),
                    ])
                column(
                    "Touch",
                    [
                        ("Space", "Sustain"), ("B", "Hold pitch"), ("Shift", "Bend / accent"),
                        ("C", "Pressure curve"), ("Q W", "Set light / full"), ("[ ]", "Sensitivity − / +"),
                        ("0", "Reset in curve"),
                    ] + Self.repeatKey + [("⇧ drag", "Fine control")])
                column(
                    "Loop & Discover",
                    [
                        ("R", "Record / overdub"), ("P", "Play / stop"), ("M", "Metronome"),
                        ("⌘Z", "Undo last take"), ("⌘E", "Export WAV"),
                        ("I", s.discovering ? "Close Discover" : "Open Discover"),
                        ("V", "Listen in Discover"), ("− =", "Dislike / like"),
                    ])
                column(
                    "App",
                    [
                        ("Return", "Perform / controls"), ("/", "Keyboard map"), ("?  ⌘/", "Playing guide"),
                        ("⌃⌘F", "Full screen"), ("⌘H", "Hide"), ("⌘W", "Close"),
                    ] + Self.restartKey + [("⌘Q", "Quit"), ("Esc", "Silence all")])
            }.padding(.top, 5)
        }.padding(.horizontal, 13).padding(.vertical, 6)
            .background(Spill()).consoleBank(.neural)
    }

    private func column(_ title: String, _ rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Etch(title, 11, 1.35).foregroundStyle(Color(hex: 0x90b4c6)).frame(height: 23)
            ForEach(rows.indices, id: \.self) { i in
                let row = rows[i]
                HStack(spacing: 7) {
                    Text(verbatim: row.0).font(.system(size: 13, weight: .semibold, design: .rounded))
                        .frame(width: 45, alignment: .leading).foregroundStyle(Color.moss)
                    Text(row.1).font(.system(size: 13, weight: .medium))
                }.frame(maxHeight: .infinity).lineLimit(1).minimumScaleFactor(0.85)
                    .accessibilityElement(children: .combine)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func playingKey(_ code: UInt16, key: String, detail: String, chord: Bool) -> some View {
        let tint: Color = chord ? .sunlight : .moss
        let lit = s.playingKeys.contains(code) || s.playingKeys.contains(code + 256)
        return HStack(spacing: chord ? 8 : 6) {
            Text(verbatim: key).font(.system(size: 15, weight: .bold)).foregroundStyle(lit ? Color.ink : tint)
            Text(verbatim: detail).font(.system(size: chord ? 12 : 13, weight: .medium))
                .foregroundStyle(lit ? Color.ink : Color.pearl).lineLimit(1).minimumScaleFactor(0.72)
        }.frame(maxWidth: .infinity).frame(height: 34)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: lit ? [.white, tint] : [Color(hex: 0x2b3e4a), Color(hex: 0x10202b)],
                            startPoint: .top, endPoint: .bottom)
                    )
                    .shadow(color: .white.opacity(0.27), radius: 0.4, y: -0.7)
                    .shadow(color: lit ? tint.opacity(0.48) : .black, radius: lit ? 7 : 2, y: 2)
            }
            .contentShape(Rectangle())
            .modifier(MapKeyPress(s: s, code: code))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(key)   \(chord ? "Chord" : "Note")   \(detail)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                s.playKey(code, down: true, pointer: true)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { s.playKey(code, down: false, pointer: true) }
            }
    }
}

private struct MapKeyPress: ViewModifier {
    let s: Studio
    let code: UInt16
    @GestureState private var pressed = false
    func body(content: Content) -> some View {
        content.gesture(DragGesture(minimumDistance: 0).updating($pressed) { _, active, _ in active = true })
            .onChange(of: pressed) { s.playKey(code, down: pressed, pointer: true) }
            .onDisappear { if s.playingKeys.contains(code + 256) { s.playKey(code, down: false, pointer: true) } }
    }
}
