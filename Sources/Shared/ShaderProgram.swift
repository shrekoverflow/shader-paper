import Foundation
import Metal
import CryptoKit

/// The compiled, immutable part of an artwork: its pipelines and optional data
/// buffer. Large artwork can take a long time to compile on a cold Mac, but a
/// program is immutable and safe to share between surfaces and threads. Per-surface
/// textures and frame pools stay in ShaderKernel.
final class ShaderProgram {
    let device: MTLDevice
    let artPipeline: MTLRenderPipelineState
    let displayPipeline: MTLRenderPipelineState
    let staticPipeline: MTLRenderPipelineState?
    let staticFormats: [MTLPixelFormat]
    let usesLocalTime: Bool
    /// Bound at fragment buffer 2 when the shader declares a data sidecar.
    let data: MTLBuffer?
    /// True when every pipeline came from the saved archive without compiling.
    let loadedFromArchive: Bool

    /// - pipelineCache: a writable directory for compiled GPU code. Without one,
    ///   pipelines compile normally and nothing is written.
    init(source: URL, pipelineCache: URL? = nil) throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw failure("Metal is unavailable") }
        self.device = device
        let code = try String(contentsOf: source, encoding: .utf8)
        staticFormats = try Self.parseStaticFormats(code: code)
        data = try Self.loadData(code: code, source: source, device: device)
        let library = try device.makeLibrary(source: code, options: nil)

        let art = MTLRenderPipelineDescriptor()
        art.vertexFunction = library.makeFunction(name: "vertex_main")
        art.fragmentFunction = library.makeFunction(name: "fragment_main")
        art.colorAttachments[0].pixelFormat = .rgba16Float
        let archive = PipelineArchive(directory: pipelineCache, name: source.deletingPathExtension().lastPathComponent,
                                      code: code, device: device)
        var descriptors = [art]
        if !staticFormats.isEmpty {
            guard let function = library.makeFunction(name: "fragment_static") else {
                throw failure("shader-paper-static requires fragment_static")
            }
            let cached = MTLRenderPipelineDescriptor()
            cached.vertexFunction = art.vertexFunction
            cached.fragmentFunction = function
            for (index, format) in staticFormats.enumerated() {
                cached.colorAttachments[index].pixelFormat = format
            }
            descriptors.append(cached)
        }
        let (pipelines, reflections, hit) = try archive.pipelines(for: descriptors)
        artPipeline = pipelines[0]
        staticPipeline = pipelines.count > 1 ? pipelines[1] : nil
        loadedFromArchive = hit

        let bindings = reflections.flatMap { $0?.fragmentBindings ?? [] }
        usesLocalTime = (reflections[0]?.fragmentBindings ?? []).contains { $0.type == .buffer && $0.index == 1 && $0.isUsed }
        if data == nil, bindings.contains(where: { $0.type == .buffer && $0.index == 2 && $0.isUsed }) {
            throw failure("The shader reads data at buffer(2) but declares no shader-paper-data file")
        }

        if staticPipeline != nil {
            let staticBindings = reflections[1]?.fragmentBindings ?? []
            guard staticBindings.filter({ $0.isUsed }).allSatisfy({
                $0.type == .buffer && ($0.index == 2 || $0.index == 3)
            }) else {
                throw failure("fragment_static may read only data at buffer(2) and viewport at buffer(3)")
            }
        }

        let conversion = try device.makeLibrary(source: """
        #include <metal_stdlib>
        using namespace metal;
        struct V { float4 position [[position]]; };
        vertex V display_vertex(uint id [[vertex_id]]) {
            float2 uv = float2(float((id << 1u) & 2u), float(id & 2u));
            return {float4(uv * 2.0 - 1.0, 0, 1)};
        }
        fragment float4 display_fragment(V in [[stage_in]], texture2d<float> art [[texture(0)]]) {
            float3 c = max(art.read(uint2(in.position.xy)).rgb, 0.0);
            // Preserve SDR values; compress only overbright highlights. The
            // desktop surface is SDR, whereas DriftView also offers EDR output.
            c /= max(1.0, max(c.r, max(c.g, c.b)));
            return float4(c, 1);
        }
        """, options: nil)
        let display = MTLRenderPipelineDescriptor()
        display.vertexFunction = conversion.makeFunction(name: "display_vertex")
        display.fragmentFunction = conversion.makeFunction(name: "display_fragment")
        display.colorAttachments[0].pixelFormat = .bgra8Unorm_srgb
        displayPipeline = try device.makeRenderPipelineState(descriptor: display)
    }

    /// Only an explicit declaration in the first five physical lines opts in.
    static func parseStaticFormats(code: String) throws -> [MTLPixelFormat] {
        let prefix = "// shader-paper-static:"
        let declarations = code.components(separatedBy: "\n").prefix(5)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.hasPrefix(prefix) }
        guard !declarations.isEmpty else { return [] }
        guard declarations.count == 1 else { throw failure("Duplicate shader-paper-static declaration") }
        let names = declarations[0].dropFirst(prefix.count).split(whereSeparator: { $0.isWhitespace })
        guard (1...4).contains(names.count) else { throw failure("shader-paper-static requires 1–4 formats") }
        let formats: [String: MTLPixelFormat] = [
            "rgba32Float": .rgba32Float, "rgba16Float": .rgba16Float,
            "rg32Float": .rg32Float, "rg16Float": .rg16Float,
            "r32Float": .r32Float, "r16Float": .r16Float,
            "rgba8Unorm": .rgba8Unorm, "rg8Unorm": .rg8Unorm, "r8Unorm": .r8Unorm,
            "rgb10a2Unorm": .rgb10a2Unorm, "rg11b10Float": .rg11b10Float]
        return try names.map {
            guard let format = formats[String($0)] else { throw failure("Unsupported static format: \($0)") }
            return format
        }
    }

    /// A first line `// shader-paper-data: NAME.shaderdata BYTES SHA256` binds that
    /// sibling file at fragment buffer 2. A missing, resized or altered file is an error.
    static func loadData(code: String, source: URL, device: MTLDevice) throws -> MTLBuffer? {
        let prefix = "// shader-paper-data:"
        guard code.hasPrefix(prefix) else {
            if code.contains(prefix) { throw failure("shader-paper-data must be the first line") }
            return nil
        }
        let line = code.prefix { $0 != "\n" }.dropFirst(prefix.count)
        let fields = line.split(separator: " ")
        guard fields.count == 3, let length = Int(fields[1]), length > 0,
              fields[0].hasSuffix(".shaderdata"), !fields[0].contains("/"), fields[2].count == 64 else {
            throw failure("The shader's data declaration is invalid")
        }
        let url = source.deletingLastPathComponent().appendingPathComponent(String(fields[0]))
        let bytes: Data
        do { bytes = try Data(contentsOf: url, options: .alwaysMapped) }
        catch { throw failure("The shader's data file \(fields[0]) is missing") }
        guard bytes.count == length else { throw failure("The shader's data file \(fields[0]) has the wrong size") }
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        guard digest == fields[2].lowercased() else { throw failure("The shader's data file \(fields[0]) does not match its shader") }
        let buffer = bytes.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: length, options: .storageModeShared) }
        guard let buffer else { throw failure("Could not allocate shader data") }
        buffer.label = String(fields[0])
        return buffer
    }
}

