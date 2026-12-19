import SwiftUI

struct LearnButton: View {
    let s: Studio
    var body: some View {
        Button { s.showGuide() } label: {
            Image(systemName: "graduationcap").font(.system(size: 17, weight: .medium))
                .frame(width: 32, height: 34)
        }
        .buttonStyle(HardwareKey(subtle: true))
        .accessibilityLabel("Learn InstruPad")
        .help("Playing lessons and keyboard reference    ?  or  ⌘/")
    }
}

enum Lesson: String, CaseIterable {
    case touch = "Trackpad", keys = "Mac keys", strum = "Strum", layers = "Layers", sound = "Synths"
    case shape = "Filter & LFO", arp = "Arpeggiator", duet = "Duet", loop = "Loop"
    case discover = "Discover", midi = "MIDI & MPE", clock = "MIDI clock"

    static func startingPoint(_ s: Studio) -> Self {
        if s.showingKeys { return .keys }
        if s.showingPressure { return .touch }
        if s.showingDuet { return .duet }
        if let index = s.visibleSynthSlot { return s.scene.layers[index].engine == nil ? .shape : .sound }
        if s.discovering { return .discover }
        if s.loop.recording || s.loop.armed { return .loop }
        if s.arp.enabled { return .arp }
        if s.keymap.mode == .strum { return .strum }
        return .touch
    }

    var symbol: String {
        switch self {
        case .touch: return "hand.point.up.left"
        case .keys: return "keyboard"
        case .strum: return "guitars"
        case .layers: return "square.3.layers.3d"
        case .sound: return "slider.horizontal.3"
        case .shape: return "waveform.path"
        case .arp: return "chart.bar.fill"
        case .duet: return "person.2"
        case .loop: return "repeat"
        case .discover: return "sparkles"
        case .midi: return "cable.connector"
        case .clock: return "metronome"
        }
    }

    var title: String {
        switch self {
        case .touch: return "Find your first phrase"
        case .keys: return "Put chords under a melody"
        case .strum: return "Brush the strings"
        case .layers: return "Move between three voices"
        case .sound: return "Make a sound your own"
        case .shape: return "Give a layer a pulse"
        case .arp: return "Turn a chord into a pattern"
        case .duet: return "Trade phrases with Duet"
        case .loop: return "Record an answering phrase"
        case .discover: return "Teach Discover your taste"
        case .midi: return "Play another instrument"
        case .clock: return "Keep two devices in time"
        }
    }

