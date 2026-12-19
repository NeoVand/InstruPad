import CoreText
import MetalKit
import SwiftUI
import simd

struct Ocean: NSViewRepresentable {
    let studio: Studio
    let padFraction: CGFloat
    func makeNSView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.layer?.isOpaque = false
        context.coordinator.padFraction = Float(padFraction)
        view.delegate = context.coordinator
        // A display link can be unavailable on a virtual screen or a headless
        // Mac. Drive renders explicitly on the same run loop as the touch state.
        view.isPaused = true
        context.coordinator.connect(view)
        return view
    }
    func updateNSView(_ view: MTKView, context: Context) {
        context.coordinator.padFraction = Float(padFraction)
    }
    func makeCoordinator() -> Water { Water(studio) }
}

/// One contact's filtered surface state. Dynamics use the calibrated level,
/// timbre the same eight partials and envelope controls as the synth. The
/// slower positions trail the fingertip to advect its wake after a stroke.
private struct Wake {
    var point, drift, trail: SIMD2<Float>
    var motion = SIMD2<Float>.zero
    var spectrum = SIMD8<Float>.zero
    var color = SIMD4<Float>.zero
    var pitch: Float, note: Float, seed: Float
    var amplitude: Float = 0, level: Float = 0, bend: Float = 0, speed: Float = 0
    var area: Float = 0, depth: Float = 0, phase: Float = 0
    var footprint: ContactFootprint?
    var blend: Float = 0
    var click: Float = 0
    var live = true
    var released = false

    init(_ hit: Hit, split: Bool) {
        point = SIMD2(Float(hit.x), Float(1 - hit.displayY(split: split)))
        drift = point
        trail = point
        pitch = Float(hit.soundingPitch)
        note = Float(hit.pitch.rounded())
        seed = Float(hit.id % 67) * 1.3247
    }

    mutating func follow(_ hit: Hit, split: Bool, live: Bool, dt: Float) {
        self.live = live
        released = false
        let input = SIMD2(Float(hit.x), Float(1 - hit.displayY(split: split)))
        let k = 1 - exp(-dt / 0.038)
        motion += (simd_clamp((input - point) / dt, SIMD2(repeating: -2), SIMD2(repeating: 2)) - motion) * k
        point = input
        drift += (point - drift) * (1 - exp(-dt / 0.075))
        trail += (drift - trail) * (1 - exp(-dt / 0.11))
        pitch = Float(hit.soundingPitch)
        note = Float(hit.pitch.rounded())
        bend = min(1, max(-1, (pitch - note) * 2))
        footprint = hit.neural?.footprint
        blend = hit.neural?.areaBlend ?? 0
        click = Float(hit.neural?.click?.stage ?? 0)
        let c = hit.neural?.color
        let mix = c?.mix ?? 0
        let pulse = 1 - (c?.tremolo ?? 0) * (1 - (c?.pulse ?? 1)) * mix
        let sweep = (c?.motionPulse ?? 0) * mix
        let weight =
            sqrt(Float(unit(hit.touch?.level ?? hit.pressure))) * pulse * (1 + sweep * (0.296 - 0.145 * sweep))
        level += (weight - level) * (1 - exp(-dt / 0.021))
        amplitude += (1 - amplitude) * (1 - exp(-dt / 0.047))
        area += ((hit.neural?.area ?? 0) - area) * k
        let pressureDepth = max(hit.neural?.deep ?? 0, hit.neural?.aftertouch ?? 0)
        depth += (pressureDepth - depth) * k
        speed += ((c?.speed ?? 0) - speed) * k
        var target = SIMD4(c?.focus ?? 0, c?.width ?? 0, c?.grain ?? 0, c?.bloom ?? 0) * mix
        target.x = min(1, max(0, target.x + (c?.motionTone ?? 0) * mix * 0.36))
        target.y = min(1, max(0, target.y + (c?.motionPan ?? 0) * mix * 0.34))
        target.y += (c?.bodyLayer ?? 0) * 0.35
        target.z += (c?.airLayer ?? 0) * 0.33
        color += (target - color) * k
        if let tone = hit.neural {
            spectrum += (tone.partials * mix - spectrum) * k
        }
    }

    mutating func release(dt: Float) {
        released = true
        amplitude *= exp(-dt / 0.085)
        motion *= exp(-dt / 0.09)
        bend *= exp(-dt / 0.05)
        speed *= exp(-dt / 0.11)
    }

    mutating func advance(_ dt: Float) {
        // A slow, continuous phase related to pitch, never an audio-rate
        // waveform sampled at the display rate.
        phase += dt * (2.7 * exp2((pitch - 60) / 36) + speed * 1.6)
        if phase > 2 * .pi { phase -= 2 * .pi }
    }

