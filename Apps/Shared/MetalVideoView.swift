// The game's picture, drawn with Metal through the user's display filter for the system (SovEmu's
// docs/DISPLAY_FILTERS.md): SovEmu.Android's `StreamView` and `FilterDrawer`, SovEmu.Web's
// `src/lib/filter.ts`. The shader is `Shaders/Filters.metal`, SovEmu's docs/display-filters.glsl in
// Metal.
//
// Its own view rather than WebRTC's `RTCMTLVideoView` (which drew nothing on an Apple TV, nor in
// the simulators, with LiveKit's build) or AVFoundation's sample-buffer layer (which always
// scales linearly and has no place for a shader). Each decoded frame goes straight to the GPU,
// with no scaling or conversion on the CPU: a hardware decoder's NV12 pixel buffer as two Metal
// textures over its own memory (`CVMetalTextureCache`: no copy), a software decoder's I420 (VP8,
// libvpx) as three r8 textures filled from its planes. One full-screen triangle a frame then
// converts YUV to RGB and filters it, one pass into the drawable, presented at once.
//
// Frames are drawn as they arrive, with no pacing of its own (the stream is already paced), but
// never more than one waits for the display: a frame that arrives while the last one has not yet
// been shown is held, and a newer one replaces it, so a stream a little faster than the screen
// (an NES's 60.1 fps on 60 Hz) drops a frame now and then instead of falling further behind.
// The picture is stretched to the view, which the player shapes to the console's: never cropped.
import CoreVideo
import Metal
import QuartzCore
import SovEmuKit
import Synchronization
import UIKit
import WebRTC
import simd

final class MetalVideoView: UIView, RTCVideoRenderer, @unchecked Sendable {
    /// Its own sublayer, so the renderer can hold it from init (a `layerClass` layer exists only
    /// after `super.init`).
    private let metalLayer = CAMetalLayer()
    /// Nil only where there is no Metal (no device the app runs on): nothing is drawn.
    private let renderer: FilterRenderer?

    /// How the picture is drawn. Set on the main thread; the next frame (and the one on screen,
    /// at once) is drawn with it.
    var filter: DisplayFilter = .fallback {
        didSet {
            guard filter != oldValue else { return }
            renderer?.filter = filter
            renderer?.redraw()
        }
    }

    override init(frame: CGRect) {
        renderer = FilterRenderer(layer: metalLayer)
        super.init(frame: frame)
        backgroundColor = .black
        isOpaque = true
        metalLayer.isOpaque = true
        metalLayer.backgroundColor = UIColor.black.cgColor
        layer.addSublayer(metalLayer)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.scale ?? contentScaleFactor
        let pixels = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metalLayer.frame = bounds
        metalLayer.contentsScale = scale
        if pixels.width > 0, pixels.height > 0, metalLayer.drawableSize != pixels { metalLayer.drawableSize = pixels }
        CATransaction.commit()
        renderer?.resized(width: Int(pixels.width), height: Int(pixels.height))
    }

    func setSize(_ size: CGSize) {}

    /// On WebRTC's render thread (the decoder's).
    func renderFrame(_ frame: RTCVideoFrame?) {
        guard let frame else { return }
        renderer?.submit(frame)
    }
}

// MARK: - The renderer

/// The Metal side, made once with the view: the device, its queue, the compiled shader, the
/// pipelines (one per filter and decoder output, each made the first time it is drawn), the
/// sampler, the texture cache and the I420 textures (made again only when the frame's size
/// changes). Nothing is allocated per frame beyond what Metal and CoreVideo hand out for one
/// (the command buffer, a pixel buffer's texture views).
///
/// `@unchecked Sendable`: frames come from WebRTC's render thread, a new filter or size from the
/// main thread, the next frame from the drawable's presented handler. `gate` (a Mutex) holds what
/// they share; `resources` (a Mutex held for the whole draw) everything drawing touches, so
/// draws never overlap, whichever thread starts them.
private final class FilterRenderer: @unchecked Sendable {
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let layer: CAMetalLayer
    /// The shader, compiled from `Filters.metal` in the background as soon as the view is made
    /// (seconds before the first frame); nil until then, and frames are skipped.
    private let library = Mutex<MTLLibrary?>(nil)

    /// What threads hand each other.
    private struct Gate {
        var filter = DisplayFilter.fallback
        /// The newest frame not drawn yet, while a drawn one waits to be shown.
        var pending: RTCVideoFrame?
        /// The last frame received: drawn again when the filter or the size changes.
        var last: RTCVideoFrame?
        /// A drawn frame has not been shown yet: the next waits (`pending`).
        var waiting = false
        /// When `waiting` started: a presented handler that never comes (the app in the
        /// background) holds up the picture for `stuckAfter` at most.
        var waitingSince: TimeInterval = 0
        /// The drawable's size in pixels, as laid out.
        var pixels = (width: 0, height: 0)
    }
    private let gate = Mutex(Gate())
    /// Past it, a frame that has not been shown is taken as never to be.
    private static let stuckAfter: TimeInterval = 0.1