    // These steps are for the instrument after closing the sheet.
    var exercise: [(String, String)] {
        switch self {
        case .touch:
            return [
                ("Return", "Close the guide and enter Perform. Slide right two notes, then come back to the first."),
                ("Press", "Lean in slowly to hear each click add a voice. Hold the deeper click and pull sideways to bend."),
                ("⌥C", "Fit your touch with one slow press. Compare with ← →. Press ⌥C to keep it or C to cancel. Return brings back the pointer."),
            ]
        case .keys:
            return [
                ("1–7", "Hold 1 for four beats. Change to 4, then 5, then back to 1. Each number plays a chord."),
                ("A S D", "With your other hand, play A, S, D, S over each chord. Try the same shape higher on F, G, H."),
                ("/", "Show the key map while playing. Hold Space to sustain, or use Z and X to change octaves."),
            ]
        case .strum:
            return [
                ("⌥S", "Turn Strum on or off. In Perform, brush across a few notes. Move faster for a brighter attack."),
                ("Height", "Play low on the pad for short notes. Move toward the top to let them ring. Each split row has its own range."),
                ("1–7", "Hold a chord and sweep. Its notes ring together. Stop on a quieter passing note and it grows into a lead."),
            ]
        case .layers:
            return [
                ("A B C", "Choose Sea Glass in the top sound menu. Each layer has its own sound, input and octave."),
                ("O", "Select Morph. In Perform, press slowly through the flute, violin and Undertow. Ease back to reverse."),
                ("O", "Compare Rise, which keeps the first voice, with Stack, which plays all three at once."),
            ]
        case .sound:
            return [
                ("Browse", "Click a layer name above the pad. Choose Twin Prism, then Shoulder. Close the browser."),
                ("⌥1–3", "Open the layer’s Voice dials. Raise Detune for a wider sound. In Perform, pick a dial with ← → and use ↓ ↑."),
                ("Full edit", "Try Vary and Listen. Use Before to compare with the original voice, or Revert to undo your edits."),
            ]
        case .shape:
            return [
                ("Filter", "Open a layer’s sliders. Choose Low pass and lower Cutoff until the bright edge softens."),
                ("LFO", "Choose Triangle and target Cutoff at 1/4. Raise Amount until you hear a swell on each beat."),
                ("Grid", "Hold A, then add D halfway through a beat. Grid keeps both keys moving together. Note restarts the wave on D."),
            ]
        case .arp:
            return [
                ("⌥A", "Turn Arp on. Use its arrow to choose Chords, Up / down and 1/8. Leave Hold off to start."),
                ("1–7", "Hold 1 and count two notes per beat. Move to 4. Shorten Gate for space between the notes."),
                ("Hold", "Turn Hold on and lift your hand. Tap 5 to replace the pattern. Press Esc for silence."),
            ]
        case .duet:
            return [
                ("8", "Turn Duet on. Choose Orbit, Answer and Mirror. Enable After lift and set Fill to 85%."),
                ("H J K L", "Tap four keys, then lift. Mirror turns your tune upside down. Switch to Echo to follow its shape."),
                ("Latch", "Use the key below Esc to keep the beat through pauses. Tap 1–7 to steer the harmony. Press 8 to stop."),
            ]
        case .loop:
            return [
                ("M   R", "Start the metronome. Choose two bars, arm with R and play a chord in each bar. Press P to pause or resume."),
                ("⌘T", "In Controls, open the mixer and choose Add Duet. Try Percussion with Sway. Compare with Preview, then Add take."),
                ("⌘Z", "Undo one take. Bring it back with ⇧⌘Z. During playback, R queues your next take."),
            ]
        case .discover:
            return [
                ("I   V", "Open Discover with I. Press V to audition a phrase, then listen for which textures you like."),
                ("−   =", "Use − for less like this and = for more. Every vote updates your preferences on this Mac."),
                ("⌥→", "Make a new sound now. Revisit earlier ideas with ←. Choose Save as in the sound menu to keep one."),
            ]
        case .midi:
            return [
                ("MPE", "Enable MPE in the top bar. Choose InstruPad MPE as the input to a track in your music app."),
                ("2–16", "Enable the lower MPE zone on the receiving instrument. Set per-note bend to ±48 semitones."),
                ("CC74", "Try Vertical slide. Map CC74 to filter cutoff and slide up as you hold a note."),
                ("⇧⌘E", "Export a loop as separate MIDI tracks or keep your bends and pressure together in MPE."),
            ]
        case .clock:
            return [
                ("…", "Open MIDI clock. Choose one device to set the tempo and one to follow it."),
                ("Send", "For InstruPad to lead, send clock to your device and enable external sync there. Play a loop here with P."),
                ("Follow", "To reverse roles, follow clock from that device. Enable clock output there and press Play on the device."),
            ]
        }
    }
}


struct LearnGuide: View {
    let s: Studio
    @Binding var show: Bool
    @State private var lesson: Lesson
    @State private var reference = false
    @State private var songs = false
    var songDirectory: URL?

    init(s: Studio, show: Binding<Bool>, initial: Lesson? = nil) {
        self.s = s
        _show = show
        _lesson = State(initialValue: initial ?? Lesson.startingPoint(s))
    }

