import AVFoundation
import Combine
import Resonator

/// Listen once without borrowing the live transport, its voices or MIDI.
@MainActor final class SongAudio: ObservableObject {
    @Published private(set) var progress: Double = 0
    @Published private(set) var preparing = false
    @Published private(set) var playing = false
    @Published private(set) var error: String?

    private let renderer: Renderer
    private let makePlayer: (Data) throws -> Player
    private var player: Player?
    private var task: Task<Void, Never>?

    init(renderer: Renderer = .shared, makePlayer: @escaping (Data) throws -> Player = { try AVAudioPlayer(data: $0) }) {
        self.renderer = renderer
        self.makePlayer = makePlayer
    }

    deinit {
        task?.cancel()
        player?.stop()
    }

    func play(_ performance: PerformanceFile) {
        stop()
        preparing = true
        task = Task { [weak self, renderer, makePlayer] in
            do {
                let audio = try await renderer.wave(performance)
                try Task.checkCancellation()
                let output = try makePlayer(audio)
                let duration = output.duration
                output.numberOfLoops = 0
                output.volume = 0
                guard duration > 0, output.play() else { throw Failure.unavailable }
                // A bounce wraps its tails into the downbeat. Soften just
                // the two exposed edges of this one-pass audition.
                output.setVolume(1, fadeDuration: 0.008)
                self?.player = output
                self?.preparing = false
                self?.playing = true
                var fading = false
                while output.isPlaying {
                    let elapsed = output.currentTime
                    self?.progress = unit(elapsed / duration)
                    if !fading, duration - elapsed < 0.10 {
                        fading = true
                        output.setVolume(0, fadeDuration: max(0, duration - elapsed))
                    }
                    try await Task.sleep(for: .milliseconds(33))
                }
                try Task.checkCancellation()
                self?.progress = 1
            } catch {
                guard !Task.isCancelled else { return }
                self?.error = "Couldn’t play this preview. Try again."
            }
            self?.player = nil
            self?.preparing = false
            self?.playing = false
            self?.task = nil
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        player?.stop()
        player = nil
        preparing = false
        playing = false
        progress = 0
        error = nil
    }

    private enum Failure: Error { case unavailable }

    /// Serial off-main rendering keeps rapid selections from starting
    /// several heavy bounces. A superseded result never reaches the speaker.
    actor Renderer {
        static let shared = Renderer()
        private let folder: URL
        init(folder: URL = FileManager.default.temporaryDirectory) { self.folder = folder }

        func wave(_ song: PerformanceFile) throws -> Data {
            try Task.checkCancellation()
            let events = try score(song)
            try Task.checkCancellation()
            guard !events.isEmpty else { throw Failure.unavailable }
            // The file already contains the player's chosen master level.
            // Apply it once here, with no gain normalization after rendering.
            var controls = song.scene.parameters(bpm: song.bpm, volume: unit(song.master))
            controls.chords = Float(song.chords)
            controls.duet = Float(song.flow.mix)
            if song.echoBypassed { controls.delay = 0 }
            let url = folder.appendingPathComponent(UUID().uuidString + ".wav")
            defer { try? FileManager.default.removeItem(at: url) }
            try Bounce.write(events, beats: song.bars * 4, bpm: song.bpm, parameters: controls, to: url)
            try Task.checkCancellation()
            return try Data(contentsOf: url)
        }

        // Resolve take IDs, mixer edits, key changes and solos exactly like
        // Export. Release this private transport before allocating the sampler.
        private func score(_ song: PerformanceFile) throws -> [BeatEvent] {
            guard let ptr = rsCreate(48_000) else { throw Failure.unavailable }
            defer { rsDestroy(ptr) }
            let loop = Looper(ptr: ptr)
            loop.tremoloBypassed = song.neural.tremoloBypassed
            loop.revoice(song.map)
            loop.load(song.takes, persist: false, instruments: song.instruments)
            return loop.score
        }
    }

    protocol Player: AnyObject {
        var duration: TimeInterval { get }
        var currentTime: TimeInterval { get }
        var numberOfLoops: Int { get set }
        var volume: Float { get set }
        var isPlaying: Bool { get }
        func play() -> Bool
        func stop()
        func setVolume(_ volume: Float, fadeDuration: TimeInterval)
    }
}

extension AVAudioPlayer: SongAudio.Player {}
