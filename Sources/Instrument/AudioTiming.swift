import AVFoundation
import CoreAudio
import Resonator

/// The render thread only acknowledges the marks published since its last call.
/// Aggregation and host-clock conversion happen on the diagnostics reader.
final class AudioTiming: @unchecked Sendable {
    private let handle: OpaquePointer = rsTimingCreate()

    deinit { rsTimingDestroy(handle) }

    func markGesture(at tick: UInt64 = 0) { rsTimingMark(handle, tick) }
    func beginCallback(at tick: UInt64 = 0) { rsTimingCallback(handle, tick) }
    func reset() { rsTimingReset(handle) }

    /// Nearest-rank p95 of up to 256 completed waits, excluding rendering and device I/O.
    var callbackMS: Double? {
        let ticks = rsTimingP95(handle)
        guard ticks >= 0 else { return nil }
        return Double(AudioConvertHostTimeToNanos(UInt64(ticks))) / 1_000_000
    }
}

/// A snapshot of the active output route. All Core Audio queries run outside
/// the audio callback, when the engine starts or its configuration changes.
struct OutputPath {
    var sampleRate = 0.0
    var bufferFrames = 0
    var safetyFrames = 0
    var deviceFrames = 0
    var streamFrames = 0
    var presentationSeconds = 0.0

    var latencyMS: Double {
        guard sampleRate > 0 else { return 0 }
        // Some drivers include the stream in presentationLatency, others
        // report only the device. Never count either latency twice.
        let hardware = max(presentationSeconds, Double(deviceFrames + streamFrames) / sampleRate)
        return 1_000 * (hardware + Double(bufferFrames + safetyFrames) / sampleRate)
    }

    static func read(_ output: AVAudioOutputNode) -> OutputPath {
        let device = output.auAudioUnit.deviceID
        let scope = kAudioObjectPropertyScopeOutput
        let stream = firstStream(device)
        return OutputPath(
            sampleRate: output.outputFormat(forBus: 0).sampleRate,
            bufferFrames: frames(device, kAudioDevicePropertyBufferFrameSize),
            safetyFrames: frames(device, kAudioDevicePropertySafetyOffset, scope),
            deviceFrames: frames(device, kAudioDevicePropertyLatency, scope),
            streamFrames: stream.map { frames($0, kAudioStreamPropertyLatency) } ?? 0,
            presentationSeconds: output.presentationLatency)
    }

    private static func frames(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
        _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var count: UInt32 = 0
        var size = UInt32(MemoryLayout.size(ofValue: count))
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &count) == noErr else { return 0 }
        return Int(count)
    }

    private static func firstStream(_ device: AudioObjectID) -> AudioStreamID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr else { return nil }
        let stride = MemoryLayout<AudioStreamID>.stride
        guard size > 0, Int(size) % stride == 0 else { return nil }
        var streams = [AudioStreamID](repeating: 0, count: Int(size) / stride)
        let status = streams.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(device, &address, 0, nil, &size, $0.baseAddress!)
        }
        return status == noErr && size > 0 ? streams.first : nil
    }

    /// Request the I/O period for this process's HAL client, using its own
    /// output unit. No default-device, nominal-rate or system preference writes.
    /// Apple TN2321, listing 3. A driver may reject or round the requested size.
    static func setBuffer(_ frames: Int, on output: AVAudioOutputNode) -> Bool {
        guard let unit = output.audioUnit else { return false }
        var range = AudioValueRange()
        var size = UInt32(MemoryLayout.size(ofValue: range))
        guard AudioUnitGetProperty(
            unit, kAudioDevicePropertyBufferFrameSizeRange, kAudioUnitScope_Global, 0, &range, &size
        ) == noErr, range.mMinimum <= Double(frames), Double(frames) <= range.mMaximum else { return false }
        var requested = UInt32(frames)
        let bytes = UInt32(MemoryLayout.size(ofValue: requested))
        return AudioUnitSetProperty(
            unit, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0, &requested, bytes
        ) == noErr
    }
}