    func write(to data: inout [SIMD4<Float>], at i: Int, size: SIMD2<Float>, scale: Float, map: Keymap) {
        // A unit-determinant stretch preserves projected area on rotation.
        // Convert the sensor's Y-up angle to the screen's Y-down coordinates.
        let axis = Float(-(footprint?.angle ?? 0))
        let normal = SIMD2(cos(axis), sin(axis))
        let aspect = footprint.map { Float(sqrt(min(2.7, $0.major / $0.minor))) } ?? 1
        let span = footprint.map { Float(unit((sqrt($0.major * $0.minor) - 4) / 14)) } ?? area
        let base = (live ? Float(18) : 15) + span * 15 + level * 2.4 + color.w * 1.2
        let r = max(base, (live ? 16 : 14) * aspect)
        let radius = min(r, size.x / (scale * 20)) * scale
        // Keep the water impulse in exact sensor coordinates. Only the
        // glyph-bearing lens needs a small optical inset at the very edge.
        data[i] = SIMD4(point.x, point.y, level, amplitude)
        data[i + 1] = color
        data[i + 2] = SIMD4(motion.x, motion.y, speed, bend)
        data[i + 3] = SIMD4(depth, phase, released ? 0 : (live ? 1 : -1), radius)
        data[i + 4] = spectrum.lowHalf
        data[i + 5] = spectrum.highHalf
        data[i + 6] = SIMD4(click, area, seed, Float(NoteSpelling.glyph(map, Int(note))))
        data[i + 7] = SIMD4(drift.x, drift.y, trail.x, trail.y)
        data[i + 8] = SIMD4(normal.x, normal.y, footprint == nil ? 0 : aspect, blend)
    }
}

/// Rasterize SF note names once, optically centred using their ink bounds.
/// Compositing the glyph and the meniscus together keeps even a fast slide
/// locked to the same display frame. No text layout on contact updates.
private func noteAtlas(_ device: MTLDevice) -> MTLTexture? {
    let w = 128
    let h = 64
    let width = 16 * w
    let height = ((NoteSpelling.glyphs.count + 15) / 16) * h
    guard
        let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { return nil }
    let font = NSFont.systemFont(ofSize: 44, weight: .semibold)
    for (n, name) in NoteSpelling.glyphs.enumerated() {
        let label = NSAttributedString(
            string: name, attributes: [.font: font, .foregroundColor: NSColor.white])
        let line = CTLineCreateWithAttributedString(label)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let x = CGFloat((n % 16) * w + w / 2)
        let y = CGFloat((n / 16) * h + h / 2)
        ctx.saveGState()
        ctx.translateBy(x: x, y: y)
        let scale = min(1, CGFloat(w - 6) / bounds.width)
        ctx.scaleBy(x: scale, y: scale)
        ctx.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .r8Unorm, width: width, height: height, mipmapped: false)
    descriptor.usage = .shaderRead
    guard let tex = device.makeTexture(descriptor: descriptor), let pixels = ctx.data else { return nil }
    tex.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: pixels, bytesPerRow: width)
    return tex
}

private func lagoonBed(_ device: MTLDevice) -> MTLTexture? {
    let url =
        Bundle.main.url(forResource: "Lagoon", withExtension: "jpg")
        ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Assets/Lagoon.jpg")
    let options: [MTKTextureLoader.Option: Any] = [
        .SRGB: false, .origin: MTKTextureLoader.Origin.topLeft, .generateMipmaps: true,
        .textureUsage: MTLTextureUsage.shaderRead.rawValue,
    ]
    if let tex = try? MTKTextureLoader(device: device).newTexture(URL: url, options: options) {
        return tex
    }
    // A one-texel bed selects the procedural depth gradient in a bare build.
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
    guard let tex = device.makeTexture(descriptor: d) else { return nil }
    var zero: UInt32 = 0
    tex.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &zero, bytesPerRow: 4)
    return tex
}

/// Each triangle carries a fixed patch of sunlight. Light accumulates where
/// projected patches overlap, including back-facing folds of the ray mesh.
struct CausticProjector {
    private let state: MTLRenderPipelineState
    private let samples: Int

    init(device: MTLDevice, library: MTLLibrary, samples: Int = 1) throws {
        self.samples = samples
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.rasterSampleCount = samples
        descriptor.vertexFunction = library.makeFunction(name: "solarRay")
        descriptor.fragmentFunction = library.makeFunction(name: "irradiance")
        let color = descriptor.colorAttachments[0]!
        color.pixelFormat = .rg16Float
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.destinationRGBBlendFactor = .one
        state = try device.makeRenderPipelineState(descriptor: descriptor)
    }

