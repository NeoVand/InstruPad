import Metal

enum StudyError: Error {
    case unavailable(String)
    case mismatch(batch: Int, element: Int, cpu: Float, gpu: Float)
}

/// A caller can append bulk gesture predictions to an existing GPU command buffer.
/// The study harness waits on the CPU to measure total time to usable results.
struct GestureBatch {
    let pipeline: MTLComputePipelineState
    let weights: MTLBuffer

    init(device: MTLDevice, source: String) throws {
        let library = try device.makeLibrary(source: source, options: nil)
        guard let predict = library.makeFunction(name: "predict"),
            let weights = device.makeBuffer(length: 3967 * MemoryLayout<Float>.stride, options: .storageModeShared)
        else { throw StudyError.unavailable("Metal kernel or storage") }
        let pipeline = try device.makeComputePipelineState(function: predict)
        guard pipeline.threadExecutionWidth == 32 else {
            throw StudyError.unavailable("This kernel uses 32-lane SIMD groups")
        }
        gestureStudyPack(weights.contents().assumingMemoryBound(to: Float.self))
        self.pipeline = pipeline
        self.weights = weights
    }

    func encode(into command: MTLCommandBuffer, input: MTLBuffer, output: MTLBuffer, count: Int) throws {
        precondition(count > 0 && input.length >= count * 28 * 4 && output.length >= count * 15 * 4)
        guard let encoder = command.makeComputeCommandEncoder() else {
            throw StudyError.unavailable("Compute encoder")
        }
        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(input, offset: 0, index: 0)
        encoder.setBuffer(weights, offset: 0, index: 1)
        encoder.setBuffer(output, offset: 0, index: 2)
        let threads = min(128, pipeline.maxTotalThreadsPerThreadgroup)
        encoder.dispatchThreads(
            MTLSize(width: 32 * count, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: threads, height: 1, depth: 1))
        encoder.endEncoding()
    }
}
