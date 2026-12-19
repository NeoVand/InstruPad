/// One spelling for the pad, touch lenses, chord chart and practice keys.
/// A key change only changes the label lookup, never the sounding pitch.
enum NoteSpelling {
    private static let letters = ["C", "D", "E", "F", "G", "A", "B"]
    private static let natural = [0, 2, 4, 5, 7, 9, 11]
    private static let signs = ["♭♭", "♭", "", "♯", "♯♯"]

    private struct Name {
        let text: String
        let octaveOffset: Int
    }
    private static let names: [Name] = letters.indices.flatMap { i in
        signs.indices.map { j in
            let semitone = natural[i] + j - 2
            // B♯3 sounds at C4. C♭4 sounds at B3.
            return Name(text: letters[i] + signs[j], octaveOffset: semitone < 0 ? 1 : semitone >= 12 ? -1 : 0)
        }
    }
    private static let normal = pitchNames.map { pitch in names.firstIndex { $0.text == pitch }! }

    private static func table(root: Int, scale: Scale) -> [Int] {
        var result = normal
        guard scale != .chromatic && scale != .whole else { return result }
        let first = normal[root] / signs.count
        func assign(_ degree: Int, _ interval: Int) {
            let letter = (first + degree) % letters.count
            let pitch = (root + interval) % 12
            let delta = (pitch - natural[letter] + 18) % 12 - 6
            if (-2...2).contains(delta) { result[pitch] = letter * signs.count + delta + 2 }
        }
        for (degree, interval) in scale.parent.steps.enumerated() { assign(degree, interval) }
        if scale == .blues { assign(4, 6) }
        return result
    }
    private static let tables = Dictionary(uniqueKeysWithValues: Scale.allCases.map { scale in
        (scale, pitchNames.indices.map { table(root: $0, scale: scale) })
    })

    private static func spelling(_ map: Keymap, _ pitch: Int) -> Int {
        let index = (pitch % 12 + 12) % 12
        guard pitchNames.indices.contains(map.root), let rows = tables[map.scale] else { return normal[index] }
        return rows[map.root][index]
    }

    static func pitchName(_ map: Keymap, _ pitch: Int) -> String {
        names[spelling(map, pitch)].text
    }

    static func noteName(_ map: Keymap, _ pitch: Int) -> String {
        let name = names[spelling(map, pitch)]
        return name.text + String(pitch / 12 - 1 + name.octaveOffset)
    }

    // A fixed atlas keeps string construction and typesetting off the
    // frame path, including the uncommon accidental spellings.
    static let glyphs: [String] = (0...(127 / 12)).flatMap { octave in
        names.map { $0.text + String(octave - 1 + $0.octaveOffset) }
    }

    static func glyph(_ map: Keymap, _ midi: Int) -> Int {
        let n = min(127, max(0, midi))
        return n / 12 * names.count + spelling(map, n)
    }
}

extension Keymap {
    func pitchName(_ midi: Int) -> String { NoteSpelling.pitchName(self, midi) }
    func noteName(_ midi: Int) -> String { NoteSpelling.noteName(self, midi) }
}
