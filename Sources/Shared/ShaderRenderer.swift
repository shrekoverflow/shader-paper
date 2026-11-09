import AppKit
import Metal
import CoreVideo
import AVFoundation
import IOSurface

enum LocalDaylight {
    /// Civil time follows the Mac's time zone and daylight-saving changes.
    /// This is an artistic day cycle, not a calculation of local sunrise.
    static func hour(at date: Date = Date(), calendar: Calendar = .autoupdatingCurrent) -> Float {
        let parts = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        return normalized(Float(Double(parts.hour ?? 12) + Double(parts.minute ?? 0) / 60
            + (Double(parts.second ?? 0) + Double(parts.nanosecond ?? 0) / 1_000_000_000) / 3600))
    }

    static func normalized(_ hour: Float) -> Float {
        guard hour.isFinite else { return 12 }
        let wrapped = hour.truncatingRemainder(dividingBy: 24)
        return wrapped < 0 ? wrapped + 24 : wrapped
    }
}

/// Adapts every DriftView shader without inspecting or rewriting its source:
/// vertex_main / fragment_main, fullscreen triangle, Float time at buffer(0).
/// Time-aware artwork can also read a Float local hour at fragment buffer(1).
/// The half-float artwork is converted into an IOSurface-backed display frame
/// that remains valid in WallpaperAgent after the renderer's timer stops.
final class ShaderKernel {
    let program: ShaderProgram
    var device: MTLDevice { program.device }
    let queue: MTLCommandQueue
    var usesLocalTime: Bool { program.usesLocalTime }
    private(set) var lastGPUSeconds: TimeInterval = 0
    /// Duration of the most recent successful static build, retained across cached frames.
    private(set) var lastStaticSeconds: TimeInterval = 0
    private(set) var lastStaticGPUSeconds: TimeInterval = 0
    private(set) var staticRenderCount = 0
    private(set) var lastStaticTileCount = 0
    private(set) var staticTargets = [MTLTexture]()
    private var staticSize = CGSize.zero
    private let staticTileSize: Int
    private var artPipeline: MTLRenderPipelineState { program.artPipeline }
    private var displayPipeline: MTLRenderPipelineState { program.displayPipeline }
    private var cache: CVMetalTextureCache!
    private var pool: CVPixelBufferPool!
    private var art: MTLTexture!
    private var dimensions = CGSize.zero

    convenience init(source: URL) throws {
        try self.init(program: ShaderProgram(source: source))
    }

    init(program: ShaderProgram, staticTileSize: Int = 512) throws {
        guard staticTileSize > 0 else { throw failure("Static tile size must be positive") }
        self.staticTileSize = staticTileSize
        self.program = program
        guard let queue = program.device.makeCommandQueue() else { throw failure("Metal is unavailable") }
        self.queue = queue
        guard CVMetalTextureCacheCreate(nil, nil, program.device, nil, &cache) == kCVReturnSuccess else {
            throw failure("Could not create a shared display surface")
        }
    }

