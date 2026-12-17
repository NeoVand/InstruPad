import Metal

// Measure a complete neural-control-to-PCM dispatch with a deadline. This
// loop deliberately blocks on the GPU and belongs only in this experiment.
func additiveStudy(batch: GestureBatch, queue: MTLCommandQueue, input: MTLBuffer, output: MTLBuffer) throws {
    let device = queue.device
    let source = try String(contentsOfFile: "Additive.metal", encoding: .utf8)
    let library = try device.makeLibrary(source: source, options: nil)
    guard let synth = library.makeFunction(name: "additive"),
        let pcm = device.makeBuffer(length: 512 * 8, options: .storageModeShared)
    else { throw StudyError.unavailable("Additive kernel or storage") }
    let pipeline = try device.makeComputePipelineState(function: synth)
    let pitches = [38, 45, 50, 54, 57, 62, 64, 66, 69, 73]
    let x = input.contents().assumingMemoryBound(to: Float.self)
    let samples = pcm.contents().assumingMemoryBound(to: Float.self)
    var voices = [SIMD4<Float>]()
    for (i, midi) in pitches.enumerated() {
        let t = Float(i) / 9
        let step = 440 * exp2(Float(midi - 69) / 12) / 48000
        voices.append(SIMD4(0.3 * t, step, 0, t - 0.5))
        for profile in 0..<2 {
            let row = 28 * (2 * i + profile)
            var features: [Float] = [
                t, 0.3 + 0.4 * t, 0.58, 0, 0, 0, 0.5, 0.5, 0.5, 0.5, 0.58, 0, 0, 1, 1, 1,
                0.77, 0.4, 0.5, 0.58, 0, 0.4, 0.45, 0.36, 0.37, 0, 0.5, 0,
            ]
            if profile == 1 { features[21...23] = [0.97, 0.10, 0.10] }
            for j in 0..<28 { x[row + j] = features[j] }
        }
    }
    print(device.name, ProcessInfo.processInfo.operatingSystemVersionString)
    print("10 notes × 2 profiles → 8 partials per note → stereo PCM. Times in µs.")
    print(" Frames |  Wall p50  Wall p95 |   GPU p50   GPU p95 |   Budget | Misses | Peak")
    for frames in [64, 128, 512] {
        let trials = 500
        let budget = 1e6 * Double(frames) / 48000
        var wall = [Double]()
        var gpu = [Double]()
        var peak: Float = 0
        for block in -20..<trials {
            for i in voices.indices {
                let area = 0.5 + 0.42 * sin(Float(block) * 0.018 + Float(i) * 0.51)
                x[56 * i + 3] = area
                x[56 * i + 31] = area
                voices[i].z = area
                let phase = voices[i].x + voices[i].y * Float(frames)
                voices[i].x = phase - floor(phase)
            }
            let times = try autoreleasepool { () throws -> (Double, Double) in
                let start = now()
                guard let command = queue.makeCommandBuffer() else { throw StudyError.unavailable("Command buffer") }
                try batch.encode(into: command, input: input, output: output, count: 20)
                guard let enc = command.makeComputeCommandEncoder() else { throw StudyError.unavailable("Encoder") }
                enc.setComputePipelineState(pipeline)
                enc.setBuffer(output, offset: 0, index: 0)
                enc.setBytes(voices, length: voices.count * 16, index: 1)
                enc.setBuffer(pcm, offset: 0, index: 2)
                enc.dispatchThreads(
                    MTLSize(width: frames, height: 1, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1))
                enc.endEncoding()
                command.commit()
                command.waitUntilCompleted()
                let elapsed = Double(now() - start) * 0.001
                if let error = command.error { throw error }
                return (elapsed, (command.gpuEndTime - command.gpuStartTime) * 1e6)
            }
            if block >= 0 {
                wall.append(times.0)
                gpu.append(times.1)
            }
            for i in 0..<(2 * frames) {
                precondition(samples[i].isFinite && abs(samples[i]) < 1)
                peak = max(peak, abs(samples[i]))
            }
        }
        precondition(peak > 0.001)
        print(
            String(format: "%7d", frames), "|", summary(wall), "|", summary(gpu), "|",
            String(format: "%8.2f | %3d/%3d | %.4f", budget, wall.filter { $0 > budget }.count, trials, peak))
    }
}
