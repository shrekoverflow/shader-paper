import Foundation
import CoreVideo

/// Shader data sidecars, their validation, and the persistent pipeline archive.
@main struct ShaderDataTests {
    static func check(_ condition: Bool, _ message: String) {
        if !condition { FileHandle.standardError.write("FAIL: \(message)\n".data(using: .utf8)!); exit(1) }
    }
    static func expectFailure(_ message: String, _ body: () throws -> Void) {
        do { try body(); check(false, message) } catch {}
    }
    static func pixel(_ frame: CVPixelBuffer) -> [UInt8] {
        CVPixelBufferLockBaseAddress(frame, .readOnly); defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        let base = CVPixelBufferGetBaseAddress(frame)!.assumingMemoryBound(to: UInt8.self)
        return [base[0], base[1], base[2], base[3]]
    }

    static func main() throws {
        let directory = URL(fileURLWithPath: "build/native/shader-data-tests", isDirectory: true)
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let body = """
        #include <metal_stdlib>
        using namespace metal;
        struct VertexOut { float4 position [[position]]; float2 uv; };
        vertex VertexOut vertex_main(uint id [[vertex_id]]) {
            float2 uv = float2(float((id << 1u) & 2u), float(id & 2u));
            return {float4(uv.x*2.0f-1.0f,1.0f-uv.y*2.0f,0,1),uv};
        }
        constant float4 palette[4096] = {float4(0.25f,0.5f,0.75f,1.0f)};
        float4 tint(int i) { return palette[i]; }
        fragment float4 fragment_main(VertexOut in [[stage_in]],constant float &time [[buffer(0)]]) {
            return tint(int(time));
        }
        """
        let monolithic = directory.appendingPathComponent("monolithic.shader")
        try body.write(to: monolithic, atomically: true, encoding: .utf8)

        // The split script preserves the artwork's values exactly.
        let split = directory.appendingPathComponent("Split.shader")
        let script = Process()
        script.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        script.arguments = ["-I", "scripts/split_shader_data.py", monolithic.path, split.path]
        script.standardOutput = FileHandle.nullDevice
        try script.run(); script.waitUntilExit()
        check(script.terminationStatus == 0, "split_shader_data.py failed")
        let data = directory.appendingPathComponent("Split.shaderdata")
        check(FileManager.default.fileExists(atPath: data.path), "the sidecar was not written")
        let splitSource = try String(contentsOf: split, encoding: .utf8)
        check(splitSource.hasPrefix("// shader-paper-data: Split.shaderdata 65536 "), "the declaration is not the first line")
        check(!splitSource.contains("0.25f,0.5f"), "the table was not moved out of the source")

        let size = CGSize(width: 4, height: 4)
        let original = pixel(try ShaderKernel(source: monolithic).frame(time: 0, size: size))
        let restored = pixel(try ShaderKernel(source: split).frame(time: 0, size: size))
        check(original == restored, "split output \(restored) differs from \(original)")
        let zeroed = pixel(try ShaderKernel(source: split).frame(time: 1, size: size))
        check(zeroed[0] == 0 && zeroed[1] == 0 && zeroed[2] == 0, "unlisted elements were not zero-filled")

        // A missing, resized or altered sidecar is rejected rather than rendered.
        let bytes = try Data(contentsOf: data)
        try FileManager.default.removeItem(at: data)
        expectFailure("a missing sidecar loaded") { _ = try ShaderProgram(source: split) }
        try bytes.dropLast(16).write(to: data)
        expectFailure("a truncated sidecar loaded") { _ = try ShaderProgram(source: split) }
        var altered = bytes; altered[0] ^= 1
        try altered.write(to: data)
        expectFailure("an altered sidecar loaded") { _ = try ShaderProgram(source: split) }
        try bytes.write(to: data)

        // Reading buffer(2) without declaring a sidecar is an authoring error.
        let undeclared = directory.appendingPathComponent("undeclared.shader")
        try splitSource.split(separator: "\n", maxSplits: 1)[1].write(to: undeclared, atomically: true, encoding: .utf8)
        expectFailure("an undeclared buffer(2) shader loaded") { _ = try ShaderProgram(source: undeclared) }

        // The pipeline archive: no directory writes nothing; a directory compiles
        // once, then later programs load every pipeline from the archive.
        let cache = directory.appendingPathComponent("Pipelines", isDirectory: true)
        let first = try ShaderProgram(source: split, pipelineCache: cache)
        check(!first.loadedFromArchive, "the first program claimed an archive hit")
        let archives = try FileManager.default.contentsOfDirectory(atPath: cache.path).filter { $0.hasSuffix(".binarchive") }
        check(archives.count == 1 && archives[0].hasPrefix("Split-"), "expected one saved archive, found \(archives)")
        let second = try ShaderProgram(source: split, pipelineCache: cache)
        check(second.loadedFromArchive, "the second program compiled instead of loading the archive")
        let archived = pixel(try ShaderKernel(program: second).frame(time: 0, size: size))
        check(archived == original, "archived pipelines render differently")

        // A changed source replaces, rather than accumulates, its archive.
        try splitSource.replacingOccurrences(of: "int(time)", with: "int(time)+0")
            .write(to: split, atomically: true, encoding: .utf8)
        let changed = try ShaderProgram(source: split, pipelineCache: cache)
        check(!changed.loadedFromArchive, "a changed source reused a stale archive")
        let after = try FileManager.default.contentsOfDirectory(atPath: cache.path).filter { $0.hasSuffix(".binarchive") }
        check(after.count == 1 && after != archives, "the stale archive was not replaced: \(after)")

        // A corrupt archive is discarded and rebuilt.
        try Data("not an archive".utf8).write(to: cache.appendingPathComponent(after[0]))
        let rebuilt = try ShaderProgram(source: split, pipelineCache: cache)
        check(!rebuilt.loadedFromArchive, "a corrupt archive was reported as a hit")
        check(try ShaderProgram(source: split, pipelineCache: cache).loadedFromArchive, "the rebuilt archive was not reused")

        print("PASS: shader data sidecar split, exact values, zero fill, missing/size/hash/undeclared rejection, pipeline archive save, reuse, replacement and corruption recovery")
    }
}