    /// size is the actual render size; nativeSize is the surface's full backing size.
    /// Omit nativeSize for thumbnails and other renders without adaptive resolution.
    func frame(time: Double, size: CGSize, localHour: Float = 12,
               nativeSize: CGSize? = nil) throws -> CVPixelBuffer {
        let w = max(2, Int(size.width)), h = max(2, Int(size.height))
        let native = nativeSize ?? size
        try prepareStatic(width: max(2, Int(native.width)), height: max(2, Int(native.height)))
        if dimensions != CGSize(width: w, height: h) {
            dimensions = CGSize(width: w, height: h)
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: w, height: h, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
            art = device.makeTexture(descriptor: d)
            guard art != nil else { throw failure("Could not allocate shader surface") }
            let attributes: [String: Any] = [kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferMetalCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]]
            guard CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool) == kCVReturnSuccess else {
                throw failure("Could not allocate display frames")
            }
        }
        var pixel: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixel) == kCVReturnSuccess, let pixel else {
            throw failure("Could not obtain a display frame")
        }
        var cvTexture: CVMetalTexture?
        guard CVMetalTextureCacheCreateTextureFromImage(nil, cache, pixel, nil, .bgra8Unorm_srgb, w, h, 0, &cvTexture) == kCVReturnSuccess,
              let cvTexture, let texture = CVMetalTextureGetTexture(cvTexture), let command = queue.makeCommandBuffer() else {
            throw failure("Could not bind the display frame")
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = art
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { throw failure("Could not encode shader") }
        var t = Float(time)
        var hour = LocalDaylight.normalized(localHour)
        encoder.setRenderPipelineState(artPipeline)
        encoder.setFragmentBytes(&t, length: 4, index: 0)
        encoder.setFragmentBytes(&hour, length: 4, index: 1)
        if let data = program.data { encoder.setFragmentBuffer(data, offset: 0, index: 2) }
        if program.staticPipeline != nil {
            var viewport = SIMD4<Float>(Float(staticSize.width), Float(staticSize.height), Float(w), Float(h))
            encoder.setFragmentBytes(&viewport, length: MemoryLayout<SIMD4<Float>>.size, index: 3)
            for (index, target) in staticTargets.enumerated() { encoder.setFragmentTexture(target, index: index) }
        }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        pass.colorAttachments[0].texture = texture
        guard let finish = command.makeRenderCommandEncoder(descriptor: pass) else { throw failure("Could not finish frame") }
        finish.setRenderPipelineState(displayPipeline)
        finish.setFragmentTexture(art, index: 0)
        finish.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        finish.endEncoding()
        command.commit(); command.waitUntilCompleted()
        if let error = command.error { throw error }
        lastGPUSeconds = max(0, command.gpuEndTime - command.gpuStartTime)
        CVBufferSetAttachment(pixel, kCVImageBufferCGColorSpaceKey, CGColorSpace(name: CGColorSpace.sRGB)!, .shouldPropagate)
        return pixel
    }

    private func prepareStatic(width: Int, height: Int) throws {
        guard let pipeline = program.staticPipeline else { return }
        let size = CGSize(width: width, height: height)
        guard staticSize != size else { return }
        // Release a previous native size before allocating its replacement. A failed
        // build never becomes a cache hit; a later frame retries the whole pass.
        staticTargets.removeAll()
        staticSize = .zero
        let start = CACurrentMediaTime()
        let targets = try program.staticFormats.map { format -> MTLTexture in
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
            guard let target = device.makeTexture(descriptor: d) else { throw failure("Could not allocate static target") }
            return target
        }
        var gpuSeconds = 0.0, tiles = 0
        for y in stride(from: 0, to: height, by: staticTileSize) {
            for x in stride(from: 0, to: width, by: staticTileSize) {
                try autoreleasepool {
                    guard let command = queue.makeCommandBuffer() else { throw failure("Could not create static command") }
                    command.label = "Shader static tile (\(x), \(y))"
                    let pass = MTLRenderPassDescriptor()
                    for (index, target) in targets.enumerated() {
                        pass.colorAttachments[index].texture = target
                        pass.colorAttachments[index].loadAction = tiles == 0 ? .dontCare : .load
                        pass.colorAttachments[index].storeAction = .store
                    }
                    guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else {
                        throw failure("Could not encode static pass")
                    }
                    encoder.setRenderPipelineState(pipeline)
                    // Keep the full viewport so stage_in positions/UVs are independent
                    // of tile boundaries; only rasterization is clipped to each tile.
                    encoder.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(width), height: Double(height), znear: 0, zfar: 1))
                    encoder.setScissorRect(MTLScissorRect(x: x, y: y, width: min(staticTileSize, width - x), height: min(staticTileSize, height - y)))
                    var viewport = SIMD4<Float>(Float(width), Float(height), Float(width), Float(height))
                    encoder.setFragmentBytes(&viewport, length: MemoryLayout<SIMD4<Float>>.size, index: 3)
                    if let data = program.data { encoder.setFragmentBuffer(data, offset: 0, index: 2) }
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                    encoder.endEncoding()
                    // Submit and finish each tile separately: never put seconds of
                    // static shading into one GPU command buffer (watchdog limit).
                    command.commit(); command.waitUntilCompleted()
                    if let error = command.error { throw error }
                    gpuSeconds += max(0, command.gpuEndTime - command.gpuStartTime)
                    tiles += 1
                }
            }
        }
        staticTargets = targets
        staticSize = size
        lastStaticSeconds = CACurrentMediaTime() - start
        lastStaticGPUSeconds = gpuSeconds
        lastStaticTileCount = tiles
        staticRenderCount += 1
    }
}

final class ShaderRenderer {
    let entry: ShaderEntry
    let clock: MotionClock
    let layer = AVSampleBufferDisplayLayer()
    private let kernel: ShaderKernel
    private var timer: DispatchSourceTimer?
    private var daylightTimer: DispatchSourceTimer?
    private let daylightHour: () -> Float
    private(set) var lastFrame: CVPixelBuffer?
    private(set) var frameCount = 0
    var onSettled: (() -> Void)?
    var onFrame: (() -> Void)?
    var onError: ((Error) -> Void)?
    private(set) var pixelSize: CGSize
    var resolution: RenderResolution
    var nativePixelSize: CGSize { resolution.nativeSize }

