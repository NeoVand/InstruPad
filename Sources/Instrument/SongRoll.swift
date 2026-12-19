import SwiftUI

/// The Songs page gives each selected piece its own view identity. Keep its
/// geometry for the whole audition, even as the playhead advances every frame.
struct SongRoll: View {
    @StateObject private var score: SongChart
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let progress: Double
    private let levels: [Double]

    init(performance: PerformanceFile, progress: Double) {
        _score = StateObject(wrappedValue: SongChart(performance))
        self.progress = unit(progress)
        let solo = performance.instruments.contains { $0.mix.solo }
        levels = performance.instruments.map {
            let mix = $0.mix
            return mix.muted || (solo && !mix.solo) ? 0 : mix.level
        }
    }

    var body: some View {
        let chart = score
        let cue = chart.melody.cue(at: progress)
        VStack(spacing: 8) {
            roll(chart).frame(height: 106)
            HStack(spacing: 5) {
                ForEach(Keymap.keys.indices, id: \.self) { lane in
                    let lit = cue?.key == lane
                    Text(Keymap.keys[lane]).font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(lit ? Color.ink : Color.muted)
                        .frame(maxWidth: .infinity).frame(height: 23)
                        .background(lit ? Color.moss : Color.keySurface, in: RoundedRectangle(cornerRadius: 6))
                }
                Text(cue?.name ?? "–").foregroundStyle(Color.moss)
                    .monospacedDigit().frame(width: 43)
                ForEach(0..<4, id: \.self) { i in
                    let on = progress > 0 && progress < 1 && Int(progress * Double(chart.melody.beats)) % 4 == i
                    Circle().fill(on ? Color.apricot : Color.muted.opacity(0.25)).frame(width: 6, height: 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Melody on the Mac keys and four beats per bar")
            .accessibilityValue(cue?.name ?? "Rest")
            .help("The keys follow the melody even in Backing. Four lights count the beat.")
        }
    }

    private func roll(_ chart: SongChart) -> some View {
        Canvas { [levels] context, size in
            context.scaleBy(x: size.width / 420, y: size.height / 106)
            context.stroke(chart.beats, with: .color(.muted.opacity(0.09)), lineWidth: 0.75)
            context.stroke(chart.bars, with: .color(.skyBlue.opacity(0.21)), lineWidth: 0.9)
            context.fill(chart.ticks, with: .color(.skyBlue.opacity(0.55)))
            for line in chart.lines {
                let level = levels[line.take]
                context.opacity = level == 0 ? 0.24 : 0.55 + 0.45 * level
                context.fill(line.ribbon, with: .linearGradient(
                    Gradient(colors: [line.tint, line.tint.opacity(0.57)]),
                    startPoint: line.start, endPoint: line.end))
                context.fill(line.attack, with: .color(line.tint))
            }
        }
        .overlay {
            if progress > 0 {
                Canvas { context, size in
                    context.scaleBy(x: size.width / 420, y: size.height / 106)
                    let x = 10 + 400 * progress
                    let rail = Path(CGRect(x: x - 0.55, y: 4, width: 1.1, height: 98))
                    context.fill(rail, with: .color(.pearl.opacity(0.7)))
                    for line in chart.lines where levels[line.take] > 0 && x >= line.start.x && x < line.stop {
                        let p = CGPoint(x: x, y: line.height(at: x))
                        if !reduceMotion {
                            let halo = Path(ellipseIn: CGRect(x: x - 9, y: p.y - 9, width: 18, height: 18))
                            context.fill(halo, with: .radialGradient(
                                Gradient(colors: [line.tint.opacity(0.88), .clear]),
                                center: p, startRadius: 1, endRadius: 9))
                        }
                        context.fill(Path(ellipseIn: CGRect(x: x - 2, y: p.y - 2, width: 4, height: 4)),
                                     with: .color(.pearl))
                    }
                }
            }
        }
        .background(LinearGradient(colors: [Color(hex: 0x081b28), Color(hex: 0x05101c)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Follow the recorded lane, not the bent pitch. A deep pull must
/// keep the key lit until the player actually moves to the next lane.
struct SongMelody {
    let notes: [MIDINote]
    let map: Keymap
    let beats: Int

    func cue(at progress: Double) -> (key: Int?, name: String)? {
        guard progress > 0, progress < 1 else { return nil }
        let tick = Int(progress * Double(beats * MIDIWriter.ppq))
        guard let note = notes.last(where: { $0.start <= tick && tick < $0.end }) else { return nil }
        let pitch = (note.moves.last(where: { $0.tick <= tick })?.hit ?? note.hit).pitch
        let near = Keymap.keys.indices.min { abs(Double(map.pitch($0)) - pitch) < abs(Double(map.pitch($1)) - pitch) }
        let key = near.flatMap { abs(Double(map.pitch($0)) - pitch) <= 1 ? $0 : nil }
        return (key, map.noteName(Int(pitch.rounded())))
    }
}

private final class SongChart: ObservableObject {
    let melody: SongMelody
    struct Line {
        let take: Int
        let tint: Color
        let start, end: CGPoint
        let stop: Double
        let samples: [CGPoint]
        let ribbon, attack: Path

        func height(at x: Double) -> Double {
            guard let i = samples.firstIndex(where: { $0.x > x }), i > 0 else { return end.y }
            let a = samples[i - 1], b = samples[i]
            return a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x)
        }
    }

    private(set) var lines = [Line]()
    private(set) var beats = Path(), bars = Path(), ticks = Path()

    init(_ file: PerformanceFile) {
        let count = file.bars * 4
        for beat in 0...count {
            let x = 10 + 400 * Double(beat) / Double(count)
            if beat.isMultiple(of: 4) {
                bars.move(to: CGPoint(x: x, y: 5))
                bars.addLine(to: CGPoint(x: x, y: 101))
                ticks.addEllipse(in: CGRect(x: x - 1.2, y: 4, width: 2.4, height: 2.4))
            } else {
                beats.move(to: CGPoint(x: x, y: 9))
                beats.addLine(to: CGPoint(x: x, y: 97))
            }
        }

        // Use the same gates, retuning and gesture boundaries as MPE export.
        // Include silent parts so the register stays put in Backing only.
        let takes = file.takes.enumerated().map { MIDIScore.Take(index: $0.offset, level: 1, events: $0.element) }
        let notes = MIDIScore(takes: takes, map: file.map, bpm: file.bpm, beats: count,
                              route: .aftertouch, chords: 1, duet: 1).notes()
        var low = Double.infinity, high = -Double.infinity
        var lead = -1, drums = Set<Double>()
        for note in notes {
            if note.hit.flowPart == .rhythm {
                drums.insert(note.hit.pitch)
                continue
            }
            if note.hit.flowPart == nil && note.hit.playbackInput == .pad { lead = max(lead, note.take) }
            low = min(low, note.hit.soundingPitch)
            high = max(high, note.hit.soundingPitch)
            for move in note.moves {
                low = min(low, move.hit.soundingPitch)
                high = max(high, move.hit.soundingPitch)
            }
        }
        melody = SongMelody(notes: notes.filter { $0.take == lead && $0.hit.playbackInput == .pad },
                             map: file.map, beats: count)
        let lanes = drums.sorted()
        let room = 84 - Double(lanes.count) * 5
        let spacing = room / max(8, high - low)
        let width = 400 / Double(count * MIDIWriter.ppq)
        for note in notes {
            let drum = note.hit.flowPart == .rhythm
            let chord = note.hit.flowPart == nil && note.hit.playbackInput == .chords
            let melody = note.take == lead && note.hit.flowPart == nil && !chord
            let tint: Color = chord ? .apricot : melody ? .moss : .iris
            let x = 10 + Double(note.start) * width
            let stop = 10 + Double(note.end) * width
            let last = max(x + 0.1, stop - 2.3)
            let weight = drum ? 1.0 : min(2.15, max(1.35, spacing * 0.65)) * (melody ? 1.18 : 0.88)
            func y(_ hit: Hit) -> Double {
                if drum, let lane = lanes.firstIndex(of: hit.pitch) { return 97 - Double(lane) * 5 }
                return 11 + room / 2 + ((low + high) / 2 - hit.soundingPitch) * spacing
            }
            func radius(_ hit: Hit) -> Double {
                weight * (0.42 + 0.28 * note.velocity + 0.63 * hit.pressure)
            }
            let start = CGPoint(x: x, y: y(note.hit))
            var samples = [start], radii = [radius(note.hit)]
            for move in note.moves {
                let u = 10 + Double(move.tick) * width
                // Collapse high-rate pressure reports within a display pixel.
                guard u < last, u - samples[samples.count - 1].x >= 0.5 else { continue }
                samples.append(CGPoint(x: u, y: y(move.hit)))
                radii.append(radius(move.hit))
            }
            let end = CGPoint(x: last, y: y(note.moves.last?.hit ?? note.hit))
            samples.append(end)
            radii.append(radius(note.moves.last?.hit ?? note.hit) * 0.76)
            var ribbon = Path()
            ribbon.move(to: CGPoint(x: x, y: start.y - radii[0]))
            for i in samples.indices.dropFirst() {
                ribbon.addLine(to: CGPoint(x: samples[i].x, y: samples[i].y - radii[i]))
            }
            for i in samples.indices.reversed() {
                ribbon.addLine(to: CGPoint(x: samples[i].x, y: samples[i].y + radii[i]))
            }
            ribbon.closeSubpath()
            let r = max(1.25, radii[0] + 0.28)
            let attack = Path(ellipseIn: CGRect(x: x - r, y: start.y - r, width: 2*r, height: 2*r))
            lines.append(Line(take: note.take, tint: tint, start: start, end: end, stop: stop,
                              samples: samples, ribbon: ribbon, attack: attack))
        }
    }
}