    private let resources: Mutex<Resources>

    init?(layer: CAMetalLayer) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let resources = Resources(device: device) else { return nil }
        self.device = device
        self.queue = queue
        self.layer = layer
        self.resources = Mutex(resources)
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = true
        // One drawable on screen, at most one waiting for it (the gate), and one free: drawing
        // never waits for a drawable.
        layer.maximumDrawableCount = 3
        layer.presentsWithTransaction = false
        compileShader()
    }

    var filter: DisplayFilter {
        get { gate.withLock { $0.filter } }
        set { gate.withLock { $0.filter = newValue } }
    }

    private func compileShader() {
        guard let url = Bundle.main.url(forResource: "Filters", withExtension: "metal", subdirectory: "Shaders"),
              let source = try? String(contentsOf: url, encoding: .utf8) else {
            streamTrace("display filters: Filters.metal is missing from the app")
            return
        }
        // Compiled here rather than by the build, so a build needs no Metal toolchain (Xcode 26
        // downloads it apart); the OS compiles it in tens of milliseconds, long before a frame.
        let options = MTLCompileOptions()
        options.fastMathEnabled = true
        device.makeLibrary(source: source, options: options) { [weak self] library, error in
            guard let self else { return }
            if let error { streamTrace("display filters: the shader did not compile: \(error)") }
            self.library.withLock { $0 = library }
            self.redraw()
        }
    }

    func resized(width: Int, height: Int) {
        let changed = gate.withLock { g in
            defer { g.pixels = (width, height) }
            return g.pixels != (width, height)
        }
        if changed { redraw() }
    }

    /// Draws the last frame again (a new filter, a new size), as a new frame would be.
    func redraw() {
        guard let last = gate.withLock({ $0.last }) else { return }
        submit(last, isNew: false)
    }

    /// A frame to draw: at once, or once the one before it has been shown.
    func submit(_ frame: RTCVideoFrame, isNew: Bool = true) {
        let now = ProcessInfo.processInfo.systemUptime
        let start = gate.withLock { g -> RTCVideoFrame? in
            if isNew { g.last = frame }
            if g.waiting && now - g.waitingSince < Self.stuckAfter {
                g.pending = frame
                return nil
            }
            g.pending = nil
            g.waiting = true
            g.waitingSince = now
            return frame
        }
        if let start { run(start) }
    }

    /// Draws `first`, and whatever is pending while drawing fails; once one is drawn, its
    /// presented handler goes on from there.
    private func run(_ first: RTCVideoFrame) {
        var next: RTCVideoFrame? = first
        while let frame = next {
            let (filter, pixels) = gate.withLock { ($0.filter, $0.pixels) }
            if draw(frame, filter: filter, pixels: pixels) { return }
            next = takePending()
        }
    }

    /// The frame shown: the next, if one came meanwhile.
    private func presented() {
        if let next = takePending() { run(next) }
    }

    private func takePending() -> RTCVideoFrame? {
        gate.withLock { g in
            guard let frame = g.pending else {
                g.waiting = false
                return nil
            }
            g.pending = nil
            g.waitingSince = ProcessInfo.processInfo.systemUptime
            return frame
        }
    }

    /// One frame through the filter into the next drawable, presented as soon as the GPU is done.
    /// False when nothing was drawn (no shader yet, no size yet, no drawable).
    private func draw(_ frame: RTCVideoFrame, filter: DisplayFilter, pixels: (width: Int, height: Int)) -> Bool {
        guard pixels.width > 0, pixels.height > 0, let library = library.withLock({ $0 }) else { return false }
        return resources.withLock { r in
            guard let planes = r.planes(frame.buffer), let pipeline = r.pipeline(filter, planes: planes, library: library),
                  let drawable = layer.nextDrawable(), let commands = queue.makeCommandBuffer() else { return false }
            r.pass.colorAttachments[0].texture = drawable.texture
            guard let encoder = commands.makeRenderCommandEncoder(descriptor: r.pass) else { return false }
            var uniforms = Uniforms(
                sourceSize: planes.size,
                outputSize: SIMD2(Float(drawable.texture.width), Float(drawable.texture.height)),
                uvOrigin: planes.uvOrigin, uvScale: planes.uvScale,
                yuvToRgb: planes.fullRange ? Uniforms.bt601Full : Uniforms.bt601Limited,
                yuvOffset: planes.fullRange ? Uniforms.fullOffset : Uniforms.limitedOffset)
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.setFragmentTexture(planes.luma, index: 0)
            encoder.setFragmentTexture(planes.chromaU, index: 1)
            if let v = planes.chromaV { encoder.setFragmentTexture(v, index: 2) }
            encoder.setFragmentSamplerState(r.sampler, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
            #if targetEnvironment(simulator)
            // The simulators' Metal has no presented handlers: the GPU being done stands in.
            commands.addCompletedHandler { [weak self] _ in self?.presented() }
            #else
            drawable.addPresentedHandler { [weak self] _ in self?.presented() }
            #endif
            commands.present(drawable)
            commands.commit()
            return true
        }
    }
}

