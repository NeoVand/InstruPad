import AVFoundation
import OSLog
import Resonator

enum Acoustic {
    private struct Region: Decodable {
        let patch: Int32
        let root: Float
        let loopStart: Int32
        let loopEnd: Int32

        func install(from folder: URL, into synth: OpaquePointer) throws -> Bool {
            let url = folder.appendingPathComponent("\(patch)-\(Int(root.rounded())).wav")
            let file = try AVAudioFile(forReading: url)
            let format = file.processingFormat
            guard format.channelCount == 1, file.length > loopEnd, loopStart > 0,
                loopStart < loopEnd, file.length < 480_000,
                let audio = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length))
            else { return false }
            try file.read(into: audio)
            guard let data = audio.floatChannelData?[0] else { return false }
            return rsAddSample(
                synth, patch, root, format.sampleRate, data,
                Int32(audio.frameLength), 0, loopStart, loopEnd)
        }
    }

    /// Call once before starting the engine. The sampler copies each region.
    static func load(into synth: OpaquePointer) -> Set<Int> {
        let bundle = Bundle.main
        let folder: URL
        if bundle.bundleURL.pathExtension == "app", let resources = bundle.resourceURL {
            folder = resources.appendingPathComponent("Samples")
        } else {
            // Unbundled SwiftPM builds and tests run directly from the checkout.
            folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Assets/Samples")
        }

        let log = Logger(subsystem: "InstruPad", category: "Sampler")
        var loaded = Set<Int>()
        do {
            let data = try Data(contentsOf: folder.appendingPathComponent("regions.json"))
            let regions = try JSONDecoder().decode([Region].self, from: data)
            for region in regions {
                guard (try? region.install(from: folder, into: synth)) == true else {
                    log.error("Missing or invalid sample for patch \(region.patch), MIDI \(region.root)")
                    continue
                }
                // 16 and 17 are the forte layers of 12 and 13.
                if region.patch < 16 { loaded.insert(Int(region.patch)) }
            }
        } catch {
            log.error("Failed to load the acoustic bank. \(error.localizedDescription)")
        }
        return loaded
    }
}
