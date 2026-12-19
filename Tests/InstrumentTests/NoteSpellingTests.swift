import XCTest
@testable import Instrument

final class NoteSpellingTests: XCTestCase {
    func testBackshoreAndFlatKeysUseOneLetterPerDegree() {
        let backshore = Keymap(root: 9, scale: .major)
        XCTAssertEqual((0..<7).map { backshore.pitchName(backshore.pitch($0)) },
                       ["A", "B", "C♯", "D", "E", "F♯", "G♯"])
        XCTAssertEqual(backshore.noteName(68), "G♯4")
        let minor = Keymap(root: 0, scale: .minor)
        XCTAssertEqual(minor.noteName(68), "A♭4")
        XCTAssertEqual(Keymap(root: 9, scale: .harmonic).pitchName(68), "G♯")
        XCTAssertEqual(Keymap(root: 9, scale: .blues).pitchName(63), "E♭")
        XCTAssertEqual(Keymap(root: 3, scale: .minorPent).pitchName(66), "G♭")
        XCTAssertEqual(Keymap(root: 11, scale: .majorPent).pitchName(63), "D♯")
    }

    func testAccidentalsCrossingAnOctaveDoNotRenumberTheWrittenNote() {
        XCTAssertEqual(Keymap(root: 1, scale: .major).noteName(60), "B♯3")
        XCTAssertEqual(Keymap(root: 8, scale: .minor).noteName(59), "C♭4")
        XCTAssertEqual(Keymap(root: 6, scale: .major).noteName(65), "E♯4")
        XCTAssertEqual(Keymap(root: 1, scale: .lydian).noteName(67), "F♯♯4")
    }

    func testEveryMetalLabelMatchesTheKeyAndTheMidiNumber() {
        let natural: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        for root in 0..<12 {
            for scale in Scale.allCases {
                let key = Keymap(root: root, scale: scale)
                XCTAssertEqual(key.pitchName(root), pitchNames[root])
                if scale.steps.count == 7 {
                    let letters = Set((0..<7).compactMap { key.pitchName(key.pitch($0)).first })
                    XCTAssertEqual(letters.count, 7)
                }
                for n in 0..<128 {
                    let label = NoteSpelling.glyphs[NoteSpelling.glyph(key, n)]
                    XCTAssertEqual(label, key.noteName(n))
                    let pitch = key.pitchName(n)
                    let octave = Int(label.dropFirst(pitch.count))!
                    let offset = pitch.dropFirst().reduce(0) { $0 + ($1 == "♯" ? 1 : -1) }
                    XCTAssertEqual((octave + 1) * 12 + natural[pitch.first!]! + offset, n)
                }
            }
        }
    }
}
