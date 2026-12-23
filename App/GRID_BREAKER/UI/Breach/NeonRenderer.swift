import MetalKit
import simd

/// One quad on the stage. Mirrors `Instance` in BreachShaders.metal.
struct NeonInstance {
    var frame: SIMD4<Float>
    var info: SIMD4<Float>
    var color: SIMD4<Float>
    var params: SIMD4<Float>
}

/// Per-frame constants. Mirrors `Uniforms` in BreachShaders.metal, field by field.
struct NeonUniforms {
    var res = SIMD4<Float>()
    var primary = SIMD4<Float>()
    var secondary = SIMD4<Float>()
    var accent = SIMD4<Float>()
    var background = SIMD4<Float>()
    var coreTint = SIMD4<Float>()
    var wallTint = SIMD4<Float>()
    var core = SIMD4<Float>()
    var board = SIMD4<Float>()
    var motion = SIMD4<Float>()
    var state = SIMD4<Float>()
    var waves = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
    var fx = SIMD4<Float>()
    var flash = SIMD4<Float>()
}

/// Device, library and pipelines are expensive to build and identical for every
/// stage, so they are made once and shared by the menu backdrop and the game.
@MainActor
final class NeonPipelines {
    static let shared = NeonPipelines()

    let device: MTLDevice
    let queue: MTLCommandQueue
    let tunnel, quad, down, up, finish: MTLRenderPipelineState
    /// The signs some daemon sets carry.
    let signs: MTLTexture

    static let sceneFormat = MTLPixelFormat.rgba16Float
    static let screenFormat = MTLPixelFormat.bgra8Unorm

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let signs = GlyphAtlas.make(device) else { return nil }

        func pipeline(_ vertex: String, _ fragment: String, _ format: MTLPixelFormat,
                      source: MTLBlendFactor? = nil, destination: MTLBlendFactor = .zero) throws
            -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.label = fragment
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            let color = d.colorAttachments[0]!
            color.pixelFormat = format
            if let source {
                color.isBlendingEnabled = true
                color.sourceRGBBlendFactor = source
                color.sourceAlphaBlendFactor = source
                color.destinationRGBBlendFactor = destination
                color.destinationAlphaBlendFactor = destination
            }
            return try device.makeRenderPipelineState(descriptor: d)
        }

        do {
            let hdr = Self.sceneFormat
            tunnel = try pipeline("breachScreenVertex", "breachTunnel", hdr)
            quad = try pipeline("breachQuadVertex", "breachQuad", hdr,
                                source: .one, destination: .oneMinusSourceAlpha)
            down = try pipeline("breachScreenVertex", "breachDown", hdr)
            up = try pipeline("breachScreenVertex", "breachUp", hdr, source: .one, destination: .one)
            finish = try pipeline("breachScreenVertex", "breachFinish", Self.screenFormat)
        } catch {
            assertionFailure("Metal pipeline: \(error)")
            return nil
        }
        self.device = device
        self.queue = queue
        self.signs = signs
    }
}

/// Draws one frame: tunnel and instanced crystals into an HDR texture, a bloom
/// pyramid, then shockwaves, aberration and tone mapping onto the screen.
///
/// The drawable always has the native resolution of the display. Only the HDR scene
/// steps down when the GPU cannot keep up, measured in real GPU time per frame.
@MainActor
final class NeonRenderer {
    static let maxInstances = 1600
    private static let inFlight = 3

    private let pipelines: NeonPipelines
    private let slots = DispatchSemaphore(value: inFlight)
    private var buffers: [MTLBuffer] = []
    private var bufferIndex = 0
    private var scene: MTLTexture?
    private var bloom: [MTLTexture] = []
    private var allocated = SIMD2<Int>(0, 0)

    private(set) var quality = 1.0
    /// GPU seconds one frame may take; set from the refresh rate of the display.
    var budget = 1.0 / 60
    private var gpuAverage = 0.0
    private var gpuSamples = 0

    init?() {
        guard let pipelines = NeonPipelines.shared else { return nil }
        self.pipelines = pipelines
        let length = MemoryLayout<NeonInstance>.stride * Self.maxInstances
        for _ in 0..<Self.inFlight {
            guard let buffer = pipelines.device.makeBuffer(length: length, options: .storageModeShared)
            else { return nil }
            buffers.append(buffer)
        }
    }