// MARK: - What drawing holds

/// The frame's planes as textures, and how to read them.
private struct Planes {
    let luma: MTLTexture
    /// NV12: CbCr; I420: U.
    let chromaU: MTLTexture
    /// I420 only: V.
    let chromaV: MTLTexture?
    /// The frame in pixels: `sourceSize`.
    let size: SIMD2<Float>
    /// The frame inside its textures (a decoder's buffer may be padded, and cropped back).
    let uvOrigin: SIMD2<Float>
    let uvScale: SIMD2<Float>
    let fullRange: Bool
}

/// The shader's `Uniforms`, laid out the same (96 bytes: SIMD3 and the 3×3 matrix's columns
/// are 16-byte aligned on both sides).
private struct Uniforms {
    var sourceSize: SIMD2<Float>
    var outputSize: SIMD2<Float>
    var uvOrigin: SIMD2<Float>
    var uvScale: SIMD2<Float>
    var yuvToRgb: simd_float3x3
    var yuvOffset: SIMD3<Float>

    // BT.601, what SovEmu's encoders write (`SovEmu.Media`'s `yuv`). Columns: Y, Cb, Cr.
    /// Video range: Y in 16…235, Cb and Cr in 16…240.
    static let bt601Limited = simd_float3x3(
        SIMD3(1.164384, 1.164384, 1.164384), SIMD3(0, -0.391762, 2.017232), SIMD3(1.596027, -0.812968, 0))
    static let limitedOffset = SIMD3<Float>(16.0 / 255.0, 128.0 / 255.0, 128.0 / 255.0)
    /// Full range: all of 0…255.
    static let bt601Full = simd_float3x3(SIMD3(1, 1, 1), SIMD3(0, -0.344136, 1.772), SIMD3(1.402, -0.714136, 0))
    static let fullOffset = SIMD3<Float>(0, 128.0 / 255.0, 128.0 / 255.0)
}

/// Everything a draw touches, kept from one frame to the next. Used under `resources`' lock only.
private struct Resources {
    let device: MTLDevice
    /// Linear and clamped to the edge, as the reference's `frame()` is sampled.
    let sampler: MTLSamplerState
    let textureCache: CVMetalTextureCache
    /// Reused for every frame: only its target changes. The triangle covers every pixel, so
    /// what was there is not loaded.
    let pass: MTLRenderPassDescriptor
    private var vertex: MTLFunction?
    /// One per filter and decoder output (`index`), made the first time each is drawn.
    private var pipelines = [MTLRenderPipelineState?](repeating: nil, count: DisplayFilter.allCases.count * 2)
    /// A few frames' textures in turn, so a frame's are never written while the GPU may still
    /// be reading them for an earlier one. `slot` is the next.
    private static let ring = 3
    private var i420 = [(y: MTLTexture, u: MTLTexture, v: MTLTexture)?](repeating: nil, count: ring)
    /// A hardware decoder's buffer's texture views, kept until the ring comes round (the GPU is
    /// long done with them by then); their buffers stay alive with them.
    private var held = [(CVMetalTexture, CVMetalTexture)?](repeating: nil, count: ring)
    private var slot = 0

    init?(device: MTLDevice) {
        let sampling = MTLSamplerDescriptor()
        sampling.minFilter = .linear
        sampling.magFilter = .linear
        sampling.sAddressMode = .clampToEdge
        sampling.tAddressMode = .clampToEdge
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        guard let sampler = device.makeSamplerState(descriptor: sampling), let cache else { return nil }
        self.device = device
        self.sampler = sampler
        textureCache = cache
        pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
    }

