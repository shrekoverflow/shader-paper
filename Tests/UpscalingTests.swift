import AppKit
import Metal
import MetalFX
import CoreVideo

@main struct UpscalingTests {
    static func pixels(_ frame: CVPixelBuffer) -> [UInt8] {
        CVPixelBufferLockBaseAddress(frame, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        let width = CVPixelBufferGetWidth(frame), height = CVPixelBufferGetHeight(frame)
        let row = CVPixelBufferGetBytesPerRow(frame)
        let base = CVPixelBufferGetBaseAddress(frame)!.assumingMemoryBound(to: UInt8.self)
        return (0..<height).flatMap { Array(UnsafeBufferPointer(start: base + $0 * row, count: width * 4)) }
    }

    static func feed(_ policy: inout RenderResolution, seconds: Double = 0.5, count: Int = 64) {
        for _ in 0..<count { policy.recordFrame(seconds: seconds) }
    }

    static func checkPolicy() {
        for size in [CGSize(width: 5120, height: 2880), CGSize(width: 2560, height: 1600),
                     CGSize(width: 3440, height: 1440), CGSize(width: 1440, height: 2560),
                     CGSize(width: 641, height: 401)] {
            var policy = RenderResolution(bounds: size, backingScale: 1, minimumScale: 0.5)
            for fps in [30.0, 15.0] {
                policy.beginAnimation(framesPerSecond: fps)
                feed(&policy, count: 160)
                precondition(policy.scale == 0.5, "ARES did not stop at its quality floor")
                precondition(policy.animationSize.width * 2 >= size.width && policy.animationSize.height * 2 >= size.height,
                             "Rounding exceeded 2x upscaling")
                feed(&policy, seconds: 0.001, count: 240)
                precondition(policy.animationSize == size, "Native detail did not recover after load cleared")
            }
        }
        var ordinary = RenderResolution(bounds: CGSize(width: 5120, height: 2880), backingScale: 1)
        feed(&ordinary, count: 160)
        precondition(ordinary.animationSize == CGSize(width: 1280, height: 720), "Other wallpapers' policy changed")
    }

    static func checkKernel(source: URL, supported: Bool) throws {
        let size = CGSize(width: 640, height: 400), half = CGSize(width: 320, height: 200)
        let native = try ShaderKernel(source: source)
        let nativePixels = pixels(try native.frame(time: 18, size: size, localHour: 12))
        var creations = 0
        let kernel = try ShaderKernel(source: source, allowsSpatialUpscaling: true, makeSpatialScaler: { descriptor, device in
            creations += 1
            return SpatialUpscaling.makeScaler(descriptor, device)
        })
        precondition(kernel.usesLocalTime, "Upscaling lost optional shader arguments")
        let first = try kernel.frame(time: 18, size: size, localHour: 12)
        precondition(pixels(first) == nativePixels && creations == 0, "Native path changed or initialized a scaler")
        let scaled = try kernel.frame(time: 18, size: size, localHour: 12, renderSize: half)
        precondition(CVPixelBufferGetWidth(scaled) == 640 && CVPixelBufferGetHeight(scaled) == 400, "Output is not native-sized")
        precondition(creations == 1, "The reduced frame did not attempt scaler creation")
        if supported {
            precondition(kernel.lastRenderSize == half && kernel.lastFrameUsedSpatialUpscaling, "MetalFX was not used")
            let scaledPixels = pixels(scaled)
            let rgbDelta = zip(nativePixels, scaledPixels).enumerated().filter { $0.offset % 4 != 3 }
                .reduce(0.0) { $0 + Double(abs(Int($1.element.0) - Int($1.element.1))) } / Double(640 * 400 * 3)
            // A smooth linear gradient should retain its color through MetalFX.
            // This catches missing writes, channel errors and double gamma conversion.
            precondition(rgbDelta < 1.5, "MetalFX changed linear-to-sRGB color: mean delta \(rgbDelta)")
            let repeated = try kernel.frame(time: 18, size: size, localHour: 12, renderSize: half)
            precondition(creations == 1 && pixels(repeated) == scaledPixels, "Steady frames rebuilt the scaler or changed output")
            let changed = try kernel.frame(time: 22, size: size, localHour: 18, renderSize: half)
            precondition(pixels(changed) != scaledPixels, "Time or local hour stopped reaching the shader")

            for output in [CGSize(width: 641, height: 401), CGSize(width: 1200, height: 400), CGSize(width: 400, height: 800)] {
                let frame = try kernel.frame(time: 18, size: output, renderSize: CGSize(width: 1, height: 1))
                precondition(CVPixelBufferGetWidth(frame) == Int(output.width) && CVPixelBufferGetHeight(frame) == Int(output.height))
                precondition(kernel.lastRenderSize.width * 2 >= output.width && kernel.lastRenderSize.height * 2 >= output.height,
                             "Kernel accepted more than 2x scaling after resize")
                precondition(kernel.lastFrameUsedSpatialUpscaling, "Resize lost MetalFX")
            }
            precondition(pixels(scaled) == scaledPixels && pixels(first) == nativePixels, "Resize corrupted a retained display frame")
        } else {
            precondition(!kernel.lastFrameUsedSpatialUpscaling && pixels(scaled) == nativePixels, "Unsupported GPU did not render natively")
        }
        let settled = try kernel.frame(time: 18, size: size, localHour: 12)
        precondition(!kernel.lastFrameUsedSpatialUpscaling && kernel.lastRenderSize == size && pixels(settled) == nativePixels,
                     "Returning to native rendering changed the settled artwork")

        var failedAttempts = 0
        let unavailable = try ShaderKernel(source: source, allowsSpatialUpscaling: true, makeSpatialScaler: { _, _ in
            failedAttempts += 1; return nil
        })
        for _ in 0..<3 {
            let frame = try unavailable.frame(time: 18, size: size, localHour: 12, renderSize: half)
            precondition(pixels(frame) == nativePixels && unavailable.lastRenderSize == size && !unavailable.lastFrameUsedSpatialUpscaling,
                         "Scaler creation failure did not preserve native output")
        }
        precondition(failedAttempts == 1 && !unavailable.canSpatiallyUpscale, "Unavailable scaler was retried every frame")
        _ = try unavailable.frame(time: 18, size: CGSize(width: 400, height: 800), renderSize: half)
        precondition(failedAttempts == 1 && unavailable.lastRenderSize == CGSize(width: 400, height: 800), "Fallback failed after resize")
    }

    static func checkAnimationPipeline(source: URL, supported: Bool) throws {
        let size = CGSize(width: 640, height: 400), half = CGSize(width: 320, height: 200)
        let native = try ShaderKernel(source: source)
        let expected = pixels(try native.frame(time: 18, size: size, localHour: 12))
        let ordinary = try native.frame(time: 18, size: size, localHour: 12, renderSize: half)
        precondition(pixels(ordinary) == expected, "An ordinary wallpaper used the ARES motion entry")
        let kernel = try ShaderKernel(source: source, allowsSpatialUpscaling: true)
        let initial = try kernel.frame(time: 18, size: size, localHour: 12)
        precondition(pixels(initial) == expected, "Native rendering selected the motion entry")
        let moving = pixels(try kernel.frame(time: 18, size: size, localHour: 12, renderSize: half))
        if supported {
            // The alternate fixture is solid red; fragment_main is a gradient.
            let center = (200 * 640 + 320) * 4
            precondition(moving[center + 2] > 230 && moving[center + 1] < 50 && moving[center] < 70,
                         "MetalFX did not select the optional motion entry")
        } else { precondition(moving == expected) }
        let restored = try kernel.frame(time: 18, size: size, localHour: 12)
        precondition(pixels(restored) == expected, "Native restoration retained the motion entry")
        let fallback = try ShaderKernel(source: source, allowsSpatialUpscaling: true, makeSpatialScaler: { _, _ in nil })
        let failedScalerFrame = try fallback.frame(time: 18, size: size, localHour: 12, renderSize: half)
        precondition(pixels(failedScalerFrame) == expected, "Scaler failure used the motion entry at native resolution")
    }

    static func checkLifecycle(source: URL, supported: Bool) throws {
        var now = 100.0
        let clock = MotionClock(saved: 18, now: { now })
        let root = CALayer(); root.frame = CGRect(x: 0, y: 0, width: 640, height: 400)
        let entry = ShaderEntry(id: "ARES", sourceURL: source, thumbnailURL: source)
        let renderer = try ShaderRenderer(entry: entry, clock: clock, root: root, scale: 2, daylightHour: { 12 })
        let native = renderer.nativePixelSize
        precondition(renderer.renderPixelSize == native && !renderer.isSpatiallyUpscaled)
        clock.setMoving(true, immediately: true); renderer.start()
        feed(&renderer.resolution)
        try renderer.drawAnimationFrame()
        precondition(renderer.pixelSize == native && CVPixelBufferGetWidth(renderer.lastFrame!) == Int(native.width))
        precondition(renderer.isSpatiallyUpscaled == supported)
        if supported { precondition(renderer.renderPixelSize == CGSize(width: 640, height: 400)) }

        // Sleep/inactivation stops rendering immediately, retaining the frame.
        // Reactivation must replace an upscaled native-sized frame with true native detail.
        let sleeping = renderer.lastFrame!, sleepingCount = renderer.frameCount
        clock.setMoving(false, immediately: true); renderer.stop()
        precondition(renderer.lastFrame === sleeping && renderer.frameCount == sleepingCount)
        renderer.restoreNativeFrame()
        precondition(renderer.renderPixelSize == native && !renderer.isSpatiallyUpscaled && !renderer.isRendering)
        precondition(renderer.frameCount == sleepingCount + (supported ? 1 : 0), "Native restore skipped or duplicated rendering")
        let held = renderer.lastFrame!, heldCount = renderer.frameCount, heldTime = clock.value
        now += 3600; renderer.restoreNativeFrame()
        precondition(renderer.lastFrame === held && renderer.frameCount == heldCount && clock.value == heldTime,
                     "A paused native frame advanced or was redrawn")

        clock.setMoving(true, immediately: true); renderer.start()
        precondition(renderer.resolution.animationSize == native, "Resume did not retry native rendering")
        feed(&renderer.resolution); now += 1
        try renderer.drawAnimationFrame()
        var callbacks = 0
        renderer.onSettled = { callbacks += 1 }
        clock.setMoving(false); now += 2.1
        try renderer.drawAnimationFrame()
        precondition(callbacks == 1 && clock.settled && !renderer.isRendering && !renderer.isSpatiallyUpscaled,
                     "Eased settling did not stop at a native frame")
        precondition(renderer.renderPixelSize == native)
        let control = try ShaderKernel(source: source)
        let directNative = try control.frame(time: clock.value, size: native)
        precondition(pixels(renderer.lastFrame!) == pixels(directNative),
                     "Settled frame differs from a direct native render at the saved time")

        var attempts = 0
        let fallbackRoot = CALayer(); fallbackRoot.frame = root.frame
        let fallbackClock = MotionClock(saved: 18)
        let fallback = try ShaderRenderer(entry: entry, clock: fallbackClock, root: fallbackRoot, scale: 1,
            makeSpatialScaler: { _, _ in attempts += 1; return nil })
        fallbackClock.setMoving(true, immediately: true); fallback.start()
        feed(&fallback.resolution)
        for _ in 0..<3 { try fallback.drawAnimationFrame() }
        precondition(attempts == 1 && fallback.renderPixelSize == fallback.nativePixelSize && !fallback.isSpatiallyUpscaled,
                     "Renderer failed to continue natively after scaler setup failure")
        fallbackClock.setMoving(false, immediately: true); fallback.stop()

        let otherRoot = CALayer(); otherRoot.frame = root.frame
        let otherClock = MotionClock(saved: 18)
        let otherEntry = ShaderEntry(id: "Ordinary test fixture", sourceURL: source, thumbnailURL: source)
        let other = try ShaderRenderer(entry: otherEntry, clock: otherClock, root: otherRoot, scale: 1,
            makeSpatialScaler: { _, _ in preconditionFailure("MetalFX enabled for another wallpaper") })
        otherClock.setMoving(true, immediately: true); other.start(); feed(&other.resolution)
        try other.drawAnimationFrame()
        precondition(other.pixelSize == CGSize(width: 160, height: 100) && !other.isSpatiallyUpscaled,
                     "Other wallpapers' adaptive rendering changed")
        otherClock.setMoving(false, immediately: true); other.stop(); other.restoreNativeFrame()
        precondition(other.pixelSize == other.nativePixelSize)
    }

    static func main() throws {
        _ = NSApplication.shared
        let directory = URL(fileURLWithPath: "build/native/upscaling-tests")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let source = directory.appendingPathComponent("gradient.shader")
        try """
        #include <metal_stdlib>
        using namespace metal;
        struct V { float4 position [[position]]; float2 uv; };
        vertex V vertex_main(uint id [[vertex_id]]) {
            float2 uv=float2(float((id<<1u)&2u),float(id&2u));
            return {float4(uv*float2(2,-2)+float2(-1,1),0,1),uv};
        }
        fragment float4 fragment_main(V in [[stage_in]],constant float &time [[buffer(0)]],constant float &hour [[buffer(1)]]) {
            return float4(.06f+.25f*in.uv.x,.04f+.21f*in.uv.y,.03f+time*.002f+hour*.001f,1);
        }
        """.write(to: source, atomically: true, encoding: .utf8)
        let supported = MTLFXSpatialScalerDescriptor.supportsDevice(MTLCreateSystemDefaultDevice()!)
        checkPolicy()
        try checkKernel(source: source, supported: supported)
        try checkLifecycle(source: source, supported: supported)
        let motionSource = directory.appendingPathComponent("motion-entry.shader")
        let motionFragment = """
        fragment float4 fragment_ares_animation(V in [[stage_in]],constant float &time [[buffer(0)]]) {
            return float4(.9f,.01f,.025f,1);
        }
        """
        try (String(contentsOf: source, encoding: .utf8) + "\n" + motionFragment)
            .write(to: motionSource, atomically: true, encoding: .utf8)
        try checkAnimationPipeline(source: motionSource, supported: supported)
        try checkLifecycle(source: motionSource, supported: supported)
        print("PASS: ARES-only MetalFX (device support: \(supported)), strict 2x limit, color, resize, motion entry selection, scaler reuse/fallback, native restore, settled frame and resume")
    }
}
