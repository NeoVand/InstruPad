import SwiftUI

/// Keep the feedback on the closest scale lane even while a Shift bend
/// passes through a note outside the scale. Manual vibrato stays anchored.
struct LaneSignal {
    var pitch: Int
    var on = false
    var bend = 0.0
    var rocking = false
    var armed = false

    static func read(_ map: Keymap, _ hits: [Hit]) -> [LaneSignal] {
        var lanes = (0..<map.count).map { LaneSignal(pitch: map.pitch($0)) }
        for hit in hits {
            // Voice-led chord tones can sit just below the first visible
            // octave. They light matching pitch classes, never a false bend.
            if hit.playbackInput == .chords {
                if let lane = lanes.firstIndex(where: { Double($0.pitch) == hit.pitch }) { lanes[lane].on = true }
                continue
            }
            let lane = lanes.indices.min {
                abs(Double(lanes[$0].pitch) - hit.pitch) < abs(Double(lanes[$1].pitch) - hit.pitch)
            }!
            let delta = hit.soundingPitch - Double(lanes[lane].pitch)
            guard abs(delta) <= 3 else { continue }
            lanes[lane].on = true
            if abs(delta) > abs(lanes[lane].bend) { lanes[lane].bend = delta }
            if hit.neural?.stretchCents != nil || (hit.neural?.articulation?.vibratoMix ?? 0) > 0.1 {
                lanes[lane].rocking = true
            }
            if hit.neural?.stretchCents == 0 && hit.neural?.click?.stage == 2 { lanes[lane].armed = true }
        }
        return lanes
    }
}

struct PlaySurface: View {
    @Bindable var s: Studio
    var body: some View {
        GeometryReader { g in
            let playable = g.size.height
            let compact = g.size.width < 560
            ZStack(alignment: .top) {
                Color.coast
                Ocean(studio: s).allowsHitTesting(false)
                // The labels stay native. The refractive contact, its centred
                // pitch and the ocean share one Metal frame and one clock.
                TimelineView(.animation(minimumInterval: 1 / 30)) { _ in
                    let notes = Array(s.hits.values) + Array(s.loop.sounding.values)
                    let pitches = Set(notes.map { Int($0.pitch.rounded()) })
                    let lanes = LaneSignal.read(s.keymap, notes)
                    HStack(spacing: 0) {
                        ForEach(0..<s.keymap.count, id: \.self) { i in
                            let midi = lanes[i].pitch
                            let chord = pitches.contains { $0 % 12 == midi % 12 }
                            let on = lanes[i].on
                            let edge = notes.filter { abs($0.x - s.keymap.center(i)) * g.size.width < 42 }
                            let hidePitch = edge.contains { (1 - $0.slide) * playable < 68 }
                            let hideKey = edge.contains { $0.slide * playable < 56 }
                            VStack(spacing: 0) {
                                Text(noteName(midi))
                                    .foregroundStyle(chord || on ? Color.sunlight : .white.opacity(0.90))
                                    .shadow(
                                        color: on ? .sunlight.opacity(0.65) : .black.opacity(0.85), radius: on ? 6 : 2
                                    )
                                    .overlay(alignment: .bottom) {
                                        let cents = Int((100 * lanes[i].bend).rounded())
                                        if cents != 0 || lanes[i].rocking {
                                            Text(
                                                cents == 0 && lanes[i].armed ? "PULL" : String(format: "%+d¢", cents)
                                            )
                                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                                            .foregroundStyle(.white).fixedSize().offset(y: 16)
                                        }
                                    }
                                    .opacity(hidePitch ? 0 : 1)
                                Spacer(minLength: 0)
                                KeyMark(Keymap.keys[i], active: on, size: compact ? 11 : 13.5)
                                    .opacity(hideKey ? 0 : 1)
                            }
                            .font(.system(size: compact ? 11 : 14, weight: .semibold, design: .rounded))
                            .padding(.vertical, compact ? 13 : 22).frame(maxWidth: .infinity)
                        }
                    }.frame(width: g.size.width, height: playable)
                }.allowsHitTesting(false)
                if let error = s.audioError {
                    Text(error).foregroundStyle(.white).padding(12).background(
                        Color.black.opacity(0.75), in: Capsule())
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    guard !s.capturing, drag.startLocation.y < playable else { return }
                    s.contact(
                        .mouse, x: unit(drag.location.x / g.size.width), y: unit(1 - drag.location.y / playable),
                        pressure: 0.63)
                }.onEnded { _ in s.end(.mouse) }
            )
            .clipShape(RoundedRectangle(cornerRadius: g.size.width * 0.041, style: .continuous))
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
                            ("↓   ↑", "Lower or raise master volume by four percentage points."),
                        ])
                    group(
                        "Touch and motion",
                        [
                            (
                                "Trackpad",
                                "Slide to change pitch. Move up to brighten a note. In Guided or Snap, hold the second click, then pull sideways to bend."
                            ),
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
                                "Q   W",
                                "In Perform, rest one finger lightly and tap Q. Press firmly and tap W. In Controls, these keys show calibration instructions."
                            ),
                            ("[   ]", "Decrease or increase sensitivity by five percentage points."),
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
                                "Open or close Discover. While it’s open, go back with ← and try another sound with →."
                            ),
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
                                "Set pan, octave and input above the water. Click a layer lamp to mute. Use the faders to mix."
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
                            ("P", "Play or stop. On an empty loop, load a demo. If armed, start recording."),
                            ("M", "Toggle the metronome."),
                            ("⌘Z", "Remove the last take."),
                            ("⌘E", "Export the loop as a stereo WAV."),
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
