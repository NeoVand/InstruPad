import CoreML
import Foundation

/// Serialize only the dense layers and activations used here in Apple's
/// NeuralNetwork protobuf format. No model converter or Python dependency.
private enum Export {
    static func varint(_ n: Int) -> Data {
        var v = n
        var data = Data()
        while v >= 128 {
            data.append(UInt8(v & 127) | 128)
            v >>= 7
        }
        data.append(UInt8(v))
        return data
    }
    static func number(_ tag: Int, _ n: Int) -> Data { varint(tag * 8) + varint(n) }
    static func field(_ tag: Int, _ d: Data) -> Data { varint(tag * 8 + 2) + varint(d.count) + d }
    static func name(_ tag: Int, _ text: String) -> Data { field(tag, Data(text.utf8)) }
    static func array(_ label: String, _ length: Int) -> Data {
        name(1, label) + field(3, field(5, number(1, length) + number(2, 65568)))
    }
    static func layer(_ input: String, _ output: String, _ type: Int, _ params: Data) -> Data {
        let spec = name(1, output) + name(2, input) + name(3, output)
        return field(1, spec + field(type, params))
    }
    static func weights(_ values: [Float]) -> Data {
        field(1, values.withUnsafeBytes { Data($0) })
    }
    static func model() -> Data {
        var packed = [Float](repeating: 0, count: 3967)
        gestureStudyPack(&packed)
        let widths = [28, 48, 40, 15]
        var offset = 0
        var network = Data()
        var input = "input"
        for i in 0..<3 {
            let n = widths[i]
            let m = widths[i + 1]
            let w = (0..<n * m).map { packed[offset + ($0 % n) * m + $0 / n] }
            offset += n * m
            let b = Array(packed[offset..<offset + m])
            offset += m
            var params = number(1, n) + number(2, m) + number(10, 1)
            params += field(20, weights(w)) + field(21, weights(b))
            let dense = "dense\(i)"
            let output = i == 2 ? "result" : "hidden\(i)"
            network += layer(input, dense, 140, params)
            network += layer(dense, output, 130, field(i == 2 ? 40 : 30, Data()))
            input = output
        }
        let io = field(1, array("input", 28)) + field(10, array("result", 15))
        return number(1, 1) + field(2, io) + field(500, network)
    }
}

@main struct Study {
    static func main() async throws {
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        try Export.model().write(to: url)
        let compiled = try await MLModel.compileModel(at: url)
        defer { try? FileManager.default.removeItem(at: compiled) }
        var state: UInt64 = 3_141_592
        var inputs = [MLFeatureProvider]()
        var targets = [[Float]]()
        for _ in 0..<20 {
            let row = try MLMultiArray(shape: [28], dataType: .float32)
            let x: [Float] = (0..<28).map { _ in
                state = state &* 6_364_136_223_846_793_005 &+ 1
                return Float(state >> 40) / 16_777_215
            }
            for i in x.indices { row[i] = NSNumber(value: x[i] * 2 - 1) }
            var y = [Float](repeating: 0, count: 15)
            gestureStudyCPU(x, &y, 1)
            inputs.append(try MLDictionaryFeatureProvider(dictionary: ["input": row]))
            targets.append(y)
        }
        for units in [MLComputeUnits.cpuOnly, .cpuAndNeuralEngine] {
            let config = MLModelConfiguration()
            config.computeUnits = units
            let model = try MLModel(contentsOf: compiled, configuration: config)
            print(units == .cpuOnly ? "CPU only" : "CPU and Neural Engine permitted")
            let plan = try await MLComputePlan.load(contentsOf: compiled, configuration: config)
            if case .neuralNetwork(let network) = plan.modelStructure {
                for layer in network.layers {
                    print(layer.name, plan.deviceUsage(for: layer)?.preferred.description ?? "unknown")
                }
            }
            for count in [1, 10, 20] {
                var measurements = [Double]()
                var error: Float = 0
                let rows = MLArrayBatchProvider(array: Array(inputs.prefix(count)))
                for k in -20..<300 {
                    try autoreleasepool {
                        let start = DispatchTime.now().uptimeNanoseconds
                        let batch = try model.predictions(fromBatch: rows)
                        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) * 0.001
                        if k >= 0 { measurements.append(elapsed) }
                        for row in 0..<count {
                            let y = batch.features(at: row).featureValue(for: "result")!.multiArrayValue!
                            for j in 0..<15 {
                                let delta = abs(y[j].floatValue - targets[row][j])
                                precondition(delta.isFinite && delta < 0.02)
                                error = max(error, delta)
                            }
                        }
                    }
                }
                measurements.sort()
                print(
                    String(
                        format: "%d rows p50 %.2f p95 %.2f µs max error %.3g", count, measurements[149],
                        measurements[284], error))
            }
        }
    }
}
