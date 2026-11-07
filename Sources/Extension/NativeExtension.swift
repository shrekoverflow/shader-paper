import AppKit
import ExtensionFoundation
import os

private let logger = Logger(subsystem: ShaderLibrary.provider, category: "wallpaper")
func extensionLog(_ message: String) { logger.notice("\(message, privacy: .public)") }
func traceLog(_ message: String) { logger.debug("\(message, privacy: .public)") }

@main final class MeditationExtension: NSObject, AppExtension {
    override required init() {
        super.init()
        guard dlopen("/System/Library/PrivateFrameworks/WallpaperExtensionKit.framework/WallpaperExtensionKit", RTLD_LAZY) != nil else {
            extensionLog("WallpaperExtensionKit is unavailable"); return
        }
        extensionLog("Started native shader extension; \(ShaderLibrary.entries.count) shaders")
        DispatchQueue.main.async { Engine.shared.observeEnvironment() }
    }
    var configuration: some AppExtensionConfiguration { MeditationExtensionConfig() }
}

/// Compiles one shader's program off the main queue. Large artwork can need
/// longer than WallpaperAgent waits for a surface, so acquisition must not block
/// on it. Loads are shared, so displays and previews compile a shader only once.
final class ProgramLoad {
    private let group = DispatchGroup()
    private var result: Result<ShaderProgram, Error>?
    let started = CACurrentMediaTime()

    init(entry: ShaderEntry, pipelineCache: URL?, queue: DispatchQueue) {
        group.enter()
        queue.async { [self] in
            result = Result { try ShaderRenderer.makeProgram(for: entry, pipelineCache: pipelineCache) }
            group.leave()
        }
    }
    /// The result if it is ready within `seconds`; nil while still compiling.
    func wait(seconds: Double) -> Result<ShaderProgram, Error>? {
        group.wait(timeout: .now() + seconds) == .success ? result : nil
    }
    func notify(_ body: @escaping (Result<ShaderProgram, Error>) -> Void) {
        group.notify(queue: .main) { [self] in body(result!) }
    }
}

