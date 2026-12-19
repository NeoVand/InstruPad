import AVFoundation
import Resonator

enum Bounce {
    /// Render on a private engine. Schedule gestures at exact sample offsets
    /// and let the previous pass feed tails and echoes across the downbeat.
    static func write(
        _ events: [BeatEvent], beats: Int, bpm: Int,
        parameters: RSControls, to url: URL
    ) throws {
        let rate = 48_000.0
        let perBeat = rate * 60 / Double(bpm)
        let length = (Double(beats) * perBeat).rounded()
        guard bpm > 0, beats > 0, length > 1, length <= Double(Int32.max),
            let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(length)),
            let channels = buffer.floatChannelData
        else { throw CocoaError(.fileWriteUnknown) }
        let frames = Int(length)
        buffer.frameLength = buffer.frameCapacity
        let synth = Synth(rate: rate)
        var controls = parameters
        controls.bpm = Float(bpm)
        rsSet(synth.ptr, controls)

        func pass() {
            // Restart shared modulation with the notes. Leave echoes and
            // release tails from the warm-up pass intact.
            rsGrid(synth.ptr, 0)
            var cursor = 0
            func render(to end: Int) {
                guard end > cursor else { return }
                rsRender(synth.ptr, channels[0] + cursor, channels[1] + cursor, Int32(end - cursor))
                cursor = end
            }
            for event in events where event.beat.isFinite {
                let beat = max(0, min(Double(beats), event.beat))
                render(to: Int((beat * perBeat).rounded()))
                perform(event, on: synth.ptr)
            }
            render(to: frames)
        }