    var body: some View {
        if reference {
            Guide(s: s, show: $reference)
        } else {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: "graduationcap").font(.system(size: 20)).foregroundStyle(Color.moss)
                    Text("Learn InstruPad").font(.system(size: 21, weight: .semibold, design: .rounded))
                    Spacer()
                    Button { songs.toggle() } label: {
                        Label(songs ? "Lessons" : "Songs", systemImage: songs ? "list.bullet" : "music.note.list")
                            .frame(width: 99, height: 31)
                    }.buttonStyle(HardwareKey(lit: songs))
                        .help(songs ? "Return to the playing lessons" : "Hear six songs or take over the melody")
                    Button { reference = true } label: {
                        Label("Reference", systemImage: "book.closed").frame(width: 117, height: 31)
                    }.buttonStyle(HardwareKey(subtle: true)).help("Complete keyboard reference and larger text")
                    Button { show = false } label: {
                        Text("Done").fontWeight(.semibold).frame(width: 78, height: 31)
                    }.buttonStyle(HardwareKey(lit: true)).keyboardShortcut(.cancelAction)
                }.padding(.horizontal, 21).frame(height: 59)
                Groove()
                if songs {
                    SongBook(s: s, show: $show, directory: songDirectory)
                } else {
                    lessons
                }
            }
            .frame(width: 680, height: 500)
            .font(.system(size: 14, weight: .medium, design: .rounded))
            .foregroundStyle(Color.pearl)
            .background(LinearGradient(colors: [Color(hex: 0x142734), .coast], startPoint: .topLeading, endPoint: .bottom))
            .consoleBank(.layer(0)).environment(\.colorScheme, .dark)
        }
    }

    private var lessons: some View {
        HStack(spacing: 0) {
            VStack(spacing: 3) {
                ForEach(Lesson.allCases, id: \.self) { item in
                    Button { lesson = item } label: {
                        HStack(spacing: 9) {
                            Image(systemName: item.symbol).frame(width: 19)
                            Text(item.rawValue).lineLimit(1)
                            Spacer(minLength: 0)
                        }.padding(.horizontal, 12).frame(height: 31)
                    }.buttonStyle(HardwareKey(lit: item == lesson, subtle: true))
                        .accessibilityAddTraits(item == lesson ? .isSelected : [])
                }
            }.frame(width: 153).padding(.horizontal, 12)
            Groove(vertical: true)
            detail.padding(.horizontal, 22).padding(.vertical, 17)
        }
    }

    private var detail: some View {
        let items = Lesson.allCases
        let index = items.firstIndex(of: lesson) ?? 0
        let steps = lesson.exercise
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(lesson.title).font(.system(size: 23, weight: .semibold, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(index + 1) / \(items.count)").foregroundStyle(Color.muted).monospacedDigit()
            }
            LessonDiagram(s: s, lesson: lesson).id(lesson)
                .frame(maxWidth: .infinity).frame(height: 116)
                .background(Color.black.opacity(0.19), in: RoundedRectangle(cornerRadius: 16))
            Spacer(minLength: 0)
            Etch("Try on the instrument", 11, 1.1).foregroundStyle(Color.moss)
            ForEach(steps.indices, id: \.self) { i in
                HStack(alignment: .firstTextBaseline, spacing: 11) {
                    Text(verbatim: steps[i].0).fontWeight(.semibold).foregroundStyle(Color.apricot)
                        .fixedSize().frame(width: 59, alignment: .leading)
                    Text(steps[i].1).font(.system(size: 14)).lineSpacing(1)
                        .fixedSize(horizontal: false, vertical: true)
                }.accessibilityElement(children: .combine)
            }
            Spacer(minLength: 0)
            HStack {
                Button { lesson = items[max(index - 1, 0)] } label: {
                    Label("Back", systemImage: "arrow.left").frame(width: 78, height: 30)
                }.buttonStyle(HardwareKey(subtle: true)).disabled(index == 0)
                Spacer()
                if lesson == .strum && s.arp.capturesPad {
                    Button { s.arp.source = .chords } label: {
                        Label("Arp → Chords", systemImage: "keyboard").frame(width: 148, height: 30)
                    }.buttonStyle(HardwareKey(subtle: true)).disabled(!s.mayAudition)
                        .help("Move the arpeggiator to the number keys to free the surface for Strum")
                    Spacer()
                } else if lesson == .strum {
                    Button {
                        s.lessonAudio.stop()
                        show = false
                        s.toggleStrum()
                    } label: {
                        Label(s.keymap.mode == .strum ? "Leave Strum" : "Use Strum", systemImage: "guitars")
                            .frame(width: 136, height: 30)
                    }.buttonStyle(HardwareKey(lit: true)).disabled(!s.mayAudition)
                        .help(s.mayAudition ? "Change the pitch mode and close this guide" : "Finish recording first")
                    Spacer()
                }
                if lesson == .touch {
                    Button {
                        s.lessonAudio.stop()
                        show = false
                        s.retryPressureFit()
                    } label: {
                        Label("Fit touch", systemImage: "touchid").frame(width: 108, height: 30)
                    }.buttonStyle(HardwareKey(subtle: true))
                        .disabled(!s.mayAudition)
                        .help(s.mayAudition ? "Close this guide and start a pressure fit    ⌥C"
                              : "Finish or disarm recording to fit your touch")
                    Spacer()
                }
                Button {
                    if index + 1 < items.count { lesson = items[index + 1] } else { show = false }
                } label: {
                    HStack {
                        Text(index + 1 < items.count ? items[index + 1].rawValue : "Finish")
                        Image(systemName: "arrow.right")
                    }.padding(.horizontal, 15).frame(height: 31)
                }.buttonStyle(HardwareKey(lit: true)).keyboardShortcut(.defaultAction)
            }
        }
    }
}

