import Resonator
import XCTest

final class MeterTests: XCTestCase {
    // Deliberately end each buffer on a partial render slice.
    private func advance(_ synth: OpaquePointer, blocks: Int) -> RSLights {
        var left = [Float](repeating: 0, count: 127)
        var right = left
        for _ in 0..<blocks { rsRender(synth, &left, &right, 127) }
        return rsLights(synth)
    }

    private func channels(_ lights: RSLights) -> [Float] {
        [lights.a, lights.b, lights.c]
    }

    func testSignedVoiceIDsAndMetronome() throws {
        let synth = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(synth) }
        XCTAssertEqual(channels(rsLights(synth)), [0, 0, 0])
        for hit in [Int32(61), -61] {
            for layer in 0..<3 {
                rsPanic(synth)
                rsOn(synth, hit * 4 + Int32(layer), 2, 64, 0.8, 0.65, 0.5, 0.8, layer == 0 ? -1 : 1)
                let values = channels(advance(synth, blocks: 23))
                for i in values.indices {
                    if i == layer {
                        XCTAssertGreaterThan(values[i], 0.01)
                    } else {
                        XCTAssertEqual(values[i], 0)
                    }
                }
            }
        }
        rsPanic(synth)
        rsOn(synth, -1, 5, 89, 0.79, 0.6, 0.5, 0.4, 0)
        XCTAssertEqual(channels(advance(synth, blocks: 23)), [0, 0, 0])
        XCTAssertGreaterThan(rsPeak(synth), 0)
    }

    func testReturnsWaitForAudioAndClearOnPanic() throws {
        let synth = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(synth) }
        rsOn(synth, 4, 2, 60, 1, 1, 0.5, 1, 0)
        let attack = advance(synth, blocks: 8) // 21 ms, before the earliest reflection
        XCTAssertGreaterThan(attack.a, 0)
        XCTAssertGreaterThan(attack.compression, 0)
        XCTAssertEqual(attack.reverb, 0)
        XCTAssertEqual(attack.echo, 0)
        rsOff(synth, 4)
        let early = advance(synth, blocks: 48)
        XCTAssertGreaterThan(early.reverb, 0)
        XCTAssertEqual(early.echo, 0)
        let tail = advance(synth, blocks: 100) // past the 375 ms delay
        XCTAssertGreaterThan(tail.echo, 0)
        XCTAssertLessThan(tail.a, attack.a)
        rsPanic(synth)
        let reset = advance(synth, blocks: 1)
        XCTAssertEqual(channels(reset) + [reset.echo, reset.reverb, reset.compression], Array(repeating: 0, count: 6))
    }

    func testBypassAndPreMasterLevels() throws {
        let synth = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(synth) }
        var settings = rsDefaults()
        settings.delay = 0
        settings.reverb = 0
        settings.compression = 0
        settings.master = 0
        rsSet(synth, settings)
        _ = advance(synth, blocks: 80) // let parameter smoothing settle
        rsOn(synth, 6, 2, 60, 1, 1, 0.5, 1, 0)
        let dry = advance(synth, blocks: 200)
        XCTAssertGreaterThan(dry.c, 0)
        XCTAssertEqual(dry.echo, 0)
        XCTAssertEqual(dry.reverb, 0)
        XCTAssertEqual(dry.compression, 0)
        XCTAssertEqual(rsPeak(synth), 0)
    }
}
