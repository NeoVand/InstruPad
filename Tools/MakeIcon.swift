// Run "swift Tools/MakeIcon.swift" at the project root to rebuild Assets/AppIcon.icns.
// Pass a directory instead to preview PNGs there without repackaging the app icon.
import AppKit

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
    let channels = [16, 8, 0].map { CGFloat((rgb >> $0) & 255) / 255 }
    return CGColor(colorSpace: space, components: channels + [alpha])!
}

func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
}

func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

// Continuous curves with increasingly tight corners on the inset glass.
func squircle(_ inset: CGFloat) -> CGPath {
    let radius = 512 - inset
    let power = 0.415 - (inset - 100) * 0.0014
    func component(_ v: CGFloat) -> CGFloat {
        512 + radius * pow(abs(v), power) * (v < 0 ? -1 : 1)
    }
    let path = CGMutablePath()
    for i in 0..<800 {
        let t = CGFloat(i) * .pi / 400
        let p = point(component(cos(t)), component(sin(t)))
        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
    }
    path.closeSubpath()
    return path
}

// Two families of contour lines cross at the center of the waveform.
func trace(_ t: CGFloat, back: Bool) -> CGPath {
    let p = CGMutablePath()
    let u = back ? t + 1 : t
    let crest = 352 + 134 * u
    let valley = 700 - 127 * u
    let end = 457 + 98 * u
    p.move(to: point(80, 530 + 95 * u))
    p.addCurve(to: point(331 - 27 * u, crest), control1: point(196, 530 + 95 * u),
               control2: point(227 - 28 * u, crest))
    p.addCurve(to: point(524 - 6 * u, valley), control1: point(436, crest),
               control2: point(411 + 15 * u, valley))
    p.addCurve(to: point(755 + 4 * u, end), control1: point(638 + 20 * u, valley),
               control2: point(643, end))
    p.addCurve(to: point(948, 543 + 104 * u), control1: point(851, end),
               control2: point(881, 543 + 104 * u))
    return p
}

func drawIcon() -> CGImage {
    let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8,
                        bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: 1024)
    ctx.scaleBy(x: 1, y: -1)

    func fill(_ outline: CGPath, _ paints: [CGColor], from: CGPoint, to: CGPoint) {
        ctx.saveGState()
        ctx.addPath(outline)
        ctx.clip()
        ctx.drawLinearGradient(gradient(paints), start: from, end: to,
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }
    func metal(_ inset: CGFloat, _ colors: [Int], slope: CGFloat = 0) {
        fill(squircle(inset), colors.map { color($0) },
             from: point(512 - slope, inset), to: point(512 + slope, 1024 - inset))
    }
    func glow(_ center: CGPoint, _ radius: CGFloat, _ paints: [CGColor]) {
        ctx.drawRadialGradient(gradient(paints), startCenter: center, startRadius: 0,
                               endCenter: center, endRadius: radius, options: [])
    }

    // Machined aluminum bezel. The inner bevel reflects light from below.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -16), blur: 28, color: color(0x061221, 0.38))
    ctx.addPath(squircle(100))
    ctx.setFillColor(color(0x60646a))
    ctx.fillPath()
    ctx.restoreGState()
    metal(100, [0xffffff, 0xd1d3d4, 0x8f959d, 0x565a64])
    metal(103, [0xffffff, 0xebeae9, 0xa4a6ad, 0xb9b9ba, 0x75787c], slope: -132)
    metal(110, [0xececea, 0xc5c7c8, 0xfaf9f7, 0xcecdcc, 0xb3b6ba, 0xdedede], slope: 244)
    metal(137, [0x909397, 0xc8c9ca, 0xffffff])
    metal(140, [0x1b222d, 0x242e39, 0x424851, 0x777b7d])
    metal(147, [0x000716, 0x011935, 0x004575, 0x012247, 0x000e22])
    ctx.saveGState()
    ctx.addPath(squircle(147))
    ctx.clip()
    glow(point(564, 593), 440, [color(0x007dc5, 0.65), color(0x023762, 0)])
    glow(point(239, 715), 294, [color(0x004fa4, 0.65), color(0x003355, 0)])

    // Let the highlights accumulate like light from the display.
    ctx.setBlendMode(.screen)
    let turquoise = [0x1ad9fb, 0x3dfff1, 0x239ffc, 0x04c2ff, 0x3afff0, 0x10baff].map { color($0) }
    let cobalt = [0x0089ff, 0x0065fc, 0x328fff, 0x04d5ff, 0x218bff].map { color($0) }
    func light(_ path: CGPath, _ width: CGFloat, _ colors: [CGColor], alpha: CGFloat) {
        let ribbon = path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 2)
        ctx.setAlpha(alpha)
        fill(ribbon, colors, from: point(145, 500), to: point(879, 500))
        ctx.setAlpha(1)
    }
    for back in [true, false] {
        let paints = back ? cobalt : turquoise
        let leading = trace(back ? 1 : 0, back: back)
        for blur: CGFloat in [32, 84] {
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: blur, color: color(back ? 0x007eff : 0x00d7ff, 0.92))
            ctx.addPath(leading)
            ctx.setLineWidth(back ? 16 : 26)
            ctx.setStrokeColor(color(0x000000))
            ctx.strokePath()
            ctx.restoreGState()
        }
        for n in 0...22 {
            let t = CGFloat(n) / 22
            let line = trace(back ? 1 - t : t, back: back)
            light(line, 1 + 3 * pow(1 - t, 4), paints, alpha: 0.82 - 0.53 * t)
        }
        light(leading, back ? 12 : 22, paints, alpha: 1)
        light(leading, back ? 3 : 8, [color(0xeeffff), color(0xc0faff)], alpha: back ? 0.65 : 1)
    }

    let sun = point(634, 316)
    glow(sun, 173, [color(0xe9ff50, 0.7), color(0xb1fc62, 0.16), color(0x3bffc5, 0)])
    ctx.setBlendMode(.normal)
    let disk = CGPath(ellipseIn: CGRect(x: sun.x - 65, y: sun.y - 65, width: 130, height: 130), transform: nil)
    fill(disk, [color(0xfaffad), color(0xe5fc28), color(0xc6f005)],
         from: point(sun.x, sun.y - 65), to: point(sun.x, sun.y + 65))
    ctx.restoreGState()
    return ctx.makeImage()!
}

func writeIcon() throws {
    let fm = FileManager.default
    let preview = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0) }
    let parent = preview ?? fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let set = parent.appendingPathComponent("AppIcon.iconset")
    try fm.createDirectory(at: set, withIntermediateDirectories: true)
    defer { if preview == nil { try? fm.removeItem(at: parent) } }
    let icon = drawIcon()
    for points in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let w = points * scale
            let ctx = CGContext(data: nil, width: w, height: w, bitsPerComponent: 8, bytesPerRow: 0,
                                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.interpolationQuality = .high
            ctx.draw(icon, in: CGRect(x: 0, y: 0, width: w, height: w))
            let png = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
            let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x.png" : ".png")
            try png.write(to: set.appendingPathComponent(name))
        }
    }
    guard preview == nil else { return }
    let tool = Process()
    tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    tool.arguments = ["-c", "icns", "-o", "Assets/AppIcon.icns", set.path]
    try tool.run()
    tool.waitUntilExit()
    if tool.terminationStatus != 0 { exit(tool.terminationStatus) }
}

try writeIcon()
