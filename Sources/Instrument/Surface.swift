import SwiftUI

/// Keep the feedback on the closest scale lane even while a Shift bend
/// passes through a note outside the scale. Manual vibrato stays anchored.
struct LaneSignal {
    var pitch: Int
    var activePitch: Int?
    var on: Bool { activePitch != nil }
    var labelPitch: Int { activePitch ?? pitch }
    var bend = 0.0
    var rocking = false
    var armed = false

    // Pack each row's active state and bend in a single float. Zero is
    // inactive. Valid active values range from 1 through 7.
    var packed: Float { on ? 4 + Float(bend) : 0 }

    static func read(_ map: Keymap, _ hits: [Hit], upperRow: Bool? = nil) -> [LaneSignal] {
        let offset = upperRow == true ? 12 : 0
        var lanes = (0..<map.count).map { LaneSignal(pitch: map.pitch($0) + offset) }
        for hit in hits {
            // Many pitches are reachable from both registers. Match the
            // finger's chosen row before finding the nearest scale degree.
            if let upperRow, upperRow != (hit.upperRow == true) { continue }
            // An octave fold is only a display choice, never a bend.
            if hit.playbackInput == .chords {
                let note = Int(hit.pitch.rounded())
                guard let lane = map.chordLane(for: note) else { continue }
                // Show a unique sounding octave. An actual touch or multiple
                // octaves sharing the column always restore its normal legend.
                let shared = lanes[lane].on && lanes[lane].labelPitch != note
                lanes[lane].activePitch = shared ? lanes[lane].pitch : note
                continue
            }
            let lane = lanes.indices.min {
                abs(Double(lanes[$0].pitch) - hit.pitch) < abs(Double(lanes[$1].pitch) - hit.pitch)
            }!
            let delta = hit.soundingPitch - Double(lanes[lane].pitch)
            guard abs(delta) <= 3 else { continue }
            lanes[lane].activePitch = lanes[lane].pitch
            if abs(delta) > abs(lanes[lane].bend) { lanes[lane].bend = delta }
            if hit.neural?.stretchCents != nil || (hit.neural?.articulation?.vibratoMix ?? 0) > 0.1 {
                lanes[lane].rocking = true
            }
            if hit.neural?.stretchCents == 0 && hit.neural?.click?.stage == 2 { lanes[lane].armed = true }
        }
        return lanes
    }
}

extension Hit {
    /// Derive virtual contacts from the current voicing, including older
    /// takes whose saved x predates a scale change or contains a stale lane.
    func projected(on map: Keymap) -> Hit? {
        guard flowPart == nil, playbackInput == .chords || arpeggiated == true else { return self }
        guard let lane = map.chordLane(for: Int(pitch.rounded())) else { return nil }
        var contact = self
        contact.x = map.center(lane)
        if arpeggiated == true {
            contact.input = .chords
            contact.upperRow = nil
        }
        return contact
    }

    /// Keyboard voices belong to the base register even when a keyboard
    /// accent uses a high CC74 value. Trackpad lenses stay under the finger.
    func displayY(split: Bool) -> Double {
        guard split else { return slide }
        switch playbackInput {
        case .pad: return slide
        // Leave the lower note names and key caps readable together.
        case .chords: return 0.25 + 0.20 * unit(slide)
        default: return slide * 0.5
        }
    }
}

extension Studio {
    /// The native legends and Metal glass must see the same contacts.
    var surfaceNotes: [Hit] {
        let map = keymap
        var notes = hits.values.compactMap { hit -> Hit? in
            if hit.playbackInput != .pad && arp.captures(hit) { return nil }
            return hit.projected(on: map)
        }
        if let voice = arpVoice {
            // Keep a physical touch under the fingertip. Project the sounding
            // step separately only when it would land in a different lane.
            let lane = map.chordLane(for: Int(voice.pitch.rounded()))
            let underFinger = notes.contains {
                $0.playbackInput == .pad && map.chordLane(for: Int($0.pitch.rounded())) == lane
            }
            if voice.playbackInput != .pad || !underFinger {
                if let contact = voice.projected(on: map) { notes.append(contact) }
            }
        }
        for hit in loop.sounding.values where hit.flowPart == nil {
            if let contact = hit.projected(on: map) { notes.append(contact) }
        }
        return notes
    }
}

