import AppKit
import CoreText

/// Composites a native-resolution Metal capture and the corresponding gesture
/// history. The trace shows the player's pitch modulation in cents, independent
/// of the vibrato already present in the recorded violin.
@MainActor
final class PerformanceFrame {
    private let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private let canvas = CGRect(x: 0, y: 0, width: 1600, height: 1120)
    private let pad = CGRect(x: 53, y: 125, width: 1494, height: 892)
    private let plot = CGRect(x: 352, y: 25, width: 1095, height: 76)
    private let span = 3.0
    private var history: [(time: Double, cents: Double?, note: String?)] = []
    private var backdrop: CGImage?

    init() {}

    func image(water: CGImage, time: Double, cents: Double?, note: String?) throws -> CGImage {
        guard
            let ctx = CGContext(
                data: nil, width: Int(canvas.width), height: Int(canvas.height),
                bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw CocoaError(.fileWriteUnknown) }
        let bezel = CGPath(roundedRect: pad, cornerWidth: 48, cornerHeight: 48, transform: nil)
        if let backdrop {
            ctx.draw(backdrop, in: canvas)
        } else {
            drawBackdrop(ctx, bezel: bezel)
            backdrop = ctx.makeImage()
        }
        ctx.saveGState()
        ctx.addPath(bezel)
        ctx.clip()
        ctx.draw(water, in: pad)
        ctx.restoreGState()

        if let last = history.last, last.time >= time { history.removeAll(keepingCapacity: true) }
        history.removeAll { $0.time < time - span - 0.1 }
        history.append((time, cents, note))
        text(ctx, note ?? "–", at: 282, y: plot.midY, size: 32, tint: note == nil ? 0x5d7187 : 0xffc892)
        drawTrace(ctx, time: time)
        guard let frame = ctx.makeImage() else { throw CocoaError(.fileWriteUnknown) }
        return frame
    }