    // A nearly folded ray sheet can be much thinner than a pixel. Sample
    // its coverage on tile memory, resolving only the final light texture.
    func coverage(for light: MTLTexture) -> MTLTexture? {
        guard samples > 1 else { return nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rg16Float, width: light.width, height: light.height, mipmapped: false)
        d.textureType = .type2DMultisample
        d.sampleCount = samples
        d.usage = .renderTarget
        d.storageMode = .memoryless
        return light.device.makeTexture(descriptor: d)
    }

    func encode(
        _ buffer: MTLCommandBuffer, parameters: [SIMD4<Float>], surface: MTLTexture,
        forcing: MTLTexture, into light: MTLTexture, coverage: MTLTexture? = nil, wind: Float = 1
    ) -> Bool {
        let pass = MTLRenderPassDescriptor()
        guard samples == (coverage?.sampleCount ?? 1) else { return false }
        pass.colorAttachments[0].texture = coverage ?? light
        if coverage != nil { pass.colorAttachments[0].resolveTexture = light }
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].storeAction = coverage == nil ? .store : .multisampleResolve
        guard let rays = buffer.makeRenderCommandEncoder(descriptor: pass) else { return false }
        rays.label = "Project water caustics"
        rays.setRenderPipelineState(state)
        rays.setVertexBytes(parameters, length: parameters.count * MemoryLayout<SIMD4<Float>>.stride, index: 0)
        // Continue the incident wave field past the bezel to light the edges.
        let border = 14
        var optics = SIMD4(Float(border), wind, Float(light.width), Float(light.height))
        rays.setVertexBytes(&optics, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
        rays.setVertexTexture(surface, index: 0)
        rays.setVertexTexture(forcing, index: 1)
        rays.drawPrimitives(
            type: .triangleStrip, vertexStart: 0, vertexCount: 2 * (surface.width + 2 * border + 1),
            instanceCount: surface.height + 2 * border)
        rays.endEncoding()
        return true
    }
}

final class Water: NSObject, MTKViewDelegate {
    let studio: Studio
    // Full width for standalone movie exports. On the deck, project the
    // sensor onto the center of a larger body of water before the simulation.
    var padFraction: Float = 1
    private var queue: MTLCommandQueue?
    private var refract: MTLRenderPipelineState?
    private var composite: MTLRenderPipelineState?
    private var image: MTLTexture?
    private let start = CACurrentMediaTime()
    // Also allow rendering at a specific point in an offline performance.
    var frameTime: TimeInterval?
    private var timer: Timer?
    private var last = 0.0

    func connect(_ view: MTKView) {
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak view, weak self] t in
            guard let self, let view else {
                t.invalidate()
                return
            }
            // Drive the main-thread instruments and the water from the
            // same run-loop tick. No timer per dial, curve, or hand display.
            guard let window = view.window else { return }
            let time = ProcessInfo.processInfo.systemUptime
            MainActor.assumeIsolated { self.studio.lights.sample(self.studio, at: time) }
            guard window.occlusionState.contains(.visible) else { return }
            let now = CACurrentMediaTime()
            if studio.hits.isEmpty && !studio.loop.playing && ripples.isEmpty
                && !studio.clicks.isAnimating(at: time) && now - last < 0.039
            {
                return
            }
            last = now
            view.draw()
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    deinit { timer?.invalidate() }
    private var ripples = [Int: Wake]()
    private var field: MTLComputePipelineState?
    private var propagate: MTLComputePipelineState?
    private var meniscus: MTLRenderPipelineState?
    private var labels: MTLTexture?
    private var bed, forcing, surface, next, light, coverage: MTLTexture?
    private var projector: CausticProjector?
    private var reset = true
    private let flight = DispatchSemaphore(value: 2)
    var clickPreviewTime: Double?
    private var previousFrame = 0.0
    private var glow: Float = 0
    private(set) var offlineGPUTime: Double?