    /// Compiles the program for an entry. Slow for large artwork, so callers that
    /// must answer promptly (the extension) run it off the main queue and share it.
    static func makeProgram(for entry: ShaderEntry, pipelineCache: URL? = nil) throws -> ShaderProgram {
        try ShaderProgram(source: entry.sourceURL, pipelineCache: pipelineCache)
    }

    init(entry: ShaderEntry, clock: MotionClock, root: CALayer, scale: CGFloat,
         program: ShaderProgram? = nil,
         daylightHour: @escaping () -> Float = { LocalDaylight.hour() }) throws {
        self.entry = entry; self.clock = clock
        self.daylightHour = daylightHour
        // Each destination owns its pool; differently sized Spaces and picker
        // previews must not continually replace one another's render textures.
        // The compiled program itself is immutable and may be shared.
        kernel = try ShaderKernel(program: program ?? Self.makeProgram(for: entry))
        resolution = RenderResolution(bounds: root.bounds.size, backingScale: scale)
        pixelSize = resolution.nativeSize
        layer.frame = root.bounds
        layer.contentsScale = scale
        layer.videoGravity = .resizeAspectFill
        layer.isOpaque = true
        root.addSublayer(layer)
        try draw()
    }
    func draw() throws {
        _ = try presentFrame(size: nativePixelSize)
    }
    @discardableResult
    private func presentFrame(size: CGSize) throws -> TimeInterval {
        let start = CACurrentMediaTime()
        let pixel = try kernel.frame(time: clock.value, size: size, localHour: daylightHour(), nativeSize: nativePixelSize)
        var format: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixel, formatDescriptionOut: &format) == noErr,
              let format else { throw failure("Could not describe display frame") }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: pixel, formatDescription: format,
                  sampleTiming: &timing, sampleBufferOut: &sample) == noErr, let sample else { throw failure("Could not present frame") }
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true)! as NSArray
        (attachments[0] as! NSMutableDictionary)[kCMSampleAttachmentKey_DisplayImmediately] = true
        if layer.sampleBufferRenderer.status == .failed { layer.flush() }
        layer.enqueue(sample)
        pixelSize = size
        lastFrame = pixel
        frameCount += 1
        CATransaction.flush()
        return CACurrentMediaTime() - start
    }
    func drawAnimationFrame() throws {
        if clock.settled {
            // The final frame uses exact settled time and full native detail.
            // Check before drawing so crossing the easing boundary during a
            // slow frame cannot leave a reduced-resolution desktop behind.
            try draw()
            stop()
            onSettled?()
        } else {
            let seconds = try presentFrame(size: resolution.animationSize)
            resolution.recordFrame(seconds: seconds)
        }
        onFrame?()
    }
    func restoreNativeFrame() {
        guard !isRendering && pixelSize != nativePixelSize else { return }
        do { try draw() }
        catch { setDaylightUpdatesEnabled(false); onError?(error) }
    }
    func start() {
        guard timer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: .main)
        let fps = ProcessInfo.processInfo.isLowPowerModeEnabled ? 15 : 30
        resolution.beginAnimation(framesPerSecond: Double(fps))
        source.schedule(deadline: .now(), repeating: 1.0 / Double(fps), leeway: .milliseconds(2))
        source.setEventHandler { [weak self] in
            guard let self, self.isRendering else { return }
            do { try self.drawAnimationFrame() }
            catch { self.stop(); self.setDaylightUpdatesEnabled(false); self.onError?(error); return }
        }
        timer = source; source.resume()
    }
    func stop() { timer?.cancel(); timer = nil }
    var isRendering: Bool { timer != nil }
    var isUpdatingDaylight: Bool { daylightTimer != nil }

    /// A single environmental refresh per minute keeps environmental lighting current while
    /// motion remains exactly paused. No animation timer runs on the desktop.
    func setDaylightUpdatesEnabled(_ enabled: Bool) {
        guard enabled && kernel.usesLocalTime else {
            daylightTimer?.cancel(); daylightTimer = nil
            return
        }
        guard daylightTimer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(deadline: .now() + 60, repeating: 60, leeway: .seconds(2))
        source.setEventHandler { [weak self] in self?.refreshDaylight() }
        daylightTimer = source; source.resume()
        refreshDaylight()
    }

    func refreshDaylight() {
        guard isUpdatingDaylight && !isRendering else { return }
        do { try draw() }
        catch { setDaylightUpdatesEnabled(false); onError?(error) }
    }

    deinit { timer?.cancel(); daylightTimer?.cancel() }
}

func failure(_ description: String) -> NSError {
    NSError(domain: "VisualMeditation", code: 1, userInfo: [NSLocalizedDescriptionKey: description])
}
