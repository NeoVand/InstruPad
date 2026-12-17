import Foundation
import Gesture
import Metal

struct VoicePalette: Codable, Equatable, Sendable {
    var soft, firm: SIMD3<Float>
    var signature: [Double] = []

    func conditioning(pressure: Double) -> SIMD3<Float> {
        let t = Float(unit((pressure - 0.18) / 0.67))
        return soft + (firm - soft) * (t * t * (3 - 2 * t))
    }
}

/// A background survey of the neural controls. Never called from the
/// gesture queue or audio render callback. The live network stays scalar.
struct TimbreBank {
    static func build(useMetal: Bool = true) -> [VoicePalette] {
        analyze(useMetal: useMetal).palettes
    }

    static func analyze(useMetal: Bool = true) -> (palettes: [VoicePalette], usedMetal: Bool) {
        // Five training anchors, ten pairwise blends and two interior points.
        // Span every soft/firm pairing except identical endpoints.
        let profiles: [SIMD3<Float>] = TouchProfile.allCases.map {
            let c = $0.conditioning
            return SIMD3(Float(c.0), Float(c.1), Float(c.2))
        }
        var points = profiles
        for i in profiles.indices {
            for j in 0..<i { points.append((profiles[i] + profiles[j]) * 0.5) }
        }
        points.append((profiles[1] + profiles[2] + profiles[3]) / 3)
        points.append((profiles[1] + profiles[2] + profiles[4]) / 3)
        var palettes = [VoicePalette]()
        var inputs = [Float]()
        inputs.reserveCapacity(256 * 16 * 28)
        for i in 0..<16 {
            for j in points.indices where i != j {
                let palette = VoicePalette(soft: points[i], firm: points[j])
                palettes.append(palette)
                for probe in 0..<16 { appendProbe(probe, palette, to: &inputs) }
            }
        }
        let gpu = useMetal ? metal(inputs) : nil
        let outputs = gpu ?? cpu(inputs)
        for i in palettes.indices {
            palettes[i].signature = describe(outputs, start: i * 16 * 15)
        }
        return (palettes, gpu != nil)
    }

    /// Four pressure levels at two registers, each held still and stroked.
    /// Match the 28 feature slots in GestureModel, including neutral deltas.
    private static func appendProbe(_ n: Int, _ palette: VoicePalette, to inputs: inout [Float]) {
        let pressure: Float = [0.18, 0.39, 0.64, 0.85][n / 4]
        let high = n & 2 != 0
        let speed: Float = n & 1 == 0 ? 0 : 0.68
        let c = palette.conditioning(pressure: Double(pressure))
        inputs += [
            high ? 0.77 : 0.26, high ? 0.64 : 0.43, pressure, 0.1 + pressure * 0.6, 0, speed,
            0.5 + speed * 0.5, 0.5, 0.5, 0.5, pressure, speed, 0, 0.64, 0, 0, 0, 0, 0.5,
            pressure, 0, c.x, c.y, c.z, max(0, pressure - 0.34), 0, 0.5, 0,
        ]
    }

    /// Normalized centroid, odd overtone fraction, air, stereo width, focus,
    /// and the change in centroid from the softest to the firmest probes.
    private static func describe(_ output: [Float], start: Int) -> [Double] {
        var result = [Double](repeating: 0, count: 6)
        for n in 0..<16 {
            let offset = start + n * 15
            var sum = 0.0
            var centroid = 0.0
            var odd = 0.0
            var overtones = 0.0
            for harmonic in 0..<8 {
                let amplitude = Double(output[offset + 7 + harmonic])
                centroid += amplitude * Double(harmonic)
                sum += amplitude
                if harmonic > 0 {
                    overtones += amplitude
                    if harmonic.isMultiple(of: 2) { odd += amplitude }
                }
            }
            centroid /= max(1e-8, sum * 7)
            result[0] += centroid / 16
            result[1] += odd / max(1e-8, overtones) / 16
            result[2] += Double(output[offset + 3]) / 16
            result[3] += Double(output[offset + 4]) / 16
            result[4] += Double(output[offset + 1]) / 16
            if n < 4 { result[5] -= centroid / 4 }
            if n >= 12 { result[5] += centroid / 4 }
        }
        result[5] = unit(0.5 + result[5])
        return result
    }

    private static func cpu(_ input: [Float]) -> [Float] {
        let count = input.count / 28
        var output = [Float](repeating: 0, count: count * 15)
        input.withUnsafeBufferPointer { x in
            output.withUnsafeMutableBufferPointer { y in
                for i in 0..<count { gestureInfer(x.baseAddress! + i * 28, y.baseAddress! + i * 15) }
            }
        }
        return output
    }

    private static func metal(_ input: [Float]) -> [Float]? {
        let url =
            Bundle.main.url(forResource: "Gesture", withExtension: "metal")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Tools/Neural/MetalStudy/Gesture.metal")
        let count = input.count / 28
        let bytes = MemoryLayout<Float>.stride
        guard let device = MTLCreateSystemDefaultDevice(),
            let source = try? String(contentsOf: url, encoding: .utf8),
            let library = try? device.makeLibrary(source: source, options: nil),
            let function = library.makeFunction(name: "predict"),
            let pipeline = try? device.makeComputePipelineState(function: function),
            pipeline.threadExecutionWidth == 32, pipeline.maxTotalThreadsPerThreadgroup >= 128,
            let features = device.makeBuffer(bytes: input, length: input.count * bytes, options: .storageModeShared),
            let weights = device.makeBuffer(length: Int(GestureWeightCount) * bytes, options: .storageModeShared),
            let output = device.makeBuffer(length: count * 15 * bytes, options: .storageModeShared),
            let queue = device.makeCommandQueue(), let command = queue.makeCommandBuffer(),
            let encoder = command.makeComputeCommandEncoder()
        else { return nil }
        gesturePackWeights(weights.contents().assumingMemoryBound(to: Float.self))
        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(features, offset: 0, index: 0)
        encoder.setBuffer(weights, offset: 0, index: 1)
        encoder.setBuffer(output, offset: 0, index: 2)
        encoder.dispatchThreadgroups(
            MTLSize(width: count / 4, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: 128, height: 1, depth: 1))
        encoder.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        guard command.status == .completed else { return nil }
        let values = UnsafeBufferPointer(
            start: output.contents().assumingMemoryBound(to: Float.self), count: count * 15)
        return values.allSatisfy { (0...1).contains($0) } ? Array(values) : nil
    }
}
