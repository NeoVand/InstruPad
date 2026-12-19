import SwiftUI

/// Physical US positions, shared by the note and chord rows and AppKit.
enum PlayingKeys {
    static let notes: [UInt16] = [0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39]
    static let chords: [UInt16] = [18, 19, 20, 21, 23, 22, 26]
}

/// Shortcuts use a quiet keycap. The playable note row has round keys.
struct KeyMark: View {
    let key: String
    var active: Bool
    var size: CGFloat
    var note: Bool
    init(_ key: String, active: Bool = false, size: CGFloat = 12, note: Bool = false) {
        self.key = key
        self.active = active
        self.size = size
        self.note = note
    }
    var body: some View {
        let side = size * (note ? 2.08 : 1.62)
        Text(verbatim: key)
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .foregroundStyle(active ? Color.ink : note ? .pearl : .muted)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, note ? 0 : size * 0.38)
            .frame(minWidth: side, minHeight: side)
            .background(active ? Color.moss : Color.muted.opacity(note ? 0.115 : 0.095),
                in: RoundedRectangle(cornerRadius: note ? side / 2 : size * 0.41, style: .continuous))
            .accessibilityHidden(true).allowsHitTesting(false)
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
        VStack(spacing: 6) {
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
                    let pitches = scale.chord(i).map { scale.pitchName($0) }.joined(separator: " ")
                    playingKey(PlayingKeys.chords[i], key: String(i + 1), detail: pitches, chord: true)
                }
            }
            HStack(spacing: 6) {
                ForEach(PlayingKeys.notes.indices, id: \.self) { i in
                    playingKey(
                        PlayingKeys.notes[i], key: Keymap.keys[i], detail: scale.noteName(scale.pitch(i)), chord: false)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                column(
                    "Sound",
                    [
                        ("← →", s.discovering ? "Back / next idea" : "Previous / next"),
                        ("U", "Load Undertow"), ("N", "Neural on / off"), ("T", "Cycle profile"),
                        ("E", "LFO destination"), ("V", "Hand / Hold / Sync"), ("Z X", "Octave down / up"), ("↓ ↑", "Volume down / up"),
                        ("O", "Layer mode"), (",  .", "Tremolo / echo"), ("⌥↓ ↑", "Chord volume"),
                        ("⌘S", "Save performance"), ("⌘O", "Open performance"),
                    ])
                column(
                    "Touch",
                    [
                        ("Space", "Sustain"), ("B", "Hold pitch"), ("Shift", "Bend / accent"),
                        ("C", "Pressure curve"), ("⌥C", "Fit / keep touch"), ("Q W", "Set light / full"), ("[ ]", "Sensitivity − / +"),
                        ("⌥A", "Arpeggiator"), ("⌥S", "Strum / return"), ("⌥1–3", "Edit synth A–C"),
                        ("0", "Reset in curve"), ("\\", "Octave split"),
                    ] + Self.repeatKey + [("⇧ drag", "Fine control")])
                column(
                    "Loop & Discover",
                    [
                        ("R", "Record / overdub"), ("P", "Play / pause"), ("M", "Metronome"),
                        ("⌘Z", "Undo take"), ("⇧⌘Z", "Redo take"), ("⌘T", "Take mixer"),
                        ("⌘E", "Export WAV"), ("⇧⌘E", "Export MIDI"),
                        ("I  V", "Discover / listen"), ("− =", "Dislike / like"), ("⌥→", "Make new synth"),
                        ("8 9 0", "Duet / style / voice"), ("− =", "Fill in Duet"), ("`", "Latch Duet"),
                    ])
                column(
                    "App",
                    [
                        ("Return", "Perform / controls"), ("Tab", "Live in Perform"),
                        ("− =", "Live group"), ("← →", "Live control"), ("↓ ↑", "Live value"),
                        ("/", "Keyboard map"), ("?  ⌘/", "Playing guide"),
                        ("⌥G", "Pad guide"), ("⌃⌘F", "Full screen"), ("⌘H", "Hide"), ("⌘W", "Close"),
                    ] + Self.restartKey + [("⌘Q", "Quit"), ("Esc", "Silence all")])
            }.padding(.top, 5)
        }.padding(.horizontal, 13).padding(.vertical, 6)
            .background(Spill()).consoleBank(.neural)
    }

    private func column(_ title: String, _ rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Etch(title, 11, 1.35).foregroundStyle(Color(hex: 0x90b4c6)).frame(height: 20)
            ForEach(rows.indices, id: \.self) { i in
                let row = rows[i]
                HStack(spacing: 7) {
                    Text(verbatim: row.0).font(.system(size: 13, weight: .semibold, design: .rounded))
                        .frame(width: 45, alignment: .leading).foregroundStyle(Color.moss)
                    Text(row.1).font(.system(size: 13, weight: .medium))
                }.frame(height: 15).lineLimit(1).minimumScaleFactor(0.85)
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
        }.frame(maxWidth: .infinity).frame(height: 29)
            .background(lit ? tint : Color.keySurface, in: RoundedRectangle(cornerRadius: 10))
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
