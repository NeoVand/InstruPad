import Foundation
import Resonator
import XCTest

final class EnsembleMixTests: XCTestCase {
    private var dry: RSControls {
        var mix = rsDefaults()
        mix.delay = 0
        mix.reverb = 0
        mix.compression = 0
        mix.drive = 0
        return mix
    }

    @discardableResult
    private func render(_ synth: OpaquePointer, _ count: Int) -> (left: [Float], right: [Float]) {
        var left = [Float](repeating: 0, count: count)
        var right = left
        rsRender(synth, &left, &right, Int32(count))
        XCTAssertTrue(left.allSatisfy(\.isFinite) && right.allSatisfy(\.isFinite))
        return (left, right)
    }

    private func rms(_ x: some Collection<Float>) -> Double {
        sqrt(x.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(x.count))
    }

    func testIndependentFadersOnHeldChordAndDuetWithoutRetriggering() throws {
        let synth = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(synth) }
        let reference = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(reference) }
        XCTAssertEqual(rsDefaults().chords, 1)
        XCTAssertEqual(rsDefaults().duet, 1)

        // Compare identical oscillators at identical ages. Keep the chord
        // left, Duet right and both well below the master compressor knee.
        for ptr in [synth, reference] {
            rsSet(ptr, dry)
            render(ptr, 9600)
            for (id, pitch) in [48, 55, 64].enumerated() {
                rsPartOn(ptr, Int32(id + 1), 16, Float(pitch), 0.6, 0.55, 0.42, 0.05, -1, RSChord)
            }
            rsPartOn(ptr, 4, 16, 72, 0.63, 0.45, 0.48, 0.12, 1, RSDuet)
        }
        var mix = dry
        let levels: [(Float, Float)] = [(1, 1), (0, 1), (0.30, 0.75), (1, 0), (0, 0), (1, 1)]
        for (chords, duet) in levels {
            mix.chords = chords
            mix.duet = duet
            rsSet(synth, mix)
            // Leave time for the gain ramps and DC filter to settle.
            let a = render(synth, 14_400)
            let b = render(reference, 14_400)
            let l = rms(b.left.suffix(4800))
            let r = rms(b.right.suffix(4800))
            XCTAssertGreaterThan(min(l, r), 0.001)
            XCTAssertEqual(rms(a.left.suffix(4800)) / l, Double(chords), accuracy: 0.003)
            XCTAssertEqual(rms(a.right.suffix(4800)) / r, Double(duet), accuracy: 0.003)
        }
    }

    func testInitialMuteHasNoTransientAndDoesNotMuteTheLead() throws {
        let synth = try XCTUnwrap(rsCreate(48_000))
        defer { rsDestroy(synth) }
        var mix = dry
        mix.chords = 0
        mix.duet = 0
        rsSet(synth, mix)
        rsPartOn(synth, 1, 16, 48, 1, 1, 0.5, 1, 0, RSChord)
        rsPartOn(synth, 2, 19, 36, 1, 1, 0.5, 1, 0, RSDuet)
        let muted = render(synth, 9600)
        XCTAssertEqual(rms(muted.left) + rms(muted.right), 0)
        rsOn(synth, 3, 16, 64, 0.6, 0.5, 0.4, 0.4, 0)
        let lead = render(synth, 4800)
        XCTAssertGreaterThan(min(rms(lead.left), rms(lead.right)), 0.005)
    }

    func testSixDrumsAreAudibleAndDecayAtDifferentOutputRates() throws {
        for rate in [44_100, 48_000, 96_000] {
            let synth = try XCTUnwrap(rsCreate(Double(rate)))
            defer { rsDestroy(synth) }
            var mix = dry
            // A slow lead swell must never delay a percussion transient.
            mix.attack = 1
            mix.chords = 0
            rsSet(synth, mix)
            render(synth, rate / 4)
            for patch: Int32 in 19...24 {
                rsPanic(synth)
                rsPartOn(synth, 1, patch, 60, 0.7, 0.5, 0.5, 0.7, 0, RSDuet)
                let note = render(synth, rate)
                for side in [note.left, note.right] {
                    let attack = rms(side.prefix(rate / 40))
                    XCTAssertGreaterThan(attack, 0.001, "Patch \(patch) at \(rate) Hz")
                    XCTAssertLessThan(rms(side.suffix(rate / 10)), 0.00001)
                    XCTAssertLessThan(side.map { abs($0) }.max() ?? 1, 0.79)
                }
            }
        }
    }
}
