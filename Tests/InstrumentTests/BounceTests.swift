import AVFoundation
import XCTest

@testable import Instrument

final class BounceTests: XCTestCase {
    func testBundledAcousticPatchesLoad() {
        let synth = Synth(rate: 48_000)
        XCTAssertEqual(synth.instruments, [12, 13, 14, 15, 17])
    }

    func testDemoHasBalancedGesturesAndUsesAcousticExpression() {
        var active: [Int: [Layer]] = [:]
        var previous = 0.0
        var expressive = Set<Int>()
        for event in Bounce.demo {
            let hit = event.hit
            XCTAssertGreaterThanOrEqual(event.beat, previous)
            XCTAssertLessThan(event.beat, 16)
            previous = event.beat
            switch event.kind {
            case .on:
                XCTAssertFalse(hit.layers.isEmpty)
                XCTAssertNil(active.updateValue(hit.layers, forKey: hit.id))
            case .move:
                XCTAssertEqual(active[hit.id], hit.layers)
                expressive.formUnion(hit.layers.map(\.patch))
            case .off:
                XCTAssertEqual(active.removeValue(forKey: hit.id), hit.layers)
            }
        }
        XCTAssertTrue(active.isEmpty)
        XCTAssertTrue(expressive.isSuperset(of: [12, 13]))
    }

    func testExportIsOneAudibleStereoCycle() throws {
        let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: target) }
        let controls = Scene.library[0].parameters(bpm: 96, volume: 0.74)
        try Bounce.write(Bounce.demo, beats: 16, bpm: 96, parameters: controls, to: target)
        let file = try AVAudioFile(forReading: target)
        XCTAssertEqual(file.length, 480_000)
        XCTAssertEqual(file.fileFormat.sampleRate, 48_000)
        XCTAssertEqual(file.fileFormat.channelCount, 2)
        XCTAssertEqual(file.fileFormat.streamDescription.pointee.mBitsPerChannel, 24)
        let audio = try XCTUnwrap(
            AVAudioPCMBuffer(
                pcmFormat: file.processingFormat,
                frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: audio)
        let channels = try XCTUnwrap(audio.floatChannelData)
        for i in 0..<Int(file.fileFormat.channelCount) {
            let samples = UnsafeBufferPointer(start: channels[i], count: Int(audio.frameLength))
            let peak = samples.reduce(Float.zero) { max($0, abs($1)) }
            XCTAssertTrue(samples.allSatisfy(\.isFinite))
            XCTAssertGreaterThan(peak, 0.05)
            XCTAssertLessThan(peak, 1.0)
        }
    }
}
