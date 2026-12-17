import Foundation
import Metal

let sizes = [1, 10, 20, 128, 512, 4096]
let capacity = sizes.max()!
guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
    let input = device.makeBuffer(length: capacity * 28 * 4, options: .storageModeShared),
    let output = device.makeBuffer(length: capacity * 15 * 4, options: .storageModeShared)
else { throw StudyError.unavailable("A Metal device with shared memory is required") }
let source = try String(contentsOfFile: "Gesture.metal", encoding: .utf8)
let batch = try GestureBatch(device: device, source: source)
let x = input.contents().assumingMemoryBound(to: Float.self)
let y = output.contents().assumingMemoryBound(to: Float.self)
let reference = UnsafeMutablePointer<Float>.allocate(capacity: capacity * 15)
defer { reference.deallocate() }
var state: UInt64 = 3_141_592
for i in 0..<(capacity * 28) {
    state = state &* 6_364_136_223_846_793_005 &+ 1
    x[i] = Float(state >> 40) / 16_777_215
}
for i in 0..<28 {
    x[28 + i] = 0
    x[56 + i] = 1
    x[84 + i] = 0.5
}

func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
func summary(_ measurements: [Double]) -> String {
    let sorted = measurements.sorted()
    func at(_ q: Double) -> Double { sorted[Int(ceil(q * Double(sorted.count))) - 1] }
    return String(format: "%9.2f %9.2f", at(0.50), at(0.95))
}

if CommandLine.arguments.dropFirst().first == "--audio" {
    try additiveStudy(batch: batch, queue: queue, input: input, output: output)
    exit(0)
}

print(device.name, ProcessInfo.processInfo.operatingSystemVersionString)
print("   rows   trials |  CPU p50   CPU p95 | Metal p50 Metal p95 |   GPU p50   GPU p95 | max abs error")
print("Times in microseconds per batch, GPU times from command buffer timestamps")
for n in sizes {
    let trials = n > 512 ? 100 : 300
    var cpu = [Double]()
    var wall = [Double]()
    var gpu = [Double]()
    var maxError: Float = 0
    for trial in -20..<trials {
        // Change one input per trial. All inputs and outputs are shared, preallocated.
        x[0] = Float(trial + 20) / Float(trials + 20)
        let start = now()
        gestureStudyCPU(x, reference, UInt32(n))
        let cpuTime = Double(now() - start) * 0.001
        let times = try autoreleasepool { () throws -> (Double, Double) in
            let start = now()
            guard let command = queue.makeCommandBuffer() else { throw StudyError.unavailable("Command buffer") }
            try batch.encode(into: command, input: input, output: output, count: n)
            command.commit()
            command.waitUntilCompleted()
            let wallTime = Double(now() - start) * 0.001
            if let error = command.error { throw error }
            return (wallTime, (command.gpuEndTime - command.gpuStartTime) * 1e6)
        }
        if trial >= 0 {
            cpu.append(cpuTime)
            wall.append(times.0)
            gpu.append(times.1)
        }
        for i in 0..<(n * 15) {
            let error = abs(y[i] - reference[i])
            guard error.isFinite && error < 0.0001 else {
                throw StudyError.mismatch(batch: n, element: i, cpu: reference[i], gpu: y[i])
            }
            maxError = max(maxError, error)
        }
    }
    print(
        String(format: "%7d %8d", n, trials), "|", summary(cpu), "|", summary(wall),
        "|", summary(gpu), "|", String(format: "%.3g", maxError))
}