/// Saves compiled GPU code for one shader so later launches skip compilation.
/// The file name includes the source hash, GPU and macOS build; a different
/// source, Mac or OS update simply compiles again and replaces the file.
struct PipelineArchive {
    let device: MTLDevice
    let url: URL?
    private let prefix: String

    init(directory: URL?, name: String, code: String, device: MTLDevice) {
        self.device = device
        let safe = name.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        prefix = safe + "-"
        guard let directory else { url = nil; return }
        let hash = SHA256.hash(data: Data(code.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let gpu = device.name.filter { $0.isLetter || $0.isNumber }
        url = directory.appendingPathComponent("\(prefix)\(hash)-\(gpu)-\(Self.osBuild).binarchive")
    }

    static var osBuild: String {
        var size = 0
        sysctlbyname("kern.osversion", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("kern.osversion", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }

    /// Returns pipelines in descriptor order. Pipelines compile concurrently;
    /// with a cache directory, each compiles once into an archive that is saved.
    func pipelines(for descriptors: [MTLRenderPipelineDescriptor]) throws
        -> ([MTLRenderPipelineState], [MTLRenderPipelineReflection?], Bool) {
        if let url, FileManager.default.fileExists(atPath: url.path) {
            let d = MTLBinaryArchiveDescriptor(); d.url = url
            if let saved = try? device.makeBinaryArchive(descriptor: d),
               let result = try? make(descriptors, archive: saved, failOnMiss: true) {
                return (result.0, result.1, true)
            }
            try? FileManager.default.removeItem(at: url)  // stale or unreadable
        }
        if let url, let fresh = try? device.makeBinaryArchive(descriptor: MTLBinaryArchiveDescriptor()),
           let result = try? make(descriptors, archive: fresh, failOnMiss: false) {
            save(fresh, to: url)
            return (result.0, result.1, false)
        }
        let result = try make(descriptors, archive: nil, failOnMiss: false)
        return (result.0, result.1, false)
    }

    private func make(_ descriptors: [MTLRenderPipelineDescriptor], archive: MTLBinaryArchive?,
                      failOnMiss: Bool) throws -> ([MTLRenderPipelineState], [MTLRenderPipelineReflection?]) {
        var states = [MTLRenderPipelineState?](repeating: nil, count: descriptors.count)
        var reflections = [MTLRenderPipelineReflection?](repeating: nil, count: descriptors.count)
        var errors = [Error?](repeating: nil, count: descriptors.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: descriptors.count) { i in
            let d = descriptors[i].copy() as! MTLRenderPipelineDescriptor
            var reflection: MTLRenderPipelineReflection?
            do {
                var options: MTLPipelineOption = .bindingInfo
                if let archive {
                    // Compile once into the archive, then load from it, rather than
                    // compiling the same pipeline a second time when saving.
                    if !failOnMiss { try archive.addRenderPipelineFunctions(descriptor: d) }
                    d.binaryArchives = [archive]
                    if failOnMiss { options.insert(.failOnBinaryArchiveMiss) }
                }
                let state = try device.makeRenderPipelineState(descriptor: d, options: options, reflection: &reflection)
                lock.lock(); states[i] = state; reflections[i] = reflection; lock.unlock()
            } catch {
                lock.lock(); errors[i] = error; lock.unlock()
            }
        }
        if let error = errors.compactMap({ $0 }).first { throw error }
        return (states.map { $0! }, reflections)
    }

    private func save(_ archive: MTLBinaryArchive, to url: URL) {
        let manager = FileManager.default
        let directory = url.deletingLastPathComponent()
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            let temporary = directory.appendingPathComponent(".\(UUID().uuidString).binarchive")
            try archive.serialize(to: temporary)
            // Keep one archive per shader: remove older sources, GPUs and OS builds.
            for old in (try? manager.contentsOfDirectory(atPath: directory.path)) ?? []
                where old.hasPrefix(prefix) && old.hasSuffix(".binarchive") {
                try? manager.removeItem(at: directory.appendingPathComponent(old))
            }
            try manager.moveItem(at: temporary, to: url)
        } catch {
            // Caching is an optimization; rendering continues with compiled pipelines.
        }
    }
}
