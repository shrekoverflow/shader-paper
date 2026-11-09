import AppKit
import Metal
import CoreVideo
import CryptoKit

@main struct StaticPassTests {
    static let directory = URL(fileURLWithPath: "build/native/static-pass-tests", isDirectory: true)
    static let vertex = """
    #include <metal_stdlib>
    using namespace metal;
    struct V { float4 position [[position]]; float2 uv; };
    vertex V vertex_main(uint id [[vertex_id]]) {
        float2 uv = float2(float((id << 1u) & 2u), float(id & 2u));
        return {float4(uv.x*2-1, 1-uv.y*2, 0, 1), uv};
    }
    """
    static func check(_ condition: Bool, _ message: String) {
        if !condition { fatalError("FAIL: \(message)") }
    }
    static func rejects(_ message: String, _ body: () throws -> Void) {
        do { try body() } catch { return }
        fatalError("FAIL: \(message)")
    }
    static func source(_ name: String, _ text: String) throws -> URL {
        let url = directory.appendingPathComponent(name + ".shader")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
    static func pixels(_ pixel: CVPixelBuffer) -> [UInt8] {
        CVPixelBufferLockBaseAddress(pixel, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixel, .readOnly) }
        let base = CVPixelBufferGetBaseAddress(pixel)!.assumingMemoryBound(to: UInt8.self)
        return (0..<CVPixelBufferGetHeight(pixel)).flatMap { row in
            Array(UnsafeBufferPointer(start: base + row * CVPixelBufferGetBytesPerRow(pixel), count: CVPixelBufferGetWidth(pixel) * 4))
        }
    }
    static func textureBytes(_ texture: MTLTexture, queue: MTLCommandQueue, bytesPerPixel: Int) throws -> [UInt8] {
        let rowBytes = texture.width * bytesPerPixel
        let buffer = texture.device.makeBuffer(length: rowBytes * texture.height, options: .storageModeShared)!
        let command = queue.makeCommandBuffer()!, blit = command.makeBlitCommandEncoder()!
        blit.copy(from: texture, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: texture.width, height: texture.height, depth: 1), to: buffer,
                  destinationOffset: 0, destinationBytesPerRow: rowBytes, destinationBytesPerImage: rowBytes * texture.height)
        blit.endEncoding(); command.commit(); command.waitUntilCompleted()
        if let error = command.error { throw error }
        return Array(UnsafeBufferPointer(start: buffer.contents().assumingMemoryBound(to: UInt8.self), count: buffer.length))
    }

    /// The pre-feature kernel's two passes, with no static code, viewport or texture bindings.
    /// This is independent of ShaderKernel.frame so a regression in its ordinary path is detectable.
    static func legacyFrame(_ program: ShaderProgram, size: CGSize, time: Float, hour: Float) throws -> [UInt8] {
        let w = Int(size.width), h = Int(size.height), queue = program.device.makeCommandQueue()!
        func texture(_ format: MTLPixelFormat) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
            return program.device.makeTexture(descriptor: d)!
        }
        let art = texture(.rgba16Float), output = texture(.bgra8Unorm_srgb)
        let pass = MTLRenderPassDescriptor(), command = queue.makeCommandBuffer()!
        pass.colorAttachments[0].texture = art
        pass.colorAttachments[0].loadAction = .dontCare; pass.colorAttachments[0].storeAction = .store
        let encoder = command.makeRenderCommandEncoder(descriptor: pass)!
        var t = time, localHour = LocalDaylight.normalized(hour)
        encoder.setRenderPipelineState(program.artPipeline)
        encoder.setFragmentBytes(&t, length: 4, index: 0)
        encoder.setFragmentBytes(&localHour, length: 4, index: 1)
        if let data = program.data { encoder.setFragmentBuffer(data, offset: 0, index: 2) }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); encoder.endEncoding()
        pass.colorAttachments[0].texture = output
        let finish = command.makeRenderCommandEncoder(descriptor: pass)!
        finish.setRenderPipelineState(program.displayPipeline); finish.setFragmentTexture(art, index: 0)
        finish.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); finish.endEncoding()
        command.commit(); command.waitUntilCompleted()
        if let error = command.error { throw error }
        return try textureBytes(output, queue: queue, bytesPerPixel: 4)
    }

    static func main() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if CommandLine.arguments.contains("--benchmark") { try benchmark(); return }
        let names = ["rgba32Float", "rgba16Float", "rg32Float", "rg16Float", "r32Float", "r16Float", "rgba8Unorm",
                     "rg8Unorm", "r8Unorm", "rgb10a2Unorm", "rg11b10Float"]
        let formats: [MTLPixelFormat] = [.rgba32Float, .rgba16Float, .rg32Float, .rg16Float, .r32Float, .r16Float,
                                        .rgba8Unorm, .rg8Unorm, .r8Unorm, .rgb10a2Unorm, .rg11b10Float]
        for (name, format) in zip(names, formats) {
            check(try ShaderProgram.parseStaticFormats(code: "\n\n\n\n  // shader-paper-static: \(name)\r\n") == [format], "format or fifth-line parsing")
        }
        check(try ShaderProgram.parseStaticFormats(code: vertex).isEmpty, "ordinary shader opted in")
        check(try ShaderProgram.parseStaticFormats(code: "\n\n\n\n\n// shader-paper-static: r32Float").isEmpty, "sixth line opted in")
        for line in ["", "depth32Float", "r32Float r32Float r32Float r32Float r32Float", "r32Float\n// shader-paper-static: r16Float"] {
            rejects("invalid declaration accepted: \(line)") { _ = try ShaderProgram.parseStaticFormats(code: "// shader-paper-static: \(line)") }
        }
        let main = """
        fragment float4 fragment_main(V in [[stage_in]], constant float &t [[buffer(0)]], constant float &hour [[buffer(1)]],
            constant float4 &vp [[buffer(3)]], texture2d<float> a [[texture(0)]], texture2d<float> b [[texture(1)]],
            texture2d<float> c [[texture(2)]], texture2d<float> d [[texture(3)]]) {
            uint2 p = uint2(in.position.xy * vp.xy / vp.zw);
            float4 av = a.read(p); float2 bv = b.read(p).xy;
            return float4(all(av == float4(float2(p)+0.5f, vp.xy)), all(bv == vp.xy),
                c.read(p).r == 0.25f && d.read(p).r == 1.0f && vp.z == t && vp.w == hour, 1);
        }
        """
        let cached = """
        // shader-paper-static: rgba32Float rg32Float r32Float r8Unorm
        \(vertex)
        struct Cached { float4 a [[color(0)]]; float2 b [[color(1)]]; float c [[color(2)]]; float d [[color(3)]]; };
        fragment Cached fragment_static(V in [[stage_in]], constant float4 &vp [[buffer(3)]]) {
            return {float4(in.position.xy, vp.xy), vp.zw, 0.25f, 1.0f};
        }
        \(main)
        """
        let url = try source("cached", cached), program = try ShaderProgram(source: url)
        check(program.staticFormats == [.rgba32Float, .rg32Float, .r32Float, .r8Unorm], "MRT formats")
        let kernel = try ShaderKernel(program: program, staticTileSize: 7)
        let native = CGSize(width: 19, height: 13), reduced = CGSize(width: 9, height: 6)
        func white(_ kernel: ShaderKernel, _ size: CGSize, nativeSize: CGSize) throws {
            let result = pixels(try kernel.frame(time: size.width, size: size, localHour: Float(size.height), nativeSize: nativeSize))
            check(result.allSatisfy { $0 == 255 }, "exact static values / native or reduced viewport / texture mapping")
        }
        try white(kernel, native, nativeSize: native)
        check(kernel.staticRenderCount == 1 && kernel.lastStaticTileCount == 6, "initial tiled render count")
        check(kernel.lastStaticSeconds > 0 && kernel.lastStaticGPUSeconds > 0, "static timing missing")
        let elapsed = kernel.lastStaticSeconds
        let target = kernel.staticTargets[0]
        try white(kernel, reduced, nativeSize: native)
        try white(kernel, native, nativeSize: native)
        check(kernel.staticRenderCount == 1 && kernel.staticTargets[0] === target && kernel.lastStaticSeconds == elapsed, "cached frames rebuilt targets")
        let untiled = try ShaderKernel(program: program, staticTileSize: 512)
        try white(untiled, native, nativeSize: native)
        check(untiled.lastStaticTileCount == 1 && untiled.staticTargets[0] !== target, "surfaces shared mutable targets")
        for i in 0..<4 {
            check(try textureBytes(kernel.staticTargets[i], queue: kernel.queue, bytesPerPixel: [16, 8, 4, 1][i]) ==
                      textureBytes(untiled.staticTargets[i], queue: untiled.queue, bytesPerPixel: [16, 8, 4, 1][i]), "tiled and untiled target \(i) differ")
        }
        try white(kernel, reduced, nativeSize: CGSize(width: 23, height: 17))
        check(kernel.staticRenderCount == 2 && kernel.lastStaticTileCount == 12, "native resize did not rebuild once")
        try white(kernel, native, nativeSize: native)
        check(kernel.staticRenderCount == 3, "return to previous native size did not rebuild")
        weak var released: AnyObject?
        try autoreleasepool {
            let disposable = try ShaderKernel(program: program)
            try white(disposable, native, nativeSize: native)
            released = disposable.staticTargets[0]
        }
        check(released == nil, "surface teardown retained static texture")

        // Both pipelines must load from the archive, and static-only sidecar use is checked.
        let archive = directory.appendingPathComponent("archive")
        try? FileManager.default.removeItem(at: archive)
        _ = try ShaderProgram(source: url, pipelineCache: archive)
        check(try ShaderProgram(source: url, pipelineCache: archive).loadedFromArchive, "static pipeline archive miss")
        let missing = try source("missing", "// shader-paper-static: rgba16Float\n" + vertex + "\nfragment float4 fragment_main() { return 1; }")
        rejects("missing fragment_static accepted") { _ = try ShaderProgram(source: missing) }
        let timed = try source("timed", cached.replacingOccurrences(of: "constant float4 &vp [[buffer(3)]]) {", with: "constant float4 &vp [[buffer(3)]], constant float &t [[buffer(0)]]) {").replacingOccurrences(of: "vp.zw, 0.25f", with: "vp.zw, t"))
        rejects("static pass accepted time") { _ = try ShaderProgram(source: timed) }
        let withData = cached.replacingOccurrences(of: "constant float4 &vp [[buffer(3)]]) {", with: "constant float4 &vp [[buffer(3)]], constant float &data [[buffer(2)]]) {").replacingOccurrences(of: "vp.zw, 0.25f", with: "vp.zw, data")
        let undeclared = try source("undeclared", withData)
        rejects("static-only undeclared data accepted") { _ = try ShaderProgram(source: undeclared) }
        var datum: Float = 0.25
        let bytes = withUnsafeBytes(of: &datum) { Data($0) }
        try bytes.write(to: directory.appendingPathComponent("fixture.shaderdata"))
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let dataURL = try source("data", "// shader-paper-data: fixture.shaderdata 4 \(digest)\n" + withData)
        try white(ShaderKernel(source: dataURL), native, nativeSize: native)

        let ordinary = try source("ordinary", vertex + """

        // Function presence alone must not opt in.
        fragment float4 fragment_static() { return 1; }
        fragment float4 fragment_main(V in [[stage_in]], constant float &time [[buffer(0)]], constant float &hour [[buffer(1)]]) {
            return float4(in.uv.x * 1.5f, in.uv.y * hour/24.0f, 0.2f + time/100.0f, 1);
        }
        """)
        let original = try ShaderKernel(source: ordinary)
        for size in [native, reduced] {
            for time: Float in [0, 18, 47] {
                let frame = try original.frame(time: Double(time), size: size, localHour: 7, nativeSize: native)
                check(try pixels(frame) == legacyFrame(original.program, size: size, time: time, hour: 7), "non-opted shader changed bytes")
            }
        }
        check(original.program.staticPipeline == nil && original.staticTargets.isEmpty && original.staticRenderCount == 0 && original.lastStaticSeconds == 0, "ordinary shader used static feature")
        print("PASS: static declaration/formats/errors, MRT exact pixels, native/reduced viewports, cache/resize, tiled=untiled, per-surface lifetime, archive, sidecar, byte-identical legacy path")
    }

    static func benchmark() throws {
        let work = """
        float expensive(float2 p) {
            float v = dot(p, float2(0.00013f, 0.00017f));
            for (int i=0; i<256; ++i) v = sin(v * 1.013f + float(i)*0.001f) + 0.01f*v;
            return 0.5f + 0.25f*v;
        }
        float4 shade(float v, float time) { return float4(v, v * (0.8f + 0.1f*sin(time)), v*0.5f, 1); }
        """
        let cached = try source("perf-cached", "// shader-paper-static: r32Float\n" + vertex + work + """
        struct Cached { float value [[color(0)]]; };
        fragment Cached fragment_static(V in [[stage_in]], constant float4 &vp [[buffer(3)]]) {
            return {expensive(in.position.xy)};
        }
        fragment float4 fragment_main(V in [[stage_in]], constant float &time [[buffer(0)]],
            constant float4 &vp [[buffer(3)]], texture2d<float> cached [[texture(0)]]) {
            return shade(cached.read(uint2(in.position.xy * vp.xy/vp.zw)).r, time);
        }
        """)
        let monolithic = try source("perf-monolithic", vertex + work + """
        fragment float4 fragment_main(V in [[stage_in]], constant float &time [[buffer(0)]]) {
            return shade(expensive(in.position.xy), time);
        }
        """)
        let size = CGSize(width: 5120, height: 2880)
        var rows = [[String: Any]]()
        var referenceDigest: String?
        for (name, url) in [("cached", cached), ("monolithic", monolithic)] {
            try autoreleasepool {
                let kernel = try ShaderKernel(source: url)
                for i in 0..<4 { _ = try kernel.frame(time: Double(i)/30, size: size, nativeSize: size) }
                var gpu = [Double](), wall = [Double]()
                for i in 0..<12 {
                    try autoreleasepool {
                        let start = CACurrentMediaTime()
                        _ = try kernel.frame(time: 18 + Double(i)/30, size: size, nativeSize: size)
                        wall.append((CACurrentMediaTime() - start)*1000); gpu.append(kernel.lastGPUSeconds*1000)
                    }
                }
                gpu.sort(); wall.sort()
                let frame = try kernel.frame(time: 18, size: size, nativeSize: size)
                let digest = SHA256.hash(data: Data(pixels(frame))).map { String(format: "%02x", $0) }.joined()
                if let referenceDigest { check(digest == referenceDigest, "perf fixture cached and monolithic pixels differ") }
                else { referenceDigest = digest }
                let row: [String: Any] = ["path": name, "frameSHA256": digest, "medianGPUMilliseconds": (gpu[5]+gpu[6])/2,
                    "medianWallMilliseconds": (wall[5]+wall[6])/2, "gpuMilliseconds": gpu,
                    "staticSeconds": kernel.lastStaticSeconds, "staticGPUSeconds": kernel.lastStaticGPUSeconds,
                    "staticTiles": kernel.lastStaticTileCount, "staticBuilds": kernel.staticRenderCount]
                rows.append(row)
                print(row)
            }
        }
        let report: [String: Any] = ["device": MTLCreateSystemDefaultDevice()!.name, "width": 5120, "height": 2880,
            "date": ISO8601DateFormatter().string(from: Date()), "warmups": 4, "samples": 12,
            "lowPowerMode": ProcessInfo.processInfo.isLowPowerModeEnabled, "results": rows]
        let output = URL(fileURLWithPath: "build/ares-v3/codex-renderer")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]).write(to: output.appendingPathComponent("performance.json"))
    }
}