/// Each edge and quarter circle has a whole number of evenly spaced
/// marks. This keeps both ends symmetric as the window changes size.
struct PadPerimeter: Shape {
    let cornerRadius: CGFloat
    static let weight: CGFloat = 1

    func path(in rect: CGRect) -> Path {
        let half = Self.weight / 2
        let b = rect.insetBy(dx: half, dy: half)
        guard b.width > 0, b.height > 0 else { return Path() }
        let r = max(0, min(cornerRadius - half, b.width / 2, b.height / 2))
        var path = Path()
        func dashes(_ length: CGFloat, draw: (CGFloat, CGFloat) -> Void) {
            guard length > 0 else { return }
            let count = max(1, Int((length / 7.5).rounded()))
            let step = length / CGFloat(count)
            for i in 0..<count {
                draw((CGFloat(i) + 0.29) * step, (CGFloat(i) + 0.71) * step)
            }
        }
        dashes(b.width - 2*r) { start, end in
            for y in [b.minY, b.maxY] {
                path.move(to: CGPoint(x: b.minX + r + start, y: y))
                path.addLine(to: CGPoint(x: b.minX + r + end, y: y))
            }
        }
        dashes(b.height - 2*r) { start, end in
            for x in [b.minX, b.maxX] {
                path.move(to: CGPoint(x: x, y: b.minY + r + start))
                path.addLine(to: CGPoint(x: x, y: b.minY + r + end))
            }
        }
        let centers = [
            CGPoint(x: b.maxX - r, y: b.maxY - r), CGPoint(x: b.minX + r, y: b.maxY - r),
            CGPoint(x: b.minX + r, y: b.minY + r), CGPoint(x: b.maxX - r, y: b.minY + r)
        ]
        dashes(.pi * r / 2) { start, end in
            for (index, center) in centers.enumerated() {
                let angle = CGFloat(index) * .pi / 2 + start / r
                path.move(to: CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle)))
                path.addRelativeArc(center: center, radius: r, startAngle: .radians(angle),
                                    delta: .radians((end - start) / r))
            }
        }
        return path
    }
}

struct PlaySurface: View {
    @Bindable var s: Studio
    let cornerRadius: CGFloat