    private func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }

    private func text(
        _ ctx: CGContext, _ string: String, at x: CGFloat, y: CGFloat, size: CGFloat, tint: Int,
        anchor: CGFloat = 0.5, serif: Bool = false, tracking: CGFloat = 0
    ) {
        var font = NSFont.systemFont(ofSize: size, weight: size < 30 ? .regular : .medium)
        if serif, let descriptor = font.fontDescriptor.withDesign(.serif) {
            font = NSFont(descriptor: descriptor, size: size) ?? font
        }
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(
                string: string,
                attributes: [
                    .font: font, .foregroundColor: color(tint), .kern: tracking,
                ]))
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        ctx.textPosition = CGPoint(x: x - bounds.minX - bounds.width * anchor, y: (y - font.capHeight / 2).rounded())
        CTLineDraw(line, ctx)
    }

    private func drawBackdrop(_ ctx: CGContext, bezel: CGPath) {
        let slate = [0x0b1926, 0x040a12, 0x102333, 0x0b1423].map { color($0).cgColor }
        let ground = CGGradient(colorsSpace: space, colors: slate as CFArray, locations: nil)!
        ctx.drawLinearGradient(
            ground, start: .zero, end: CGPoint(x: canvas.maxX, y: canvas.maxY), options: [])
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 32, color: color(0x207d93, 0.28).cgColor)
        ctx.setStrokeColor(color(0x4799ae, 0.46).cgColor)
        ctx.setLineWidth(2)
        ctx.addPath(bezel)
        ctx.strokePath()
        ctx.restoreGState()

        // Five tilted bars match the instrument's masthead.
        let top = (canvas.maxY + pad.maxY) / 2
        ctx.saveGState()
        ctx.translateBy(x: 78, y: top)
        ctx.rotate(by: -.pi / 10)
        ctx.setStrokeColor(color(0x65efdc).cgColor)
        ctx.setLineCap(.round)
        ctx.setLineWidth(3.4)
        let lengths: [CGFloat] = [16, 34, 44, 26, 14]
        for (i, length) in lengths.enumerated() {
            let x = CGFloat(i - 2) * 9
            ctx.move(to: CGPoint(x: x, y: -length / 2))
            ctx.addLine(to: CGPoint(x: x, y: length / 2))
        }
        ctx.strokePath()
        ctx.restoreGState()
        text(ctx, "InstruPad", at: 118, y: top, size: 36, tint: 0xe3f1fa, anchor: 0, tracking: -1.1)
        text(ctx, "The Last Light", at: canvas.midX, y: top, size: 42, tint: 0xffefd9, serif: true)
        text(ctx, "Solo Violin  /  Cello  /  Koto", at: pad.maxX, y: top, size: 24, tint: 0xadc7d8, anchor: 1)

        text(ctx, "Finger vibrato", at: pad.minX, y: plot.midY, size: 26, tint: 0xd3e5f1, anchor: 0)
        for (y, label) in [(plot.maxY, "+40¢"), (plot.midY, "0"), (plot.minY, "−40¢")] {
            let middle = y == plot.midY
            ctx.setFillColor(color(0x90cce6, middle ? 0.34 : 0.13).cgColor)
            ctx.fill(CGRect(x: plot.minX, y: y, width: plot.width, height: 1))
            text(ctx, label, at: pad.maxX, y: y, size: 21, tint: 0x96b4c7, anchor: 1)
        }
    }

    private func drawTrace(_ ctx: CGContext, time: Double) {
        let trace = CGMutablePath()
        var previous: CGPoint?
        var current: CGPoint?
        for (i, frame) in history.enumerated() {
            guard let value = frame.cents else {
                current = nil
                continue
            }
            let point = CGPoint(
                x: plot.maxX - CGFloat((time - frame.time) / span) * plot.width,
                y: plot.midY + CGFloat(max(-1, min(1, value / 40))) * plot.height / 2)
            if let last = current, frame.note == history[i - 1].note {
                // A monotone cubic preserves the sampled peaks. Break the
                // stroke at attacks so a new bow never depicts a pitch slide.
                let dy = point.y - last.y
                let dx = (point.x - last.x) / 3
                func slope(_ delta: CGFloat) -> CGFloat {
                    dy * delta > 0 ? (2 * dy * delta / (dy + delta)) / 3 : 0
                }
                var nextDelta = dy
                if i + 1 < history.count, history[i + 1].note == frame.note,
                    let next = history[i + 1].cents
                {
                    nextDelta = CGFloat(next - value) * plot.height / 80
                }
                trace.addCurve(
                    to: point,
                    control1: CGPoint(x: last.x + dx, y: last.y + slope(last.y - (previous?.y ?? last.y))),
                    control2: CGPoint(x: point.x - dx, y: point.y - slope(nextDelta)))
                previous = last
            } else {
                trace.move(to: point)
                previous = nil
            }
            current = point
        }
        ctx.saveGState()
        ctx.clip(to: plot.insetBy(dx: -12, dy: -12))
        ctx.addPath(trace.copy(strokingWithWidth: 4, lineCap: .round, lineJoin: .round, miterLimit: 1))
        ctx.clip()
        let colors = [color(0x709ee6, 0), color(0x55d3f0, 0.7), color(0x54e9d2), color(0xc9fff2)]
        let gradient = CGGradient(colorsSpace: space, colors: colors.map(\.cgColor) as CFArray, locations: nil)!
        ctx.drawLinearGradient(
            gradient, start: CGPoint(x: plot.minX, y: 0), end: CGPoint(x: plot.maxX, y: 0),
            options: [.drawsAfterEndLocation])
        ctx.restoreGState()
        if let current {
            ctx.setShadow(offset: .zero, blur: 14, color: color(0xff854a).cgColor)
            ctx.setFillColor(color(0xffca92).cgColor)
            ctx.fillEllipse(in: CGRect(x: current.x - 6, y: current.y - 6, width: 12, height: 12))
        }
    }
}
