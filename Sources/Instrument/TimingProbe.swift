import Foundation
import Resonator

/// A silent, live-device stress test. This uses the same performance queue,
/// gesture network, voice controls and source callback as the instrument.
enum TimingProbe {
    private static let fingers = 10
    private static let hz = 120.0
    private static let frameCount = 300
    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    static func run() throws {
        let output = Output()
        // Keep two independent mutes. The probe still computes every voice
        // and all the effects, but both the DSP master and app mixer are zero.
        var controls = rsDefaults()
        controls.master = 0
        rsSet(output.synth.ptr, controls)
        output.start(silent: true)
        if let error = output.error { throw failure(error) }
        pump(until: now + 0.25)

        print("Silent live output test • 10 synthetic fingers at 120 Hz • Halo, Drift and Tenor Sax")
        print("Gesture p95 covers dispatch, neural inference and command submission.")
        print(String(format: "Callback p95 measures the next render wait. Output includes %.3f ms peak protection.", output.protectionMS))
        print("Sensor acquisition and acoustic onset are outside the test.")
        try measure(output)
        if output.bufferFrames != 64 {
            if output.requestBuffer(64) {
                try measure(output)
            } else {
                print("The output did not accept a 64-frame buffer.")
            }
        }
    }

    private static func measure(_ output: Output) throws {
        let player = HandPipeline(output)
        var config = HandConfig()
        config.map.mode = .glide
        config.layers = [Layer(0, 0.34), Layer(4, 0.33), Layer(12, 0.33)]
        config.settings.enabled = true
        player.configure(config)
        defer {
            player.sync([])
            rsPanic(output.synth.ptr)
        }

        var complete = 0
        player.onFrame = { changes, active in
            guard active.count == fingers else { return }
            for change in changes where change.events.count == fingers {
                let sustained = change.events.allSatisfy { event in
                    event.kind != .off && event.hit.neural != nil
                        && event.hit.layers.filter(\.enabled).count == 3
                }
                if sustained { complete += 1 }
            }
        }

        let start = now
        for n in 0..<frameCount {
            pump(until: start + Double(n) / hz)
            let stamp = now
            let contacts = (0..<fingers).map { finger in
                contact(finger, elapsed: stamp - start, timestamp: stamp)
            }
            player.submit(contacts)
        }
        let elapsed = now - start
        pump(until: now + max(0.025, 2 * Double(output.bufferFrames) / max(output.sampleRate, 1)))

        let stats = rsRenderStats(output.synth.ptr)
        guard complete >= frameCount, let gesture = player.p95, let wait = output.callbackMS,
            stats.count > 0, stats.p95.isFinite, stats.p95 > 0
        else {
            throw failure("Incomplete run. Observed \(complete) full hand frames and \(stats.count) render samples.")
        }
        let period = 1_000 * Double(output.bufferFrames) / output.sampleRate
        let frameRate = Double(frameCount - 1) / elapsed
        print(String(
            format: "%.0f Hz • %d frames (%.2f ms) • 30 voices • %.1f hand frames/s",
            output.sampleRate, output.bufferFrames, period, frameRate))
        print(String(
            format: "  Gesture p95 %.3f ms • callback p95 %.3f ms • output estimate %.2f ms",
            gesture, wait, output.outputLatencyMS))
        print(String(
            format: "  DSP budget over %u renders • mean %.1f%% • p95 %.1f%% • peak %.1f%%",
            stats.count, stats.average * 100, stats.p95 * 100, stats.peak * 100))
        if stats.peak >= 1 { print("  At least one sampled render exceeded its buffer duration.") }
    }

    private static func contact(_ id: Int, elapsed: Double, timestamp: Double) -> PadFinger {
        let phase = Double(id) * 0.57
        let wave = elapsed * 4.3 + phase
        return PadFinger(
            id: id + 1,
            x: (Double(id) + 0.5) / Double(fingers) + 0.035 * sin(wave),
            y: 0.50 + 0.44 * cos(wave * 1.23),
            pressure: 0.54 + 0.36 * sin(wave * 1.9),
            area: 0.44 + 0.21 * sin(wave * 1.4),
            velocityX: 0.035 * 4.3 * cos(wave),
            velocityY: -0.44 * 4.3 * 1.23 * sin(wave * 1.23),
            deepPress: max(0, cos(wave * 0.84)),
            timestamp: timestamp)
    }

    private static func pump(until deadline: Double) {
        let remaining = deadline - now
        if remaining > 0 { RunLoop.main.run(until: Date(timeIntervalSinceNow: remaining)) }
    }

    private static func failure(_ message: String) -> NSError {
        NSError(domain: "InstruPad.Timing", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