    /// The pipeline drawing `filter` from NV12 or I420, made on first use.
    mutating func pipeline(_ filter: DisplayFilter, planes: Planes, library: MTLLibrary) -> MTLRenderPipelineState? {
        let three = planes.chromaV != nil
        let index = filter.shaderIndex * 2 + (three ? 1 : 0)
        if let made = pipelines[index] { return made }
        if vertex == nil { vertex = library.makeFunction(name: "filterVertex") }
        let constants = MTLFunctionConstantValues()
        var number = Int32(filter.shaderIndex)
        var planar = three
        constants.setConstantValue(&number, type: .int, index: 0)
        constants.setConstantValue(&planar, type: .bool, index: 1)
        do {
            let describe = MTLRenderPipelineDescriptor()
            describe.vertexFunction = vertex
            describe.fragmentFunction = try library.makeFunction(name: "filterFragment", constantValues: constants)
            describe.colorAttachments[0].pixelFormat = .bgra8Unorm
            let made = try device.makeRenderPipelineState(descriptor: describe)
            pipelines[index] = made
            return made
        } catch {
            streamTrace("display filters: no pipeline for \(filter): \(error)")
            return nil
        }
    }

    /// The frame's planes as textures, the next slot of the ring.
    mutating func planes(_ buffer: RTCVideoFrameBuffer) -> Planes? {
        slot = (slot + 1) % Self.ring
        if let native = buffer as? RTCCVPixelBuffer, let planes = nv12(native) { return planes }
        return i420(buffer.toI420())
    }

    /// A hardware decoder's 8-bit NV12 buffer, read where it is; nil for any other format (the
    /// caller converts it to I420).
    private mutating func nv12(_ native: RTCCVPixelBuffer) -> Planes? {
        let buffer = native.pixelBuffer
        let format = CVPixelBufferGetPixelFormatType(buffer)
        guard format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                || format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
              CVPixelBufferGetPlaneCount(buffer) == 2 else { return nil }
        func texture(_ plane: Int, _ format: MTLPixelFormat) -> CVMetalTexture? {
            var made: CVMetalTexture?
            CVMetalTextureCacheCreateTextureFromImage(
                nil, textureCache, buffer, nil, format, CVPixelBufferGetWidthOfPlane(buffer, plane),
                CVPixelBufferGetHeightOfPlane(buffer, plane), plane, &made)
            return made
        }
        guard let y = texture(0, .r8Unorm), let cbcr = texture(1, .rg8Unorm),
              let luma = CVMetalTextureGetTexture(y), let chroma = CVMetalTextureGetTexture(cbcr) else { return nil }
        held[slot] = (y, cbcr)
        let (width, height) = (Float(CVPixelBufferGetWidth(buffer)), Float(CVPixelBufferGetHeight(buffer)))
        let crop = SIMD2(Float(native.cropWidth), Float(native.cropHeight))
        return Planes(
            luma: luma, chromaU: chroma, chromaV: nil, size: crop,
            uvOrigin: SIMD2(Float(native.cropX) / width, Float(native.cropY) / height),
            uvScale: crop / SIMD2(width, height),
            fullRange: format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
    }

    /// A software decoder's I420 (video range, as libvpx and SovEmu's encoders give it), each
    /// plane copied into its texture of this slot as it is (the textures made again only for a
    /// new size).
    private mutating func i420(_ frame: RTCI420BufferProtocol) -> Planes? {
        let (width, height) = (Int(frame.width), Int(frame.height))
        let (cw, ch) = (Int(frame.chromaWidth), Int(frame.chromaHeight))
        guard width > 0, height > 0 else { return nil }
        let fits = i420[slot].map { $0.y.width == width && $0.y.height == height && $0.u.width == cw && $0.u.height == ch }
        if fits != true {
            guard let y = plane(width, height), let u = plane(cw, ch), let v = plane(cw, ch) else { return nil }
            i420[slot] = (y, u, v)
        }
        guard let set = i420[slot] else { return nil }
        held[slot] = nil
        set.y.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: frame.dataY,
                      bytesPerRow: Int(frame.strideY))
        set.u.replace(region: MTLRegionMake2D(0, 0, cw, ch), mipmapLevel: 0, withBytes: frame.dataU,
                      bytesPerRow: Int(frame.strideU))
        set.v.replace(region: MTLRegionMake2D(0, 0, cw, ch), mipmapLevel: 0, withBytes: frame.dataV,
                      bytesPerRow: Int(frame.strideV))
        return Planes(
            luma: set.y, chromaU: set.u, chromaV: set.v, size: SIMD2(Float(width), Float(height)),
            uvOrigin: .zero, uvScale: .one, fullRange: false)
    }

    private func plane(_ width: Int, _ height: Int) -> MTLTexture? {
        let describe = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .r8Unorm, width: width, height: height, mipmapped: false)
        describe.usage = .shaderRead
        describe.storageMode = .shared
        return device.makeTexture(descriptor: describe)
    }
}
