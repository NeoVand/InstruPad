import Metal
import XCTest

@testable import Instrument

final class CausticsTests: XCTestCase {
    /// A calm surface should transmit the source evenly. A local depression
    /// redistributes its flux without adding a bright disc or changing the
    /// lighting on the far side of the instrument.
    func testRefractedLight() throws {
        guard let gpu = MTLCreateSystemDefaultDevice() else { throw XCTSkip("No Metal device") }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Assets/Ocean.metal"), encoding: .utf8)
        let library = try gpu.makeLibrary(source: source, options: nil)
        let tiled = gpu.supportsFamily(.apple1) && gpu.supportsTextureSampleCount(4)
        let projector = try CausticProjector(device: gpu, library: library, samples: tiled ? 4 : 1)
        let queue = try XCTUnwrap(gpu.makeCommandQueue())
        let n = 128
        let scene: [SIMD4<Float>] = [SIMD4(0, 256, 256, 0), SIMD4(128, 128, 0, 1)]
        func texture(_ size: Int, _ format: MTLPixelFormat, _ usage: MTLTextureUsage) throws -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: size, height: size, mipmapped: false)
            d.storageMode = .shared
            d.usage = usage
            return try XCTUnwrap(gpu.makeTexture(descriptor: d))
        }
        let surface = try texture(n, .r32Float, .shaderRead)
        let forcing = try texture(n, .rgba16Float, .shaderRead)
        let light = try texture(2 * n, .rg16Float, .renderTarget)
        let coverage = projector.coverage(for: light)
        if tiled { XCTAssertEqual(coverage?.sampleCount, 4) }
        let temperature = [SIMD4<Float16>](repeating: SIMD4(0, 0, 0.5, 0), count: n * n)
        let sourceRegion = MTLRegionMake2D(0, 0, n, n)
        forcing.replace(region: sourceRegion, mipmapLevel: 0, withBytes: temperature, bytesPerRow: n * 8)

        func image(depth: Float, wind: Float = 0) throws -> [Float] {
            var heights = [Float](repeating: 0, count: n * n)
            for i in heights.indices {
                let x = Float(i % n) - 63.5
                let y = Float(i / n) - 63.5
                heights[i] = -depth * exp(-(x * x + y * y) / 150)
            }
            surface.replace(region: sourceRegion, mipmapLevel: 0, withBytes: heights, bytesPerRow: n * 4)
            let buffer = try XCTUnwrap(queue.makeCommandBuffer())
            XCTAssertTrue(
                projector.encode(
                    buffer, parameters: scene, surface: surface, forcing: forcing, into: light,
                    coverage: coverage, wind: wind))
            buffer.commit()
            buffer.waitUntilCompleted()
            XCTAssertEqual(buffer.status, .completed)
            var pixels = [SIMD2<Float16>](repeating: .zero, count: 4 * n * n)
            light.getBytes(&pixels, bytesPerRow: 8 * n, from: MTLRegionMake2D(0, 0, n * 2, n * 2), mipmapLevel: 0)
            XCTAssertTrue(
                pixels.allSatisfy {
                    $0.x.isFinite && $0.x >= 0 && abs(Float($0.x) * 0.5 - Float($0.y)) < 0.02
                })
            return pixels.map { Float($0.x) }
        }
        let calm = try image(depth: 0)
        XCTAssertTrue(calm.allSatisfy { abs($0 - 1) < 0.01 })
        let touch = try image(depth: 3)
        XCTAssertLessThan(touch[n * 2 * n + n], 0.65)
        XCTAssertGreaterThan(try XCTUnwrap(touch.max()), 1.4)
        XCTAssertEqual(touch.reduce(0, +) / Float(touch.count), 1, accuracy: 0.025)
        XCTAssertTrue(touch.prefix(n * 12).allSatisfy { abs($0 - 1) < 0.025 })
        let cove = try image(depth: 0, wind: 1)
        XCTAssertGreaterThan(try XCTUnwrap(cove.max()), 4)
        XCTAssertLessThan(try XCTUnwrap(cove.min()), 0.5)
    }
}
