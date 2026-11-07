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
    private(set) var lastRenderSize = CGSize.zero
    private(set) var lastFrameUsedSpatialUpscaling = false
    private let allowsSpatialUpscaling: Bool
    private let makeSpatialScaler: SpatialUpscaling.ScalerFactory
    private var spatialUpscalingFailed = false
    var canSpatiallyUpscale: Bool { allowsSpatialUpscaling && !spatialUpscalingFailed }
    private var artPipeline: MTLRenderPipelineState { program.artPipeline }
    private var animationPipeline: MTLRenderPipelineState? { program.animationPipeline }
    private var displayPipeline: MTLRenderPipelineState { program.displayPipeline }
    private var cache: CVMetalTextureCache!
    private var pool: CVPixelBufferPool!
    private var art: MTLTexture!
    private var dimensions = CGSize.zero
    private var renderDimensions = CGSize.zero
    private var upscaling: SpatialUpscaling?

    convenience init(source: URL, allowsSpatialUpscaling: Bool = false,
                     makeSpatialScaler: @escaping SpatialUpscaling.ScalerFactory = SpatialUpscaling.makeScaler) throws {
        try self.init(program: ShaderProgram(source: source, includeAnimationPipeline: allowsSpatialUpscaling),
                      allowsSpatialUpscaling: allowsSpatialUpscaling, makeSpatialScaler: makeSpatialScaler)
    }

    init(program: ShaderProgram, allowsSpatialUpscaling: Bool = false,
         makeSpatialScaler: @escaping SpatialUpscaling.ScalerFactory = SpatialUpscaling.makeScaler) throws {
        self.program = program
        self.allowsSpatialUpscaling = allowsSpatialUpscaling
        self.makeSpatialScaler = makeSpatialScaler
        guard let queue = program.device.makeCommandQueue() else { throw failure("Metal is unavailable") }
        self.queue = queue
        guard CVMetalTextureCacheCreate(nil, nil, program.device, nil, &cache) == kCVReturnSuccess else {
            throw failure("Could not create a shared display surface")
        }
    }

    func frame(time: Double, size: CGSize, localHour: Float = 12,
               renderSize: CGSize? = nil) throws -> CVPixelBuffer {
        let w = max(2, Int(size.width)), h = max(2, Int(size.height))
        let outputSize = CGSize(width: w, height: h)
        var inputSize = outputSize
        if canSpatiallyUpscale, let renderSize, renderSize.width.isFinite, renderSize.height.isFinite {
            // Enforce the 2x ceiling here too, including odd pixel dimensions.
            // Use one scale for both axes so a resize cannot stretch the artwork.
            let scale = min(1, max(0.5, min(renderSize.width / outputSize.width,
                                          renderSize.height / outputSize.height)))
            inputSize = CGSize(width: max(2, max((w + 1) / 2, Int((outputSize.width * scale).rounded()))),
                               height: max(2, max((h + 1) / 2, Int((outputSize.height * scale).rounded()))))
        }
        if dimensions != outputSize || renderDimensions != inputSize {
            var nextUpscaling: SpatialUpscaling?
            if inputSize != outputSize {
                nextUpscaling = SpatialUpscaling(device: device, inputSize: inputSize,
                    outputSize: outputSize, makeScaler: makeSpatialScaler)
                if nextUpscaling == nil {
                    // Unsupported devices and resource/setup failures retain full
                    // native detail. Do not retry scaler creation on every frame.
                    spatialUpscalingFailed = true
                    inputSize = outputSize
                }
            }
            let nextArt: MTLTexture?
            if let nextUpscaling { nextArt = nextUpscaling.input }
            else {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float,
                    width: Int(inputSize.width), height: Int(inputSize.height), mipmapped: false)
                d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
                nextArt = device.makeTexture(descriptor: d)
            }
            guard let nextArt else { throw failure("Could not allocate shader surface") }
            if dimensions != outputSize {
                let attributes: [String: Any] = [kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferMetalCompatibilityKey as String: true,
                    kCVPixelBufferIOSurfacePropertiesKey as String: [:]]
                var nextPool: CVPixelBufferPool?
                guard CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &nextPool) == kCVReturnSuccess,
                      let nextPool else { throw failure("Could not allocate display frames") }
                pool = nextPool
            }
            // Publish the configuration only after all allocations succeed.
            art = nextArt; upscaling = nextUpscaling
            dimensions = outputSize; renderDimensions = inputSize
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
        encoder.setRenderPipelineState(upscaling != nil ? (animationPipeline ?? artPipeline) : artPipeline)
        encoder.setFragmentBytes(&t, length: 4, index: 0)
        encoder.setFragmentBytes(&hour, length: 4, index: 1)
        if let data = program.data { encoder.setFragmentBuffer(data, offset: 0, index: 2) }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        upscaling?.encode(commandBuffer: command)
        pass.colorAttachments[0].texture = texture
        guard let finish = command.makeRenderCommandEncoder(descriptor: pass) else { throw failure("Could not finish frame") }
        finish.setRenderPipelineState(displayPipeline)
        finish.setFragmentTexture(upscaling?.output ?? art, index: 0)
        finish.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        finish.endEncoding()
        command.commit(); command.waitUntilCompleted()
        if let error = command.error { throw error }
        lastGPUSeconds = max(0, command.gpuEndTime - command.gpuStartTime)
        lastRenderSize = renderDimensions
        lastFrameUsedSpatialUpscaling = upscaling != nil
        CVBufferSetAttachment(pixel, kCVImageBufferCGColorSpaceKey, CGColorSpace(name: CGColorSpace.sRGB)!, .shouldPropagate)
        return pixel
    }
}

