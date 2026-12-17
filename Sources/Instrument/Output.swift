import AVFoundation
import Resonator

/// Owns the DSP state. The source node also retains this object for the whole render lifetime.
final class Synth {
    let ptr: OpaquePointer
    let instruments: Set<Int>
    let rate: Double

    init(rate: Double) {
        self.rate = rate
        ptr = rsCreate(rate)
        instruments = Acoustic.load(into: ptr)
    }
    deinit { rsDestroy(ptr) }
}

final class Output {
    let synth: Synth
    private let engine = AVAudioEngine()
    private let node: AVAudioSourceNode
    private let timing = AudioTiming()
    private var route = OutputPath()
    private(set) var preferredFrames = 128
    private var observer: NSObjectProtocol?
    private(set) var error: String?
    var onChange: (() -> Void)?

    var sampleRate: Double { route.sampleRate }
    var bufferFrames: Int { route.bufferFrames }
    var protectionMS: Double { Double(rsLatencyFrames(synth.ptr)) * 1_000 / synth.rate }
    var outputLatencyMS: Double { route.latencyMS + protectionMS }
    var callbackMS: Double? { timing.callbackMS }

    /// Safe from both the keyboard/UI producer and the touch performance queue.
    func markGesture() { timing.markGesture() }

    init() {
        // Match the native clock on launch to avoid a sample rate converter
        // on the live path. The mixer can still adapt to route changes.
        let native = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let rate = (8_000...384_000).contains(native) ? native : 48_000
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let synth = Synth(rate: rate)
        self.synth = synth
        node = AVAudioSourceNode(format: format) { [timing] _, _, frames, buffers in
            timing.beginCallback()
            let stereo = UnsafeMutableAudioBufferListPointer(buffers)
            guard stereo.count == 2,
                let left = stereo[0].mData, let right = stereo[1].mData
            else {
                return kAudio_ParamError
            }
            rsRender(
                synth.ptr, left.assumingMemoryBound(to: Float.self),
                right.assumingMemoryBound(to: Float.self), Int32(frames))
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in self?.activate() }
    }

    /// Restore only a previously accepted size, before starting this client.
    func restoreBuffer(_ frames: Int?) {
        guard !engine.isRunning, let frames, [64, 128, 256, 512].contains(frames) else { return }
        preferredFrames = frames
    }

    /// A silent probe still renders the synth and exercises the real device
    /// callback. Muting only this engine's mixer survives buffer and route changes.
    func start(silent: Bool = false) {
        engine.mainMixerNode.outputVolume = silent ? 0 : 1
        activate()
    }

    private func activate() {
        defer { onChange?() }
        do {
            let output = engine.outputNode
            let format = output.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                error = "No audio output. Connect speakers or headphones."
                route = OutputPath()
                timing.reset()
                return
            }
            if !engine.isRunning {
                timing.reset()
                let previous = OutputPath.read(output).bufferFrames
                let changed =
                    previous > 0 && previous != preferredFrames
                    && OutputPath.setBuffer(preferredFrames, on: output)
                do {
                    engine.prepare()
                    try engine.start()
                } catch {
                    // Some drivers accept a short period but fail on start.
                    guard changed, OutputPath.setBuffer(previous, on: output) else { throw error }
                    engine.prepare()
                    try engine.start()
                }
            }
            route = OutputPath.read(output)
            error = nil
        } catch {
            route = OutputPath()
            self.error = error.localizedDescription
        }
    }

    /// Call on the main thread after a deliberate user choice. Verify what
    /// the driver actually accepted instead of assuming the requested period.
    @discardableResult
    func requestBuffer(_ frames: Int) -> Bool {
        guard [64, 128, 256, 512].contains(frames) else { return false }
        let previous = preferredFrames
        preferredFrames = frames
        if engine.isRunning && frames == bufferFrames { return true }
        if engine.isRunning { engine.stop() }
        activate()
        if engine.isRunning && bufferFrames == frames { return true }
        preferredFrames = previous
        return false
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        engine.stop()
    }
}