    private func label(_ lane: LaneSignal, upper: Bool, flipBend: Bool = false) -> some View {
        let idle: Color = upper ? .pearl : Color.pearl.opacity(0.96)
        return Text(s.keymap.noteName(lane.labelPitch))
            .foregroundStyle(lane.on ? Color.sunlight : idle)
            .shadow(color: lane.on ? .sunlight.opacity(0.31) : .black.opacity(0.70), radius: 2)
            .overlay(alignment: .trailing) {
                if let voiced = lane.activePitch, voiced != lane.pitch {
                    Image(systemName: voiced < lane.pitch ? "arrow.down" : "arrow.up")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.sunlight).offset(x: 10)
                        .accessibilityLabel(voiced < lane.pitch ? "Lower octave" : "Higher octave")
                }
            }
            .overlay(alignment: flipBend ? .top : .bottom) {
                let cents = Int((100 * lane.bend).rounded())
                if cents != 0 || lane.rocking {
                    Text(cents == 0 && lane.armed ? "PULL" : String(format: "%+d¢", cents))
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white).fixedSize().offset(y: flipBend ? -16 : 16)
                }
            }
    }

    var body: some View {
        GeometryReader { g in
            let playable = g.size.height
            let compact = g.size.width < 560
            ZStack(alignment: .top) {
                // The labels stay native. The refractive contact, its centred
                // pitch and the ocean share one Metal frame and one clock.
                TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
                    let notes = s.surfaceNotes
                    let split = s.splitOctaves
                    let lower = LaneSignal.read(s.keymap, notes, upperRow: split ? false : nil)
                    let upper = split ? LaneSignal.read(s.keymap, notes, upperRow: true) : []
                    let inset = min(playable * 0.054, compact ? 15.0 : 22.0)
                    let keySize = min(15, max(9, g.size.width * 0.0189))
                    HStack(spacing: 0) {
                        ForEach(0..<s.keymap.count, id: \.self) { i in
                            let edge = notes.filter { abs($0.x - s.keymap.center(i)) * g.size.width < 42 }
                            let top = split ? upper[i] : lower[i]
                            let hideTop = edge.contains { (1 - $0.displayY(split: split)) * playable < 68 }
                            let hideKey = edge.contains { $0.displayY(split: split) * playable < 56 }
                            VStack(spacing: 0) {
                                let root = top.pitch % 12 == s.keymap.root
                                label(top, upper: split)
                                    .overlay(alignment: .bottom) {
                                        if !top.rocking && abs(top.bend) < 0.005 {
                                            Circle().fill(root ? Color.moss : Color.muted)
                                                .opacity(root ? 0.80 : 0.60)
                                                .frame(width: root ? 5 : 3, height: root ? 5 : 3)
                                                .offset(y: compact ? 10 : 13)
                                        }
                                    }
                                    .opacity(hideTop ? 0 : 1)
                                Spacer(minLength: 0)
                                if split {
                                    let baseline = inset + keySize * 2.08 + (compact ? 14 : 20)
                                    let hideLow = edge.contains { abs($0.displayY(split: true) * playable - baseline) < 36 }
                                    label(lower[i], upper: false, flipBend: true)
                                        .opacity(hideLow ? 0 : 1).padding(.bottom, compact ? 6 : 10)
                                }
                                KeyMark(Keymap.keys[i], active: lower[i].on, size: keySize, note: true)
                                    .opacity(hideKey ? 0 : 1)
                            }
                            .font(.system(size: keySize * 1.13, weight: .medium, design: .rounded))
                            .padding(.vertical, inset).frame(maxWidth: .infinity)
                        }
                    }.frame(width: g.size.width, height: playable)
                        .background {
                            if s.keymap.mode == .strum && !s.arp.capturesPad {
                                let chord = Set(notes.filter { $0.input == .chords && $0.arpeggiated != true }
                                    .map { Int($0.pitch.rounded()) % 12 })
                                HarpStrings(map: s.keymap, split: split, lights: s.loop.strings,
                                            chord: chord, now: ProcessInfo.processInfo.systemUptime)
                            }
                            let cues = s.loop.padCues(map: s.keymap, split: split)
                            if !cues.isEmpty {
                                PracticeLights(cues: cues, split: split, count: s.keymap.count)
                            }
                        }
                }.allowsHitTesting(false)
                if let error = s.audioError {
                    Text(error).foregroundStyle(.white).padding(12).background(
                        Color.black.opacity(0.75), in: Capsule())
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .circular))
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    guard !s.capturing, drag.startLocation.y < playable else { return }
                    s.contact(
                        .mouse, x: unit(drag.location.x / g.size.width), y: unit(1 - drag.location.y / playable),
                        pressure: 0.63)
                }.onEnded { _ in s.end(.mouse) }
            )
            // The mark's outer edge is the calibrated sensor boundary.
            // A separate decorative clip here used to erase all four arcs.
            .overlay {
                PadPerimeter(cornerRadius: cornerRadius)
                    .stroke(Color(hex: 0xa5dded).opacity(0.53),
                            style: StrokeStyle(lineWidth: PadPerimeter.weight, lineCap: .round))
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

struct Guide: View {
    let s: Studio
    @Binding var show: Bool
    @AppStorage("guideLargeType") private var large = false

    #if APP_STORE
    private static let perform = "Enter Perform in full screen. Keep the pointer over InstruPad. Press Return again for Controls. Keypad Enter also works."
    private static let escape = "Stop all sound and return to Controls. In full-screen Controls, Esc also exits full screen."
    private static let holdPitch = "Hold pitch while playing tremolo."
    private static let pressure = (
        "Force Touch",
        "Touch your melody note first, then add harmony. Press past the first click to swell that first note. For louder notes without clicking, choose Linear under Pressure."
    )
    private static let gestures = "macOS gestures stay active. If a swipe switches desktops, check Trackpad → More Gestures in System Settings."
    private static let layers = "Cycle Stack, Rise and Morph. In Sea Glass, press slowly between clicks to move from flute to violin to Undertow."
    private static let quit = ("⌘Q", "Save and quit.")
    #else
    private static let perform = "Enter Perform in full screen. Press again for the pointer. Keypad Enter also works."
    private static let escape = "Stop all sound and restore the pointer. In full-screen Controls, Esc also exits full screen."
    private static let holdPitch = "Hold pitch and suppress repeated attacks while playing tremolo."
    private static let pressure = (
        "Y",
        "Toggle pressure repeats. They start off. Choose Firm, Normal or Light under Pressure. Try Driftwood with Touch on, ease off a held note and press quickly again."
    )
    private static let gestures = "Choose Gesture Lock under … to block desktop swipes. A checked shield means filtering is active."
    private static let layers = "Cycle Stack, Rise and Morph. Try Sea Glass and press slowly through flute, violin and Undertow. The mix moves independently for each finger."
    private static let quit = ("⌘R   ⌘Q", "Save and restart, or save and quit.")
    #endif

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 13) {
                Text("Playing InstruPad").font(.system(size: 23, weight: .medium))
                Spacer()
                Button {
                    large.toggle()
                } label: {
                    Image(systemName: "textformat.size").font(.system(size: 16))
                        .foregroundStyle(large ? Color.moss : .pearl)
                        .frame(width: 42, height: 30)
                }.accessibilityLabel("Larger text").accessibilityValue(large ? "On" : "Off")
                    .help("Toggle larger text")
                Button("Done") { show = false }.keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }.padding(.horizontal, 26).frame(height: 64)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    group(
                        "Playing",
                        [
                            (
                                "/",
                                "Show or hide the keyboard map. Press the keys on your Mac or click the note and chord rows."
                            ),
                            ("Return", Self.perform),
                            ("Tab", "In Perform, open Live above the trackpad. Use − and = for control groups, ← and → to pick a setting, then ↓ and ↑ to adjust. Tab restores the usual shortcuts."),
                            ("Esc", Self.escape),
                            (
                                "A–L  ;  ’",
                                "Play the eleven notes printed on the glass. The keys follow US keyboard positions."
                            ),
                            (
                                "1–7",
                                "Play chords in your scale. The chord keys show their notes. Each chord moves smoothly from the previous voicing."
                            ),
                            ("Space", "Hold to sustain notes. Release to lift the pedal."),
                            ("B", Self.holdPitch),
                            ("Shift", "Hold for continuous bends or a brighter attack on the letter keys."),
                            ("Z   X", "Move the live notes down or up an octave."),
                            ("\\", "Toggle Octave split. Play the upper half one octave higher. Slide past the middle to switch rows, or hold B to stay on a note."),
                            ("↓   ↑", "Lower or raise master volume by four percentage points."),
                        ])
                    group(
                        "Duet",
                        [
                            ("8", "Turn the accompaniment on or off. Tap in time, hold one note and listen. Slide right to go higher and left to go lower."),
                            ("`", "Latch Duet at the current beat. Play a note, then lift. Tap 1–7 to change the chord. Press the same shortcut again to release, or 8 to stop Duet."),
                            ("0", "Cycle Duet partners. Drums and Percussion follow your pulse. Ambient follows your harmony. In Pressure this resets the curve."),
                            ("⌥↓   ⌥↑", "Adjust chord volume. Click Chords to mute the number keys while keeping harmonic control."),
                            ("9", "Cycle Ripple, Sway, Cascade and Answer. Try Answer with a short phrase and a pause."),
                            ("−   =", "Lower or raise Fill while Duet is on. In Discover these keys still rate sounds."),
                            ("Follow", "Play a steady pulse to set the pace. Switch Follow off to use the tempo dial. A running loop always sets the beat."),
                            ("After lift", "Let Duet answer briefly when you lift your fingers. Turn this off to stop at lift."),
                            ("1–7", "Hold a chord to choose the harmony. Move up or press deeper to invite more notes. R records both parts."),
                        ])
                    group(
                        "Touch and motion",
                        [
                            (
                                "Trackpad",
                                "Slide to change pitch. Move up to brighten a note. In Guided, Strum or Snap, hold the second click, then pull sideways to bend."
                            ),
                            ("⌥S", "Toggle Strum. Sweep high to hear ringing strings or low to damp them. Hold 1–7 to favor chord tones. If Arp is using the pad, set its source to Chords."),
                            (
                                "Legato",
                                "Try Rosin & Air in Guided. Slide across an octave in one bow. Switch to Snap for a new bow on every note."
                            ),
                            Self.pressure,
                            (
                                "Hand Link",
                                "Hold a low note lightly, sound its octave and lift the upper finger. The gold center shows the resonance left in the low note."
                            ),
                            (
                                "C",
                                "Open or close the pressure curve. With the curve open, press 0 to restore Gentle."
                            ),
                            (
                                "⌥C",
                                "Fit your touch in Perform. Rest lightly, press gradually, hold and lift. Play with ← Original or → Fitted. ↓ retries, C cancels and ⌥C keeps the fit."
                            ),
                            (
                                "Q   W",
                                "In Perform, rest one finger lightly and tap Q. Press firmly and tap W. In Controls, these keys show calibration instructions."
                            ),
                            ("[   ]", "Decrease or increase sensitivity by five percentage points."),
                            ("V", "Outside Discover, cycle Hand, Hold and Sync. Hand follows each fingertip. Hold keeps your rhythm through lifts. Sync follows the loop, Duet or tempo dial."),
                            ("E", "Rock to set the motion rate. Press E to cycle through Flow, Tone, Pan and Pulse."),
                            ("Shift + drag", "Adjust a knob or fader in smaller steps. Double-click to reset it."),
                            ("Gestures", Self.gestures),
                        ])
                    group(
                        "Sounds and layers",
                        [
                            (
                                "←   →",
                                "Previous or next sound. During playback the change applies to your loop. Use the bars menu to restore the recorded instruments."
                            ),
                            ("U", "Load Undertow and turn on neural expression."),
                            ("O", Self.layers),
                            (",   .", "Comma bypasses rhythmic tremolo. Period mutes the echo. Tap again to restore the same settings. Both work during playback."),
                            ("N   T", "N toggles neural expression. T selects the next profile."),
                            (
                                "I",
                                "Open or close Discover. Browse history with ← and →. At the newest sound, → makes another."
                            ),
                            ("⌥→", "Make a fresh synth, even from history. Each vote immediately updates your local model. Click the line below Make to see how Discover chose the sound."),
                            (
                                "V",
                                "In Discover, play or stop the preview phrase. Finish recording and disarm the loop before previewing."
                            ),
                            (
                                "−   =",
                                "In Discover, press − to dislike a sound or = to like it. Repeat to remove your rating."
                            ),
                            (
                                "Layers",
                                "Click − or + to change octave, or the number to reset. Choose input and pan above the water. Click a layer lamp to mute."
                            ),
                            (
                                "MPE",
                                "Enable MPE to send live gestures to a virtual instrument. Use the lower zone with a 48-semitone bend range."
                            ),
                        ])
                    group(
                        "Recording",
                        [
                            (
                                "R",
                                "Arm the first pass. During playback, queue an overdub for the next downbeat. Press again to cancel arming or end a take."
                            ),
                            ("P", "Play, pause or resume. During recording or MIDI Follow, P stops. Click the square to rewind."),
                            ("M", "Toggle the metronome."),
                            ("⌘Z", "Undo the last take. Press ⇧⌘Z to restore it with its mix."),
                            ("⌘S", "Save a performance with editable takes, mix and synths. Save an empty loop to keep just the setup."),
                            ("⌘O", "Open a performance. Use File → Swap with Previous Performance to go back."),
                            ("⌘T", "Mix takes and add Duet. In Perform, adjust takes with the arrow keys."),
                            ("⌥G", "Show or hide the next notes on the pad. Choose a touch take under Pad guide in the take mixer. Backing in Songs starts with this on."),
                            ("⌘E", "Export the loop as a stereo WAV."),
                            ("⇧⌘E", "Save editable MIDI tracks or a single MPE performance with individual bends and pressure."),
                        ])
                    group(
                        "Application",
                        [
                            ("?   ⌘/", "Open this guide with Shift and slash, or Command and slash."),
                            ("⌃⌘F", "Toggle full screen."),
                            ("⌘H   ⌘W", "Hide InstruPad or close its window."),
                            Self.quit,
                        ])
                }.padding(.horizontal, 26).padding(.bottom, 24)
            }
        }.frame(width: 680, height: 500)
            .foregroundStyle(Color.pearl).background(Color(hex: 0x0c1821)).preferredColorScheme(.dark)
    }

    private func group(_ title: String, _ rows: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: large ? 22 : 18, weight: .semibold))
                .foregroundStyle(Color.moss).accessibilityAddTraits(.isHeader)
            ForEach(rows.indices, id: \.self) { index in
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(verbatim: rows[index].0).fontWeight(.semibold).frame(
                        width: large ? 136 : 112, alignment: .leading)
                    Text(rows[index].1).foregroundStyle(Color(hex: 0xcfdee6))
                        .fixedSize(horizontal: false, vertical: true).lineSpacing(2)
                }.font(.system(size: large ? 19 : 15)).accessibilityElement(children: .combine)
            }
        }.padding(.top, 24)
    }
}
