import SwiftUI

/// The in-sheet player owns neither the live engine nor the user's loop.
/// Only the explicit Open Copy confirmation can change a session.
struct SongBook: View {
    let s: Studio
    @Binding var show: Bool
    let directory: URL?
    @State private var song: Song = .backshore
    @State private var backing = false
    @State private var source: PerformanceFile?
    @State private var failed = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Etch("Play along", 11).foregroundStyle(Color.moss).padding(.leading, 15)
                ForEach(Song.allCases, id: \.self) { item in
                    Button {
                        guard item != song else { return }
                        source = nil
                        failed = false
                        song = item
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: item.symbol).frame(width: 21)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).fontWeight(.semibold)
                                Text(item.technique).font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(Color.muted)
                            }
                            Spacer(minLength: 0)
                        }.lineLimit(1).padding(.horizontal, 13).frame(height: 54)
                    }.buttonStyle(HardwareKey(lit: item == song, subtle: true))
                        .accessibilityAddTraits(item == song ? .isSelected : [])
                }
            }.frame(width: 188).padding(.horizontal, 12)
            Groove(vertical: true)
            Group {
                if let source {
                    SongPage(s: s, show: $show, song: song, source: source, backing: $backing).id(song)
                } else if failed {
                    Text("Couldn’t load \(song.title). Check the Songs folder in the app bundle.")
                        .foregroundStyle(Color.muted)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 22).padding(.vertical, 20)
        }
        .task(id: song) {
            let choice = song
            let folder = directory
            let loaded = await Task.detached(priority: .userInitiated) { try? choice.read(in: folder) }.value
            guard !Task.isCancelled, choice == song else { return }
            source = loaded
            failed = loaded == nil
        }
    }
}

struct SongPage: View {
    let s: Studio
    @Binding var show: Bool
    let song: Song
    let source: PerformanceFile
    @Binding var backing: Bool
    @State private var confirm = false
    @State private var failed = false
    // Only SongTransport observes playback ticks. Rebuilding the practice
    // score for every playhead update would walk thousands of contacts.
    @State private var audio = SongAudio()

    private var available: Bool { s.canTransfer && s.mayPlayLesson }
    private var muteLead: Int? { backing ? song.lead : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(song.title).font(.system(size: 24, weight: .semibold, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text(source.scene.name).foregroundStyle(Color.skyBlue)
            }
            HStack {
                Text("\(pitchNames[source.map.root]) \(source.map.scale.rawValue)")
                Spacer()
                Text("\(source.bars) bars    ·    \(source.bpm) BPM").monospacedDigit()
            }.foregroundStyle(Color.muted)
            if let mix = try? source.forPractice(volume: s.volume, curve: s.pressureCurve, muteLead: muteLead) {
                SongTransport(mix: mix, available: available, backing: $backing, audio: audio)
            }
            Spacer(minLength: 0)
            Etch("Take the melody", 11).foregroundStyle(Color.moss)
            Text(song.exercise).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: 14) {
                Text(hint).font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(available && !failed ? Color.muted : Color.apricot)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button {
                    audio.stop()
                    confirm = true
                } label: {
                    Label("Open copy…", systemImage: "square.on.square").frame(width: 133, height: 36)
                }.buttonStyle(HardwareKey(lit: true)).disabled(!available)
            }
        }
        .onDisappear { audio.stop() }
        .onChange(of: available) { if !available { audio.stop() } }
        .onChange(of: s.volume) { audio.stop() }
        .alert("Open a copy of \(song.title)?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) {}
            Button("Open Copy") {
                do {
                    try s.openSong(source, muteLead: muteLead)
                    show = false
                } catch { failed = true }
            }.disabled(!available)
        } message: {
            let swap = s.previousPerformance == nil ? "" : " This replaces the previous swap copy."
            Text("This replaces your setup and takes, keeping your volume and pressure curve.\(swap)\n\nTo return, choose File → Swap with Previous Performance before opening another song or quitting.")
        }
    }

    private var hint: String {
        if !s.mayAudition { return "Finish recording or disarm the loop first." }
        if s.loop.playing { return "Pause the loop to preview or open a song." }
        if !available { return "Finish the file transfer first." }
        if failed { return "Couldn’t open the song. Try again." }
        if s.volume == 0 { return "Master is down. Raise it to hear the song." }
        if s.loop.followsClock { return "After opening, start playback from your MIDI clock." }
        return backing ? "Open with the melody muted. Press P, then Return to play along."
                       : "Choose Backing to mute the lead. Open a copy to play along."
    }
}

private struct SongTransport: View {
    let mix: PerformanceFile
    let available: Bool
    @Binding var backing: Bool
    @ObservedObject var audio: SongAudio

    var body: some View {
        let active = audio.preparing || audio.playing
        SongRoll(performance: mix, progress: audio.progress)
            .id(backing)
        HStack(spacing: 6) {
            Button {
                if active { audio.stop() }
                else if available { audio.play(mix) }
            } label: {
                Label(audio.preparing ? "Render…" : audio.playing ? "Stop" : "Listen",
                      systemImage: active ? "stop.fill" : "play.fill").frame(width: 103, height: 33)
            }.buttonStyle(HardwareKey(lit: active)).disabled(!active && !available)
                .help(audio.preparing ? "Cancel rendering" : audio.playing ? "Stop this preview" : "Listen to one pass")
            Spacer()
            ForEach([false, true], id: \.self) { mode in
                Button {
                    guard backing != mode else { return }
                    audio.stop()
                    backing = mode
                } label: {
                    Text(mode ? "Backing" : "Full mix").frame(width: 87, height: 33)
                }.buttonStyle(HardwareKey(lit: mode == backing, subtle: true))
                    .accessibilityAddTraits(mode == backing ? .isSelected : [])
            }
        }
        if let error = audio.error {
            Text(error).foregroundStyle(Color.apricot).font(.callout).lineLimit(2)
        }
    }
}
