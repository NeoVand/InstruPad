import Foundation

/// Only the control banks scale with the window. Reserve a real, unscaled
/// rectangle for the sensor first, then lay the controls around its edges.
struct PadLayout {
    let pad: CGRect
    /// A single continuous water simulation under the instrument. Only the
    /// center receives touches. The sides can carry waves under the controls.
    let water: CGRect
    var padFraction: CGFloat { pad.width / water.width }
    let left, right, expression, layers: CGRect
    let readout: CGRect
    let header: CGFloat
    let fit: CGFloat
    let centered: Bool

    init(canvas: CGSize, sensor: CGSize, offset: CGFloat = 0) {
        let w = max(990, canvas.width)
        let h = max(620, canvas.height)
        let u = min(1.35, w / 1600, h / 1000)
        let edge = 21 * u
        let gap = 23 * u
        let top = 88 * u
        header = top - 6 * u
        let bottom = h - 25 * u
        let bank = max(0.195 * w, 303 * u)
        let maxWidth = w - 2 * (bank + edge + gap)
        let maxHeight = bottom - top - 2 * gap - 306 * u
        let factor = min(1, maxWidth / sensor.width, maxHeight / sensor.height)
        fit = factor
        let size = CGSize(width: sensor.width * factor, height: sensor.height * factor)
        // Small external screens and custom sensors need room for the three
        // instrument selectors even when their playing area is very narrow.
        let minimumRack = min(maxWidth, max(size.width, 0.455 * w))
        let spare = max(0, (maxWidth - minimumRack) / 2)
        let shift = max(-spare, min(spare, offset))
        // Let the controls breathe on a wide display. Give back the extra
        // width first if calibration shifts the sensor away from center.
        let rackWidth = max(minimumRack, min(maxWidth - 2 * abs(shift), 0.535 * w))
        centered = abs(shift - offset) < 0.5
        let center = w / 2 + shift
        let x = center - rackWidth / 2
        pad = CGRect(x: center - size.width / 2, y: bottom - size.height, width: size.width, height: size.height)
        let spill = min(size.width * 0.31, (rackWidth - size.width) / 2 + w * 0.09)
        water = pad.insetBy(dx: -spill, dy: 0)
        // Budget the legend from the old inter-bank gaps. Preserve the
        // physical sensor rectangle even on a short screen.
        let stripHeight = min(50, max(31, 45 * u))
        let rackGap = 8 * u
        let above = pad.minY - top - stripHeight - rackGap - 5 * u
        readout = CGRect(x: x, y: pad.minY - stripHeight, width: rackWidth, height: stripHeight)
        let layerHeight = min(192 * u, above * 0.445)
        expression = CGRect(x: x, y: top, width: rackWidth, height: above - layerHeight)
        layers = CGRect(x: x, y: expression.maxY + rackGap, width: rackWidth, height: layerHeight)
        left = CGRect(x: edge, y: top, width: x - gap - edge, height: bottom - top)
        right = CGRect(x: x + rackWidth + gap, y: top, width: w - x - rackWidth - gap - edge, height: bottom - top)
    }
}