/// The diagrams use the same scale, pressure crossfade and arpeggio routines
/// as the instrument. Every control in this view edits only its own example.
private struct LessonDiagram: View {
    let s: Studio
    let lesson: Lesson
    @State private var position = 0.34
    @State private var chord = 0
    @State private var mode = LayerBlend.morph
    @State private var pattern = ArpPattern.bounce
    @State private var patch = SynthEngine.prism.recipes[0]
    @State private var depth = 0.54
    @State private var syncMode = ModSync.grid
    @State private var route = MPERoute.slide
    @State private var lead = true

    var body: some View {
        VStack(spacing: 9) {
            switch lesson {
            case .touch: LearnTouch(s: s)
            case .keys: keys
            case .strum: LearnStrum(s: s)
            case .layers: layers
            case .sound: dials
            case .shape: filter
            case .arp: arp
            case .duet: LearnDuet(s: s)
            case .loop: loop
            case .discover: discovery
            case .midi: midi
            case .clock: clock
            }
        }
        .padding(.horizontal, 15)
        .font(.system(size: 13, weight: .medium, design: .rounded))
        .tint(.moss)
    }

    private var keys: some View {
        let notes = s.keymap.chord(chord).map(s.keymap.noteName).joined(separator: "    ")
        return VStack(spacing: 13) {
            HStack(spacing: 8) {
                ForEach(0..<7) { i in
                    Button { chord = i } label: {
                        Text("\(i + 1)").frame(maxWidth: .infinity, minHeight: 33)
                    }.buttonStyle(HardwareKey(lit: i == chord))
                        .accessibilityLabel("Chord \(i + 1)")
                }
            }
            Text(notes).font(.system(size: 18, weight: .semibold, design: .rounded)).foregroundStyle(Color.moss)
        }
    }