final class ShaderRenderer {
    let entry: ShaderEntry
    let clock: MotionClock
    let layer = AVSampleBufferDisplayLayer()
    private let kernel: ShaderKernel
    private let usesSpatialUpscaling: Bool
    private var timer: DispatchSourceTimer?
    private var daylightTimer: DispatchSourceTimer?
    private let daylightHour: () -> Float
    private(set) var lastFrame: CVPixelBuffer?
    private(set) var frameCount = 0
    var onSettled: (() -> Void)?
    var onFrame: (() -> Void)?
    var onError: ((Error) -> Void)?
    private(set) var pixelSize: CGSize
    // Display frames may be native-sized even when their artwork was upscaled.
    private(set) var renderPixelSize: CGSize
    var isSpatiallyUpscaled: Bool { kernel.lastFrameUsedSpatialUpscaling }
    var resolution: RenderResolution
    var nativePixelSize: CGSize { resolution.nativeSize }

    static func usesSpatialUpscaling(_ entry: ShaderEntry) -> Bool { entry.id == "ARES" }

    /// Compiles the program for an entry. Slow for large artwork, so callers that
    /// must answer promptly (the extension) run it off the main queue and share it.
    static func makeProgram(for entry: ShaderEntry, pipelineCache: URL? = nil) throws -> ShaderProgram {
        try ShaderProgram(source: entry.sourceURL, includeAnimationPipeline: usesSpatialUpscaling(entry),
                          pipelineCache: pipelineCache)
    }

    init(entry: ShaderEntry, clock: MotionClock, root: CALayer, scale: CGFloat,
         program: ShaderProgram? = nil,
         daylightHour: @escaping () -> Float = { LocalDaylight.hour() },
         makeSpatialScaler: @escaping SpatialUpscaling.ScalerFactory = SpatialUpscaling.makeScaler) throws {
        self.entry = entry; self.clock = clock
        self.daylightHour = daylightHour
        // Each destination owns its pool; differently sized Spaces and picker
        // previews must not continually replace one another's render textures.
        // The compiled program itself is immutable and may be shared.
        usesSpatialUpscaling = Self.usesSpatialUpscaling(entry)
        kernel = try ShaderKernel(program: program ?? Self.makeProgram(for: entry),
                                  allowsSpatialUpscaling: usesSpatialUpscaling,
                                  makeSpatialScaler: makeSpatialScaler)
        resolution = RenderResolution(bounds: root.bounds.size, backingScale: scale,
                                      minimumScale: usesSpatialUpscaling ? 0.5 : 0.25)
        pixelSize = resolution.nativeSize
        renderPixelSize = resolution.nativeSize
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
        let outputSize = usesSpatialUpscaling ? nativePixelSize : size
        let pixel = try kernel.frame(time: clock.value, size: outputSize, localHour: daylightHour(), renderSize: size)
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
        pixelSize = outputSize
        renderPixelSize = kernel.lastRenderSize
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
            let size = usesSpatialUpscaling && !kernel.canSpatiallyUpscale ? nativePixelSize : resolution.animationSize
            let seconds = try presentFrame(size: size)
            resolution.recordFrame(seconds: seconds)
        }
        onFrame?()
    }
    func restoreNativeFrame() {
        guard !isRendering && (pixelSize != nativePixelSize || renderPixelSize != nativePixelSize) else { return }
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