/// Called only on the main queue, including XPC operations and render timers.
final class Engine {
    static let shared = Engine()
    struct Surface {
        var context: CAContext
        var root: CALayer
        var entry: ShaderEntry
        var clock: MotionClock
        /// Nil while the shader compiles; the placeholder shows its preview still.
        var renderer: ShaderRenderer?
        var placeholder: CALayer?
        var loadToken = UUID()
        var preview: Bool
        var generation: UUID
        var valid: Bool
    }
    var surfaces: [UUID: Surface] = [:]
    private var loads: [String: ProgramLoad] = [:]
    private let compileQueue = DispatchQueue(label: "ShaderPaper.programs", qos: .userInitiated, attributes: .concurrent)
    /// Compiled GPU code persists in the extension container between launches.
    private let pipelineCache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("Pipelines", isDirectory: true)
    /// Small shaders and archived pipelines are ready well within this, so they
    /// keep the original synchronous first frame without a placeholder.
    private let synchronousWait = 2.0
    private var clocks: [String: MotionClock] = [:]
    private var mode = "default"
    private var activity = "active"
    private var sleeping = false
    private var lastCheckpoint = CACurrentMediaTime()
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    func clock(for shader: String) -> MotionClock {
        if let clock = clocks[shader] { return clock }
        let clock = MotionClock(saved: UserDefaults.standard.double(forKey: "time.\(shader)"))
        clocks[shader] = clock
        return clock
    }
    func checkpoint() {
        for (id, clock) in clocks { UserDefaults.standard.set(clock.value, forKey: "time.\(id)") }
        lastCheckpoint = CACurrentMediaTime()
    }
    func observeEnvironment() {
        let workspace = NSWorkspace.shared.notificationCenter
        for (name, asleep) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)] {
            let token = workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.sleeping = asleep; self?.applyPolicy()
            }
            observers.append((workspace, token))
        }
        let token = workspace.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.applyPolicy() }
        observers.append((workspace, token))
        let system = NotificationCenter.default
        for name in [Notification.Name.NSSystemTimeZoneDidChange, Notification.Name.NSSystemClockDidChange] {
            let token = system.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                for surface in self.surfaces.values {
                    surface.renderer?.refreshDaylight()
                }
            }
            observers.append((system, token))
        }
    }
    func update(mode: String, activity: String) {
        self.mode = mode; self.activity = activity
        extensionLog("Lifecycle mode=\(mode), activity=\(activity)")
        applyPolicy()
    }
    func applyPolicy() {
        let hardPause = sleeping || activity != "active" || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let moving = !hardPause && (mode == "locked" || mode == "idle" || mode == "screenSaver")
        // A surface still compiling does not count as visible: its clock waits.
        let visible = Set(surfaces.values.filter { !$0.preview && $0.valid && $0.renderer != nil }.map { $0.entry.id })
        for (id, clock) in clocks { clock.setMoving(moving && visible.contains(id), immediately: hardPause || !visible.contains(id)) }
        for surface in surfaces.values {
            guard let renderer = surface.renderer else { continue }
            let daylightVisible = !surface.preview && surface.valid && !sleeping && activity == "active"
            renderer.setDaylightUpdatesEnabled(daylightVisible)
            guard !surface.preview && surface.valid else { continue }
            if hardPause {
                renderer.stop()
                // Reduce Motion needs a sharp held frame. Sleep and inactive
                // surfaces defer that work until they become visible again.
                if daylightVisible { renderer.restoreNativeFrame() }
            }
            else if !renderer.clock.settled { renderer.start() }
            else { renderer.restoreNativeFrame() }
        }
        if !moving { checkpoint() }
    }
    private func programLoad(for entry: ShaderEntry) -> ProgramLoad {
        if let load = loads[entry.id] { return load }
        let load = ProgramLoad(entry: entry, pipelineCache: pipelineCache, queue: compileQueue)
        loads[entry.id] = load
        return load
    }
    func acquire(id: UUID, name: String, size: CGSize, scale: CGFloat, display: UInt32?, preview: Bool) throws -> AnyObject {
        let entry = ShaderLibrary.entry(name) ?? ShaderLibrary.entry(ShaderLibrary.defaultShader)
        guard let entry else { throw failure("No bundled shaders") }
        if var existing = surfaces[id], existing.entry.id == entry.id,
           existing.root.bounds.size == size, existing.root.contentsScale == scale {
            // Also covers a surface that is still compiling; its load continues.
            existing.generation = UUID(); existing.valid = true; surfaces[id] = existing
            if !preview { applyPolicy() }
            guard let result = createRemoteContextXPC(contextId: existing.context.contextId) else { throw failure("Could not return wallpaper surface") }
            return result
        }
        let existing = surfaces[id]
        existing?.renderer?.stop()
        existing?.renderer?.setDaylightUpdatesEnabled(false)
        let context: CAContext
        if let old = existing { context = old.context }
        else {
            let options: [String: Any] = display.map { ["displayId": $0] } ?? [:]
            guard let remote = CAContext.remoteContext(withOptions: options) as? CAContext, remote.contextId != 0 else { throw failure("Could not create wallpaper surface") }
            context = remote
        }
        let root = existing?.root ?? CALayer()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit(); CATransaction.flush() }
        root.frame = CGRect(origin: .zero, size: size); root.contentsScale = scale
        root.isOpaque = true
        if existing == nil { context.layer = root }
        let clock = preview ? MotionClock(saved: self.clock(for: entry.id).value) : self.clock(for: entry.id)
        let load = programLoad(for: entry)
        var program: ShaderProgram?
        switch load.wait(seconds: synchronousWait) {
        case .success(let ready)?: program = ready
        case .failure(let error)?: loads[entry.id] = nil; throw error
        case nil: program = nil
        }
        var surface = Surface(context: context, root: root, entry: entry, clock: clock, renderer: nil, placeholder: nil,
                              preview: preview, generation: UUID(), valid: true)
        if let program {
            surface.renderer = try makeRenderer(entry: entry, clock: clock, root: root, scale: scale, program: program)
        }
        existing?.renderer?.layer.removeFromSuperlayer()
        existing?.placeholder?.removeFromSuperlayer()
        if program == nil {
            surface.placeholder = placeholder(for: entry, in: root)
            let token = surface.loadToken
            extensionLog("Compiling \(entry.id) in the background; showing its preview still")
            load.notify { [weak self] result in self?.finishLoading(id, token: token, result: result) }
        }
        surfaces[id] = surface
        if preview { clock.setMoving(false, immediately: true) }
        else { applyPolicy() }
        guard let result = createRemoteContextXPC(contextId: context.contextId) else { throw failure("Could not return wallpaper surface") }
        extensionLog("Acquired \(entry.id), surface=\(id), preview=\(preview), context=\(context.contextId), ready=\(program != nil)")
        return result
    }
    private func makeRenderer(entry: ShaderEntry, clock: MotionClock, root: CALayer, scale: CGFloat,
                              program: ShaderProgram) throws -> ShaderRenderer {
        let renderer = try ShaderRenderer(entry: entry, clock: clock, root: root, scale: scale, program: program)
        renderer.onSettled = { [weak self, weak renderer] in
            self?.checkpoint()
            if let renderer { extensionLog("Settled \(entry.id) at \(renderer.clock.value); timer stopped after \(renderer.frameCount) frames") }
        }
        renderer.onFrame = { [weak self] in
            guard let self, CACurrentMediaTime() - self.lastCheckpoint > 30 else { return }
            self.checkpoint()
        }
        renderer.onError = { error in extensionLog("Rendering \(entry.id) failed: \(error.localizedDescription)") }
        return renderer
    }
    /// The bundled preview still, shown until the compiled shader draws its first frame.
    private func placeholder(for entry: ShaderEntry, in root: CALayer) -> CALayer {
        let layer = CALayer()
        layer.frame = root.bounds
        layer.contentsGravity = .resizeAspectFill
        layer.masksToBounds = true
        layer.backgroundColor = CGColor(gray: 0, alpha: 1)
        if let image = NSImage(contentsOf: entry.thumbnailURL)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            layer.contents = image
        }
        root.addSublayer(layer)
        return layer
    }
    private func finishLoading(_ id: UUID, token: UUID, result: Result<ShaderProgram, Error>) {
        guard var surface = surfaces[id], surface.loadToken == token, surface.renderer == nil else { return }
        let entry = surface.entry
        switch result {
        case .failure(let error):
            loads[entry.id] = nil  // a later acquisition retries
            extensionLog("Compiling \(entry.id) failed: \(error.localizedDescription)")
        case .success(let program):
            CATransaction.begin(); CATransaction.setDisableActions(true)
            defer { CATransaction.commit(); CATransaction.flush() }
            do {
                surface.renderer = try makeRenderer(entry: entry, clock: surface.clock, root: surface.root,
                                                    scale: surface.root.contentsScale, program: program)
            } catch {
                extensionLog("Rendering \(entry.id) failed: \(error.localizedDescription)"); return
            }
            surface.placeholder?.removeFromSuperlayer(); surface.placeholder = nil
            surfaces[id] = surface
            if let load = loads[entry.id] {
                extensionLog(String(format: "Compiled %@ in %.1f s; attached to surface %@", entry.id,
                    CACurrentMediaTime() - load.started, id.uuidString))
            }
            if surface.preview { surface.clock.setMoving(false, immediately: true) }
            else { applyPolicy() }
        }
    }
    func invalidate(_ id: UUID) {
        guard let surface = surfaces[id] else { return }
        surfaces[id]?.valid = false
        surface.renderer?.stop()
        surface.renderer?.setDaylightUpdatesEnabled(false)
        if !surfaces.values.contains(where: { !$0.preview && $0.renderer?.isRendering == true && $0.entry.id == surface.entry.id }) {
            surface.clock.setMoving(false, immediately: true)
        }
        checkpoint()
        let generation = surface.generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, let stale = self.surfaces[id], stale.generation == generation else { return }
            stale.context.perform(NSSelectorFromString("invalidate"))
            self.surfaces.removeValue(forKey: id)
            // Release an unused program and its data; the pipeline archive keeps reloading fast.
            if !self.surfaces.values.contains(where: { $0.entry.id == stale.entry.id }) {
                self.loads[stale.entry.id] = nil
            }
            if !self.surfaces.values.contains(where: { !$0.preview && $0.renderer?.isRendering == true }) {
                self.clocks.values.forEach { $0.setMoving(false, immediately: true) }
                self.checkpoint()
            }
            extensionLog("Released surface \(id)")
        }
    }
    func snapshot(_ id: UUID?) -> AnyObject? {
        guard let renderer = id.flatMap({ surfaces[$0]?.renderer }) ?? surfaces.values.compactMap(\.renderer).first,
              let pixel = renderer.lastFrame, let surface = CVPixelBufferGetIOSurface(pixel)?.takeUnretainedValue() else { return nil }
        return createSnapshotXPC(surface: surface)
    }
}