    private var layers: some View {
        let amounts = mode.weights(at: position, count: 3)
        return VStack(spacing: 7) {
            HStack {
                ForEach(LayerBlend.allCases, id: \.self) { option in
                    Button { mode = option } label: {
                        Text(option.rawValue).frame(width: 64, height: 26)
                    }.buttonStyle(HardwareKey(lit: mode == option))
                }
                Spacer()
                Text("Sea Glass").foregroundStyle(Color.muted)
            }
            HStack(spacing: 13) {
                ForEach(0..<3) { i in
                    VStack(spacing: 5) {
                        Text(Scene.seaGlass.layers[i].name).foregroundStyle(Bank.layer(i).light)
                        GeometryReader { g in
                            Capsule().fill(Color.keySurface)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(Bank.layer(i).light).frame(width: amounts[i] * g.size.width)
                                }
                        }.frame(height: 5)
                    }.accessibilityValue(amounts[i].formatted(.percent))
                }
            }
            HStack {
                Text("Light")
                Slider(value: $position).accessibilityLabel("Example pressure")
                Text("Deep")
            }.controlSize(.small).foregroundStyle(Color.muted)
        }
    }


    private var dials: some View {
        VStack(spacing: 4) {
            HStack {
                Text("Drag up or down. Double-click to reset.").foregroundStyle(Color.muted)
                Spacer()
                PracticeButton(s: s, study: .synth(patch))
            }
            HStack {
                ForEach(0..<4) { i in
                    MetalKnob(SynthEngine.prism.labels[i], $patch.macros[i], SynthEngine.prism.recipes[0].macros[i], 52)
                }
            }
        }
    }

    private var filter: some View {
        let demo = LayerPractice.sweep(cutoff: position, depth: depth, sync: syncMode)
        return VStack(spacing: 3) {
            HStack(spacing: 11) {
                LayerSyncSwitch(selection: $syncMode).consoleBank(.layer(2))
                Text(syncMode == .grid ? "All notes share one wave." : "Each note restarts the wave.")
                    .foregroundStyle(Color.muted)
                Spacer(minLength: 0)
                PracticeButton(s: s, study: .filter(demo))
            }
            HStack(spacing: 26) {
                VStack(spacing: 3) {
                    ToneTrace(settings: demo, isLFO: false)
                    HStack {
                        Text("Cutoff")
                        Slider(value: $position).accessibilityLabel("Example cutoff")
                    }
                }
                VStack(spacing: 3) {
                    ToneTrace(settings: demo, isLFO: true, studio: s)
                    HStack {
                        Text("Amount")
                        Slider(value: $depth).accessibilityLabel("Example LFO amount")
                    }
                }.consoleBank(.layer(2)).tint(.iris)
            }
        }.controlSize(.small)
    }

    private var arp: some View {
        let pitches = s.keymap.chord(0).map { Double($0) }
        let sequence = ArpSettings(pattern: pattern).cycle(pitches).map(\.pitch)
        let minimum = sequence.min() ?? 0
        let range = max(1, (sequence.max() ?? 1) - minimum)
        return VStack(spacing: 11) {
            HStack(spacing: 4) {
                ForEach(sequence.indices, id: \.self) { i in
                    let ratio = (sequence[i] - minimum) / range
                    let tint = i.isMultiple(of: 2) ? Color.moss : .iris
                    let active = s.lessonAudio.cue == i
                    Capsule().fill(active ? Color.pearl : tint)
                        .shadow(color: tint.opacity(active ? 1 : 0), radius: 5)
                        .frame(height: 6).offset(y: (0.5 - ratio) * 38)
                }
            }.frame(height: 46).accessibilityElement(children: .ignore)
                .accessibilityLabel(sequence.map { s.keymap.noteName(Int($0)) }.joined(separator: " "))
            HStack(spacing: 6) {
                ForEach([ArpPattern.up, .down, .bounce, .random], id: \.self) { option in
                    Button { pattern = option } label: {
                        Text(option.rawValue).frame(maxWidth: .infinity, minHeight: 27)
                    }.buttonStyle(HardwareKey(lit: pattern == option))
                        .accessibilityAddTraits(pattern == option ? .isSelected : [])
                }
                PracticeButton(s: s, study: .arp(pattern))
            }
        }
    }

    private var loop: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Two bars  ·  \(s.performanceTempo) BPM")
                Spacer()
                Text(s.loop.count == 1 ? "1 take" : "\(s.loop.count) takes").foregroundStyle(Color.muted)
            }
            HStack(spacing: 4) {
                ForEach(0..<8) { i in
                    VStack(spacing: 7) {
                        Text("\(i % 4 + 1)").foregroundStyle(i.isMultiple(of: 4) ? Color.moss : .muted)
                        Capsule().fill(i < 4 ? Color.moss : .iris).frame(height: 7)
                        Capsule().fill(Color.apricot.opacity([1, 2, 5, 6, 7].contains(i) ? 1 : 0.1)).frame(height: 7)
                    }
                }
            }.accessibilityElement(children: .ignore)
                .accessibilityLabel("Two bars of chords with a second take on beats two and three, then two through four.")
        }
    }

    private var discovery: some View {
        HStack(spacing: 6) {
            Label("Listen", systemImage: "headphones")
            Image(systemName: "arrow.right").foregroundStyle(Color.muted)
            Label("\(s.discovery.count) votes", systemImage: "hand.thumbsup")
            Image(systemName: "arrow.right").foregroundStyle(Color.muted)
            Label("\(s.discovery.made) made", systemImage: "sparkles")
        }.font(.system(size: 15, weight: .medium, design: .rounded)).foregroundStyle(Color.moss)
    }

    private var midi: some View {
        VStack(spacing: 14) {
            HStack {
                ForEach(MPERoute.allCases, id: \.self) { option in
                    Button { route = option } label: {
                        Text(option.rawValue).frame(maxWidth: .infinity, minHeight: 32)
                    }.buttonStyle(HardwareKey(lit: route == option))
                }
            }
            Text("CC74   ·   " + route.detail).lineLimit(1).minimumScaleFactor(0.83)
        }
    }

    private var clock: some View {
        VStack(spacing: 13) {
            HStack(spacing: 8) {
                ForEach([true, false], id: \.self) { sends in
                    Button { lead = sends } label: {
                        Text(sends ? "Send clock to" : "Follow clock from")
                            .frame(width: 146, height: 27)
                    }.buttonStyle(HardwareKey(lit: lead == sends))
                }
            }
            HStack {
                Text("InstruPad").foregroundStyle(lead ? Color.moss : .pearl)
                Image(systemName: lead ? "arrow.right" : "arrow.left")
                Text("24 ticks per beat").foregroundStyle(Color.muted)
                Image(systemName: lead ? "arrow.right" : "arrow.left")
                Text("Device").foregroundStyle(lead ? Color.pearl : .moss)
            }
        }
    }
}

private struct PracticeButton: View {
    let s: Studio
    let study: LayerPractice

    var body: some View {
        let playing = s.lessonAudio.playing
        let title = playing ? "Stop" : s.mayPlayLesson ? "Listen" : s.loop.playing ? "Loop on" : "Armed"
        Button {
            if playing { s.lessonAudio.stop() }
            else { s.listenToPractice(study) }
        } label: {
            Label(title, systemImage: playing ? "stop.fill" : "play.fill")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .frame(width: 76, height: 27)
        }
        .buttonStyle(HardwareKey(lit: playing)).disabled(!playing && !s.mayPlayLesson)
        .help(s.mayPlayLesson ? "Try the controls while the example plays" :
                "Stop the loop and disarm recording to hear this example")
        .onChange(of: study) { old, next in s.lessonAudio.revise(old, to: next) }
        .onChange(of: s.liveBPM) { s.lessonAudio.retimePractice() }
        .onChange(of: s.keymap) { s.lessonAudio.stop() }
        .onDisappear { s.lessonAudio.stop() }
    }
}