        pass()
        // A free-running oscillator may have a different phase on each pass.
        // Match the final 40 ms to the exact audio that precedes frame zero.
        let fade = min(1_920, frames)
        let offset = frames - fade
        let tail = (0..<2).map { Array(UnsafeBufferPointer(start: channels[$0] + offset, count: fade)) }
        pass()
        for i in 0..<fade {
            let mix = 0.5 - 0.5 * cos(Float.pi * Float(i) / Float(fade - 1))
            for channel in 0..<2 {
                let x = channels[channel][offset + i]
                channels[channel][offset + i] = x + mix * (tail[channel][i] - x)
            }
        }
        // The two passes already provide a continuous loop. Rotate that
        // loop to compensate for the guard's delay without adding silence
        // or trimming the last note when a take is dropped into a DAW.
        let delay = Int(rsLatencyFrames(synth.ptr)) % frames
        if delay > 0 {
            for channel in 0..<2 {
                let data = channels[channel]
                let head = Array(UnsafeBufferPointer(start: data, count: delay))
                memmove(data, data + delay, (frames - delay) * MemoryLayout<Float>.stride)
                for i in 0..<delay { data[frames - delay + i] = head[i] }
            }
        }

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 24,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ]
        // Finish the WAV header before replacing an existing bounce.
        let files = FileManager.default
        let temporary = files.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? files.removeItem(at: temporary) }
        try autoreleasepool {
            let file = try AVAudioFile(forWriting: temporary, settings: settings)
            try file.write(from: buffer)
            if #available(macOS 15, *) { file.close() }
        }
        try Data(contentsOf: temporary, options: .mappedIfSafe).write(to: url, options: .atomic)
    }

    /// Four bars in D. The pad and bass play a syncopated turnaround under
    /// the saxophone call and violin answer. The loop stores actual gestures,
    /// so it responds to the same tempo and effect controls as a live take.
    static var demo: [BeatEvent] {
        var notes: [BeatEvent] = []
        var nextID = 100
        let map = Keymap()
        func position(_ pitch: Double) -> Double {
            let note = pitch < 50 ? pitch + 12 : pitch
            return unit((note - 50) / 24) * (map.center(10) - map.center(0)) + map.center(0)
        }

        func play(
            _ beat: Double, _ key: Int, _ duration: Double, _ layers: [Layer],
            _ force: Double, _ velocity: Double = 0.73, scoop: Double? = nil,
            glide: (beat: Double, semitones: Double)? = nil
        ) {
            let id = nextID
            nextID += 1
            let points = scoop == nil ? 1 : max(4, Int(duration * 32))
            for step in 0...points {
                let t = Double(step) / Double(points)
                var pitch = Double(key)
                var pressure = force
                var slide = 0.54
                if let scoop {
                    let elapsed = duration * t
                    pitch -= scoop * exp(-elapsed * 15)
                    if let glide {
                        let rise = unit((elapsed - glide.beat) / 0.16 + 0.5)
                        pitch += glide.semitones * rise * rise * (3 - 2 * rise)
                    }
                    pitch -= max(0, t - 0.86) * 0.64
                    let swell = sin(.pi * pow(t, 0.82))
                    pressure = force * (0.68 + 0.32 * swell - 0.29 * t * t * t)
                    slide = 0.35 + 0.32 * swell
                }
                let hit = Hit(
                    id: id, pitch: pitch, velocity: velocity, pressure: pressure,
                    slide: slide, x: position(pitch), layers: layers, input: layers.count == 3 ? .chords : .keys)
                let kind: BeatEvent.Kind = step == 0 ? .on : (step == points ? .off : .move)
                notes.append(BeatEvent(beat: beat + duration * t, kind: kind, hit: hit))
            }
        }

        let keys = Scene.library[0].layers.map { original -> Layer in
            var part = original
            part.gain *= (part.patch == 0 ? 0.46 : 0.55)
            if part.patch == 2 { part.pan = -0.24 }
            if part.patch == 0 { part.pan = 0.22 }
            return part
        }
        let chimes = [Layer(10, 0.24, pan: 0.41), Layer(3, 0.17, pan: -0.43)]
        let bass = [Layer(8, 0.57)]
        let sax = [Layer(12, 0.63, pan: -0.13)]
        let violin = [Layer(13, 0.40, pan: 0.32)]

        // Dmaj9, Gmaj9, Bm11, A13sus resolving to A13.
        let voicings = [[54, 57, 61, 64], [54, 59, 62, 69], [54, 57, 62, 64], [55, 59, 62, 66]]
        for (bar, chord) in voicings.enumerated() {
            let down = Double(bar * 4)
            for (i, note) in chord.enumerated() {
                play(down + Double(i) * 0.029, note, 1.42, keys, bar == 1 ? 0.37 : 0.42, 0.73)
            }
            play(down + 1.56, chord[2], 0.37, keys, 0.39, 0.53)
            play(down + 2.04, chord[1], 0.38, keys, 0.42, 0.55)
            for (i, note) in chord.dropFirst().enumerated() {
                play(
                    down + 2.54 + Double(i) * 0.021, bar == 3 && note == 62 ? 61 : note,
                    0.91, keys, bar == 3 ? 0.47 : 0.39, 0.66)
            }
            play(down + 0.79, chord[1] + 12, 0.29, chimes, 0.39)
            play(down + 1.30, (bar == 1 ? 76 : chord[3] + 12), 0.43, chimes, 0.52)
            play(down + 1.82, chord[1] + 12, 0.31, chimes, 0.38)
            if bar.isMultiple(of: 2) { play(down + 2.31, chord[0] + 12, 0.34, chimes, 0.46) }
            play(down + 3.03, chord[1] + 12, 0.52, chimes, 0.54)
            play(down + (bar == 3 ? 3.78 : 3.54), chord[0] + 12, 0.20, chimes, 0.40)
            play(down, [38, 43, 35, 33][bar], 1.30, bass, 0.68)
            play(down + 1.52, [45, 38, 42, 40][bar], 0.38, bass, 0.46)
            play(down + 2.51, [50, 43, 47, 45][bar], 0.75, bass, 0.56)
            play(down + 3.56, [42, 37, 35, 37][bar], 0.31, bass, 0.45)
        }

        play(0.51, 69, 1.12, sax, 0.67, scoop: 0.34, glide: (0.49, 2))
        play(1.76, 66, 0.29, sax, 0.59, scoop: -0.09)
        play(2.11, 64, 0.25, sax, 0.47, scoop: 0.12)
        play(2.49, 62, 1.44, sax, 0.65, scoop: 0.42, glide: (0.99, -1))
        play(4.01, 59, 0.95, sax, 0.64, scoop: 0.33)
        play(5.22, 62, 0.24, sax, 0.49, scoop: 0.17)
        play(5.51, 66, 1.64, sax, 0.74, scoop: 1.6)

        play(7.02, 69, 0.87, violin, 0.66, scoop: 0.26, glide: (0.50, 2))
        play(7.98, 74, 1.34, violin, 0.74, scoop: 0.64)
        play(9.51, 76, 0.43, violin, 0.67, scoop: 0.03)
        play(9.98, 78, 1.22, violin, 0.69, scoop: 1.15)
        play(11.53, 76, 0.38, violin, 0.63, scoop: -0.08)
        play(12.02, 74, 2.30, violin, 0.65, scoop: -0.10, glide: (1.50, -1))
        play(14.55, 71, 0.38, violin, 0.50, scoop: -0.02)
        play(15.02, 69, 0.80, violin, 0.58, scoop: 0.16)
        play(11.52, 54, 0.31, sax, 0.51, scoop: 0.12)
        play(12.02, 57, 0.40, sax, 0.54, scoop: 0.22)
        play(12.54, 59, 0.78, sax, 0.66, scoop: 0.20)
        play(13.54, 57, 0.67, sax, 0.52, scoop: -0.02)
        play(14.52, 64, 0.39, sax, 0.54, scoop: 0.26)
        play(15.02, 61, 0.92, sax, 0.63, scoop: 0.11, glide: (0.53, 1))
        return notes.sorted { $0.beat < $1.beat }
    }
}