    init(_ studio: Studio) {
        self.studio = studio
        super.init()
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        queue = device.makeCommandQueue()
        labels = noteAtlas(device)
        bed = lagoonBed(device)
        let url =
            Bundle.main.url(forResource: "Ocean", withExtension: "metal")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Assets/Ocean.metal")
        do {
            let library = try device.makeLibrary(source: String(contentsOf: url, encoding: .utf8), options: nil)
            func pipeline(_ vertex: String, _ fragment: String, hdr: Bool = false) throws -> MTLRenderPipelineState {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = library.makeFunction(name: vertex)
                d.fragmentFunction = library.makeFunction(name: fragment)
                let color = d.colorAttachments[0]!
                color.pixelFormat = hdr ? .rgba16Float : .bgra8Unorm
                color.isBlendingEnabled = fragment == "lens"
                color.sourceRGBBlendFactor = .one
                color.destinationRGBBlendFactor = .oneMinusSourceAlpha
                if fragment == "lens" {
                    color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                }
                return try device.makeRenderPipelineState(descriptor: d)
            }
            if let kernel = library.makeFunction(name: "wakeField") {
                field = try device.makeComputePipelineState(function: kernel)
            }
            if let kernel = library.makeFunction(name: "propagate") {
                propagate = try device.makeComputePipelineState(function: kernel)
            }
            let tiled = device.supportsFamily(.apple1) && device.supportsTextureSampleCount(4)
            projector = try CausticProjector(device: device, library: library, samples: tiled ? 4 : 1)
            meniscus = try pipeline("contact", "lens")
            refract = try pipeline("contour", "glint", hdr: true)
            composite = try pipeline("plane", "sea")
        } catch { NSLog("Ocean renderer: %@", String(describing: error)) }
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { image = nil }
    private func parameters(size: CGSize, scale: Float, columns: Int, rows: Int, dt: Float) -> [SIMD4<Float>] {
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let now = frameTime ?? (CACurrentMediaTime() - start)
        let notes = studio.surfaceNotes
        let active = Set(notes.map(\.id))
        let live = Set(studio.hits.values.map(\.id))
        for id in ripples.keys where !active.contains(id) {
            ripples[id]?.release(dt: dt)
            if (ripples[id]?.amplitude ?? 0) < 0.01 { ripples[id] = nil }
        }
        let split = studio.splitOctaves
        for hit in notes {
            ripples[hit.id, default: Wake(hit, split: split)].follow(hit, split: split, live: live.contains(hit.id), dt: dt)
        }
        if !reduce { for id in ripples.keys { ripples[id]?.advance(dt) } }
        let ordered = ripples.sorted { a, b in
            if a.value.released != b.value.released { return b.value.released }
            if a.value.released { return a.value.amplitude > b.value.amplitude }
            if a.value.live != b.value.live { return a.value.live }
            return a.key > b.key
        }.prefix(26)
        let playing = ordered.prefix { !$0.value.released }.count
        let w = Float(size.width)
        let h = Float(size.height)
        let map = studio.keymap
        // Three scene vectors, eleven lane vectors, nine per voice. Kept
        // under Metal's 4 KB inline data limit even for a dense overdub.
        var data = [SIMD4<Float>](repeating: .zero, count: 14 + 9 * ordered.count)
        glow += (Float(unit(studio.peak)) - glow) * (1 - exp(-dt / 0.10))
        data[0] = SIMD4(reduce ? 0 : Float(now), w, h, reduce ? 0 : glow)
        data[1] = SIMD4(Float(columns), Float(rows), Float(ordered.count), scale)
        data[2] = SIMD4(Float(playing), Float(map.count), padFraction, reduce ? 1 : 0)
        let lower = LaneSignal.read(map, notes, upperRow: split ? false : nil)
        let upper = split ? LaneSignal.read(map, notes, upperRow: true) : []
        for (i, lane) in lower.enumerated() {
            data[i + 3] = SIMD4(Float(lane.pitch % 12), lane.packed, split ? upper[i].packed : 0, split ? 1 : 0)
        }
        for (i, entry) in ordered.enumerated() {
            let slot = i < playing ? playing - i - 1 : i
            entry.value.write(to: &data, at: 14 + slot * 9, size: SIMD2(w * padFraction, h), scale: scale, map: map)
        }
        let firstClick = data.count + 1
        studio.clicks.write(to: &data, at: clickPreviewTime ?? ProcessInfo.processInfo.systemUptime)
        if padFraction < 1 {
            // Transform each x once, including both ends of the trail. This
            // keeps the wake, click ripple and lens at the same physical point.
            for i in stride(from: 14, to: firstClick - 1, by: 9) {
                data[i].x = waterX(data[i].x)
                data[i + 7].x = waterX(data[i + 7].x)
                data[i + 7].z = waterX(data[i + 7].z)
            }
            for i in firstClick..<data.count { data[i].x = waterX(data[i].x) }
        }
        return data
    }

    func waterX(_ x: Float) -> Float { 0.5 + (x - 0.5) * padFraction }

    func draw(in view: MTKView) {
        guard let device = view.device, let field, let propagate, let bed, let refract, let meniscus, let labels,
            let composite, let projector,
            let buffer = queue?.makeCommandBuffer(), flight.wait(timeout: .now()) == .success
        else { return }
        var submitted = false
        defer { if !submitted { flight.signal() } }
        let size = view.drawableSize
        guard size.width > 0, size.height > 0, view.bounds.width > 0,
            let output = view.currentRenderPassDescriptor, let screen = view.currentDrawable
        else { return }
        let scale = Float(size.width / view.bounds.width)
        let columns = min(640, max(128, Int(view.bounds.width * 0.59)))
        let rows = max(72, Int(CGFloat(columns) * size.height / size.width))
        if image == nil || columns != surface?.width || rows != surface?.height {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba16Float, width: Int(size.width), height: Int(size.height), mipmapped: true)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            image = device.makeTexture(descriptor: d)
            let grid = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rg16Float, width: columns, height: rows, mipmapped: false)
            grid.usage = [.shaderRead, .shaderWrite]
            grid.storageMode = .private
            surface = device.makeTexture(descriptor: grid)
            next = device.makeTexture(descriptor: grid)
            grid.pixelFormat = .rgba16Float
            forcing = device.makeTexture(descriptor: grid)
            let projection = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rg16Float, width: 2 * columns, height: 2 * rows, mipmapped: false)
            projection.storageMode = .private
            projection.usage = [.renderTarget, .shaderRead]
            light = device.makeTexture(descriptor: projection)
            coverage = light.flatMap { projector.coverage(for: $0) }
            reset = true
        }
        guard let image, let forcing, let light, var current = surface, var scratch = next else { return }
        let now = CACurrentMediaTime() - start
        let dt = frameTime == nil ? Float(min(0.08, max(0.001, now - previousFrame))) : 1.0 / 60
        previousFrame = now
        let data = parameters(size: size, scale: scale, columns: columns, rows: rows, dt: dt)
        let bytes = data.count * MemoryLayout<SIMD4<Float>>.stride
        let playing = Int(data[2].x)

        guard let kernel = buffer.makeComputeCommandEncoder() else { return }
        kernel.setComputePipelineState(field)
        kernel.setBytes(data, length: bytes, index: 0)
        kernel.setTexture(forcing, index: 0)
        let groups = MTLSize(width: (columns + 15) / 16, height: (rows + 7) / 8, depth: 1)
        let threads = MTLSize(width: 16, height: 8, depth: 1)
        kernel.dispatchThreadgroups(groups, threadsPerThreadgroup: threads)
        kernel.setComputePipelineState(propagate)
        // Subdivide a missed frame rather than increasing the wave velocity
        // beyond the finite-difference stability bound.
        let steps = min(6, max(1, Int((dt * 120).rounded())))
        for step in 0..<steps {
            var clear: UInt32 = reset && step == 0 ? 1 : 0
            kernel.setBytes(&clear, length: MemoryLayout<UInt32>.stride, index: 1)
            kernel.setTexture(current, index: 1)
            kernel.setTexture(scratch, index: 2)
            kernel.dispatchThreadgroups(groups, threadsPerThreadgroup: threads)
            swap(&current, &scratch)
        }
        kernel.endEncoding()
        guard projector.encode(
            buffer, parameters: data, surface: current, forcing: forcing, into: light, coverage: coverage)
        else { return }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = image
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let waves = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        waves.setRenderPipelineState(refract)
        waves.setFragmentBytes(data, length: bytes, index: 0)
        waves.setFragmentTexture(current, index: 0)
        waves.setFragmentTexture(bed, index: 1)
        waves.setFragmentTexture(light, index: 2)
        waves.setFragmentTexture(forcing, index: 3)
        waves.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        waves.endEncoding()
        let blit = buffer.makeBlitCommandEncoder()
        blit?.generateMipmaps(for: image)
        blit?.endEncoding()
        guard let post = buffer.makeRenderCommandEncoder(descriptor: output) else { return }
        post.setRenderPipelineState(composite)
        post.setFragmentTexture(image, index: 0)
        post.setFragmentBytes(data, length: bytes, index: 0)
        post.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if playing > 0 {
            post.setRenderPipelineState(meniscus)
            post.setVertexBytes(data, length: bytes, index: 0)
            post.setFragmentTexture(labels, index: 1)
            post.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: playing)
        }
        post.endEncoding()
        buffer.present(screen)
        buffer.addCompletedHandler { [flight] _ in flight.signal() }
        reset = false
        surface = current
        next = scratch
        submitted = true
        buffer.commit()
        if frameTime != nil {
            buffer.waitUntilCompleted()
            offlineGPUTime = buffer.status == .completed ? buffer.gpuEndTime - buffer.gpuStartTime : nil
        }
    }
}
