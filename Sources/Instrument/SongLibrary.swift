import Foundation

/// Fixed, local performances. Both builds use the same originals as the
/// downloadable examples. Only load the chosen score, never edit the bundle.
enum Song: String, CaseIterable {
    case backshore = "Backshore", foamLines = "FoamLines", skipStone = "SkipStone"
    case secondTide = "SecondTide", moonPool = "MoonPool", harborLights = "HarborLights"

    var title: String {
        switch self {
        case .backshore: "Backshore"
        case .foamLines: "Foam Lines"
        case .skipStone: "Skip Stone"
        case .secondTide: "Second Tide"
        case .moonPool: "Moon Pool"
        case .harborLights: "Harbor Lights"
        }
    }
    var technique: String {
        switch self {
        case .backshore: "Play with a band"
        case .foamLines: "Sustain & bend"
        case .skipStone: "Muted strums"
        case .secondTide: "Call & response"
        case .moonPool: "Over an arpeggio"
        case .harborLights: "Octave split"
        }
    }
    var symbol: String {
        switch self {
        case .backshore: "music.note.list"
        case .foamLines: "water.waves"
        case .skipStone: "guitars"
        case .secondTide: "person.2"
        case .moonPool: "chart.bar.fill"
        case .harborLights: "rectangle.split.1x2"
        }
    }
    var exercise: String {
        switch self {
        case .backshore: "Start on K, then play the next two keys to its right. Leave beats three and four for the reply."
        case .foamLines: "Sweep slowly across the top of the pad. Stop on A4, press through both clicks and pull to the right."
        case .skipStone: "Brush three notes near the bottom on each beat. Sweep higher on beat four to let the strings ring."
        case .secondTide: "Play H, J, K, L in the first bar. Stay quiet in the next. Let the recorded partner answer every other bar."
        case .moonPool: "Let the pulse settle. In the upper half, play the first three lanes, then hold the third and rock gently."
        case .harborLights: "Tap the third lane high, then low. Try the same octave jump on the fifth lane. Leave a beat between pairs."
        }
    }
    var lead: Int {
        switch self {
        case .backshore, .foamLines, .skipStone: 0
        case .secondTide: 1
        case .moonPool, .harborLights: 2
        }
    }

    func read(in directory: URL? = nil) throws -> PerformanceFile {
        guard let folder = directory ?? Bundle.main.resourceURL?.appendingPathComponent("Songs") else {
            throw PerformanceFile.Failure.unknown
        }
        return try PerformanceFile.read(from: folder.appendingPathComponent(rawValue)
            .appendingPathExtension(PerformanceFile.pathExtension))
    }
}

extension Studio {
    /// The confirmation can stay up while an external transport starts.
    /// Check again before taking a swap snapshot or changing any settings.
    @MainActor func openSong(_ source: PerformanceFile, muteLead: Int?) throws {
        guard canTransfer, mayPlayLesson else { throw PerformanceFile.Failure.busy }
        let copy = try source.forPractice(volume: volume, curve: pressureCurve, muteLead: muteLead)
        try restorePerformance(copy)
        if muteLead != nil {
            loop.showPadGuide(for: copy.instruments.firstIndex { $0.mix.muted })
        }
    }
}
