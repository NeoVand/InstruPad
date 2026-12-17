import Metal
import XCTest

@testable import Instrument

final class TimbreBankTests: XCTestCase {
    func testGestureBankHasDistinctPlayablePaths() throws {
        let bank = TimbreBank.build(useMetal: false)
        XCTAssertEqual(bank.count, 256)
        XCTAssertEqual(Set(bank.map(\.signature)).count, bank.count)
        for palette in bank {
            XCTAssertNotEqual(palette.soft, palette.firm)
            XCTAssertEqual(palette.signature.count, 6)
            XCTAssertTrue(palette.signature.allSatisfy { (0...1).contains($0) })
            XCTAssertEqual(palette.conditioning(pressure: 0), palette.soft)
            let firm = palette.conditioning(pressure: 1)
            for i in 0..<3 { XCTAssertEqual(firm[i], palette.firm[i], accuracy: 1e-6) }
        }
        let air = bank.map { $0.signature[2] }
        XCTAssertGreaterThan(try XCTUnwrap(air.max()) - XCTUnwrap(air.min()), 0.12)
    }

    func testProductionMetalTracksCPU() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("No Metal device") }
        let result = TimbreBank.analyze()
        if !result.usedMetal {
            #if arch(arm64)
                XCTFail("Metal path unexpectedly fell back to CPU on Apple silicon")
            #endif
            throw XCTSkip("No compatible 32-lane Metal implementation")
        }
        let reference = TimbreBank.build(useMetal: false)
        XCTAssertEqual(result.palettes.count, reference.count)
        var worst = 0.0
        for (gpu, cpu) in zip(result.palettes, reference) {
            XCTAssertEqual(gpu.soft, cpu.soft)
            XCTAssertEqual(gpu.firm, cpu.firm)
            for (a, b) in zip(gpu.signature, cpu.signature) { worst = max(worst, abs(a - b)) }
        }
        print("Metal timbre bank: 4096 predictions, maximum signature difference", worst)
        XCTAssertLessThan(worst, 0.0001)
    }
}