    private func texture(_ width: Int, _ height: Int) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: NeonPipelines.sceneFormat, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        return pipelines.device.makeTexture(descriptor: d)
    }

    private func allocate(for drawable: CGSize) {
        let size = SIMD2(max(16, Int(drawable.width * quality)), max(16, Int(drawable.height * quality)))
        guard size != allocated else { return }
        allocated = size
        scene = texture(size.x, size.y)
        bloom = []
        var w = size.x, h = size.y
        // Down to roughly 27 rows, so the glow is equally wide on every display.
        while bloom.count < 5 || h > 54 {
            w = max(2, w / 2)
            h = max(2, h / 2)
            guard let level = texture(w, h) else { break }
            bloom.append(level)
            if bloom.count == 9 { break }
        }
    }

    func draw(in view: MTKView, uniforms: NeonUniforms, instances: [NeonInstance]) {
        allocate(for: view.drawableSize)
        guard let scene, !bloom.isEmpty, view.drawableSize.width > 0 else { return }
        slots.wait()
        guard let commands = pipelines.queue.makeCommandBuffer() else {
            slots.signal()
            return
        }
        let semaphore = slots
        commands.addCompletedHandler { [weak self] buffer in
            semaphore.signal()
            let seconds = buffer.gpuEndTime - buffer.gpuStartTime
            DispatchQueue.main.async { self?.pace(seconds) }
        }

        bufferIndex = (bufferIndex + 1) % buffers.count
        let buffer = buffers[bufferIndex]
        let count = min(instances.count, Self.maxInstances)
        instances.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress, count > 0 else { return }
            buffer.contents().copyMemory(from: base, byteCount: count * MemoryLayout<NeonInstance>.stride)
        }
        var u = uniforms

        // Tunnel and crystals share one pass, which tile-based GPUs like.
        if let encoder = encoder(commands, to: scene, load: .dontCare) {
            encoder.setVertexBytes(&u, length: MemoryLayout<NeonUniforms>.stride, index: 0)
            encoder.setFragmentBytes(&u, length: MemoryLayout<NeonUniforms>.stride, index: 0)
            encoder.setRenderPipelineState(pipelines.tunnel)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            if count > 0 {
                encoder.setRenderPipelineState(pipelines.quad)
                encoder.setVertexBuffer(buffer, offset: 0, index: 1)
                encoder.setFragmentTexture(pipelines.signs, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                                       instanceCount: count)
            }
            encoder.endEncoding()
        }

        var source = scene
        for (i, level) in bloom.enumerated() {
            let step = SIMD4<Float>(0.75 / Float(source.width), 0.75 / Float(source.height), i == 0 ? 1 : 0, 0)
            pass(commands, pipelines.down, from: source, to: level, step, load: .dontCare)
            source = level
        }
        for i in stride(from: bloom.count - 1, to: 0, by: -1) {
            let step = SIMD4<Float>(1 / Float(bloom[i].width), 1 / Float(bloom[i].height), 0.85, 0)
            pass(commands, pipelines.up, from: bloom[i], to: bloom[i - 1], step, load: .load)
        }

        // Ask for the drawable as late as possible: that is what keeps touch latency low.
        if let descriptor = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
           let encoder = commands.makeRenderCommandEncoder(descriptor: descriptor) {
            encoder.setRenderPipelineState(pipelines.finish)
            encoder.setFragmentBytes(&u, length: MemoryLayout<NeonUniforms>.stride, index: 0)
            encoder.setFragmentTexture(scene, index: 0)
            encoder.setFragmentTexture(bloom[0], index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            commands.present(drawable)
        }
        commands.commit()
    }

    private func encoder(_ commands: MTLCommandBuffer, to target: MTLTexture,
                         load: MTLLoadAction) -> MTLRenderCommandEncoder? {
        let d = MTLRenderPassDescriptor()
        d.colorAttachments[0].texture = target
        d.colorAttachments[0].loadAction = load
        d.colorAttachments[0].storeAction = .store
        return commands.makeRenderCommandEncoder(descriptor: d)
    }

    private func pass(_ commands: MTLCommandBuffer, _ pipeline: MTLRenderPipelineState,
                      from source: MTLTexture, to target: MTLTexture, _ params: SIMD4<Float>,
                      load: MTLLoadAction) {
        guard let encoder = encoder(commands, to: target, load: load) else { return }
        var p = params
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(source, index: 0)
        encoder.setFragmentBytes(&p, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    /// Every half second or so: spend less if a frame costs more than 80% of its slot,
    /// and climb back only when there is clearly room, so it never flips back and forth.
    private func pace(_ seconds: Double) {
        guard seconds > 0 else { return }
        gpuAverage += seconds
        gpuSamples += 1
        guard gpuSamples >= 40 else { return }
        let load = gpuAverage / Double(gpuSamples) / budget
        gpuAverage = 0
        gpuSamples = 0
        if load > 0.80 {
            quality = max(0.5, quality * 0.85)
        } else if load < 0.40 && quality < 1 {
            quality = min(1, quality / 0.85)
        }
    }
}
